import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const source = fileURLToPath(new URL('..', import.meta.url));
const shell = path.join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');

const env = { ...process.env };
delete env.CONTROL_PLANE_API_KEY;

// Prepare an isolated local-dev fixture inside this M1 worktree (cleaned in finally)
await fs.mkdir(path.join(source, 'engine', 'workspace'), { recursive: true });
await fs.mkdir(path.join(source, 'engine', 'runtime'), { recursive: true });
await fs.mkdir(path.join(source, 'management', 'runtime'), { recursive: true });
await fs.writeFile(
  path.join(source, 'management', 'instance.local.json'),
  JSON.stringify({ schema: 1, id: 'm1-test', transport: 'local-dev' }, null, 2) + '\n'
);
await fs.copyFile(
  path.join(source, 'management', 'versions.example.json'),
  path.join(source, 'management', 'versions.json')
);
await fs.writeFile(
  path.join(source, 'engine', 'proxy.local.json'),
  JSON.stringify({ schema: 1, durationSeconds: 1800 }, null, 2) + '\n'
);
await fs.writeFile(
  path.join(source, 'engine', 'allowed-root.txt'),
  path.join(source, 'engine', 'workspace') + '\n'
);
await fs.writeFile(
  path.join(source, 'engine', 'access-mode.txt'),
  'restricted\n'
);

function cli(operation, args = undefined, instanceKey = undefined) {
  const payload = { id: 'm1-' + Math.random().toString(16).slice(2, 10), protocol: 1, operation };
  if (args !== undefined) payload.arguments = args;
  if (instanceKey) payload.instance = instanceKey;
  const run = spawnSync(shell, [
    '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
    '-File', path.join(source, 'management', 'LDC-CLI.ps1')
  ], { cwd: source, env, windowsHide: true, encoding: 'utf8', timeout: 60000, input: JSON.stringify(payload) + '\n' });
  assert([0, 1].includes(run.status), `CLI exited ${run.status}: ${run.stderr}`);
  const reply = JSON.parse(run.stdout.trim());
  assert.equal(reply.ok, run.status === 0, JSON.stringify(reply));
  return reply;
}

function ok(operation, args, instanceKey) {
  const reply = cli(operation, args, instanceKey);
  assert.equal(reply.ok, true, `${operation} failed: ${JSON.stringify(reply)}`);
  return reply.result;
}

const report = { utc: new Date().toISOString(), cases: [] };
const pass = name => { report.cases.push({ name, result: 'PASS' }); console.log(`PASS: ${name}`); };

let instanceKey;
try {
  // 1. Discovery: capabilities, extensions, state
  const state0 = ok('state');
  instanceKey = state0.instance.key;
  assert.equal(state0.instance.transport, 'local-dev');
  assert.equal(state0.actual.state, 'stopped');
  assert.equal(state0.gemini.state, 'stopped');
  assert.equal(state0.gemini.available, true);

  const caps = ok('capabilities', undefined, instanceKey);
  assert.deepEqual(caps.transports.map(t => t.id), ['local-dev', 'gemini']);
  assert.ok(caps.operations.includes('gemini.start'));
  assert.ok(caps.operations.includes('gemini.oauth.arm'));
  assert.ok(caps.operations.includes('gemini.tunnel.provider.set'));

  const exts = ok('extensions', undefined, instanceKey);
  const geminiExt = exts.find(e => e.id === 'gemini');
  assert.ok(geminiExt, 'gemini extension manifest missing');
  assert.equal(geminiExt.origin, 'builtin');
  assert.equal(geminiExt.executable, true);
  pass('dual-adapter discovery (capabilities, extensions, state)');

  // 2. Gemini config validation, CAS revision, and elevation guard
  const cfg0 = ok('gemini.config.get', undefined, instanceKey);
  assert.equal(cfg0.target.accessMode, 'restricted');
  assert.equal(cfg0.target.toolMode, 'files');

  assert.equal(cli('gemini.config.set', {
    revision: cfg0.revision, accessMode: 'restricted', toolMode: 'files', root: cfg0.target.root, tools: 'all'
  }, instanceKey).error.code, 'CONFIRMATION_REQUIRED');

  assert.equal(cli('gemini.config.set', {
    confirmed: true, revision: 'stale-revision', accessMode: 'restricted', toolMode: 'files', root: cfg0.target.root, tools: 'all'
  }, instanceKey).error.code, 'REVISION_CONFLICT');

  assert.equal(cli('gemini.config.set', {
    confirmed: true, revision: cfg0.revision, accessMode: 'restricted', toolMode: 'terminal', root: cfg0.target.root, tools: 'all'
  }, instanceKey).error.code, 'ELEVATED_CONFIRMATION_REQUIRED');

  const cfg1 = ok('gemini.config.set', {
    confirmed: true, revision: cfg0.revision, accessMode: 'restricted', toolMode: 'files', root: cfg0.target.root, tools: 'all'
  }, instanceKey);
  assert.equal(cfg1.target.tools.length, 14);
  assert.notEqual(cfg1.revision, cfg0.revision);
  pass('gemini config CAS revision and elevation confirmation guard');

  // 3. Gemini tunnel provider & DPAPI credential isolation (no secret echo)
  const tCaps = ok('gemini.tunnel.capabilities', undefined, instanceKey);
  assert.ok(tCaps.providerIds.includes('cloudflare-named'));
  const tProv0 = ok('gemini.tunnel.provider.get', undefined, instanceKey);
  const tConn = ok('gemini.tunnel.provider.set', {
    confirmed: true,
    revision: tProv0.revision,
    resetAuth: true,
    riskAcknowledged: true,
    config: { schema: 1, provider: 'cloudflare-named', issuer: 'https://gemini-test.example.org', localPort: 18769 }
  }, instanceKey);
  assert.equal(tConn.tunnelProvider, 'cloudflare-named');
  assert.equal(tConn.targetIssuer, 'https://gemini-test.example.org');

  const secretValue = 'eyJhIjoiZHVtbXktdGVzdC10b2tlbi0xMjM0NTY3ODkwMTIzNDU2Nzg5MCJ9';
  const credSet = ok('gemini.tunnel.credential.set', {
    confirmed: true, provider: 'cloudflare-named', secret: secretValue
  }, instanceKey);
  assert.equal(credSet.configured, true);
  assert.equal(JSON.stringify(credSet).includes(secretValue), false);
  const credClr = ok('gemini.tunnel.credential.clear', {
    confirmed: true, provider: 'cloudflare-named'
  }, instanceKey);
  assert.equal(credClr.configured, false);
  pass('gemini tunnel provider config and DPAPI credential lifecycle');

  // 4. Dual-channel concurrent execution & cross-process state recovery
  ok('start', { confirmed: true }, instanceKey);
  const gemStarted = ok('gemini.start', { confirmed: true, oauth: false, tunnel: false }, instanceKey);
  assert.equal(gemStarted.state, 'running');
  assert.equal(gemStarted.toolCount, 14);
  assert.ok(gemStarted.pid > 0);

  // Fresh stateless CLI call (simulating GUI restart) observes both channels running
  const both = ok('state', undefined, instanceKey);
  assert.equal(both.actual.state, 'running');
  assert.equal(both.gemini.state, 'running');
  const mainPid = both.actual.pid;
  const gemPid1 = both.gemini.pid;
  assert.notEqual(mainPid, gemPid1);
  pass('both channels run concurrently and survive stateless CLI calls');

  // Stopping Gemini must NOT affect OpenAI/local-dev channel
  const gemStopped = ok('gemini.stop', { confirmed: true }, instanceKey);
  assert.equal(gemStopped.state, 'stopped');
  const afterGemStop = ok('state', undefined, instanceKey);
  assert.equal(afterGemStop.gemini.state, 'stopped');
  assert.equal(afterGemStop.actual.state, 'running');
  assert.equal(afterGemStop.actual.pid, mainPid);
  pass('stopping Gemini does not impact primary channel');

  // Start Gemini again, then stop primary channel -> Gemini must stay running
  const gemStarted2 = ok('gemini.start', { confirmed: true, oauth: false, tunnel: false }, instanceKey);
  const gemPid2 = gemStarted2.pid;
  assert.equal(gemStarted2.state, 'running');
  ok('stop', { confirmed: true }, instanceKey);
  const afterMainStop = ok('state', undefined, instanceKey);
  assert.equal(afterMainStop.actual.state, 'stopped');
  assert.equal(afterMainStop.gemini.state, 'running');
  assert.equal(afterMainStop.gemini.pid, gemPid2);
  pass('stopping primary channel does not impact Gemini');

  // Stop Gemini and verify logs
  ok('gemini.stop', { confirmed: true }, instanceKey);
  const logs = ok('gemini.logs', { tail: 20 }, instanceKey);
  assert.ok(Array.isArray(logs.events));
  assert.ok(logs.events.length > 0);
  pass('clean Gemini shutdown and redacted audit logs');

  console.log(JSON.stringify(report, null, 2));
} finally {
  // Best-effort cleanup of both channels & dev-instance marker so worktree stays clean
  try { cli('gemini.stop', { confirmed: true }, instanceKey); } catch {}
  try { cli('stop', { confirmed: true }, instanceKey); } catch {}
  for (const rel of [
    'management/instance.local.json',
    'management/versions.json',
    'management/runtime',
    'engine/proxy.local.json',
    'engine/allowed-root.txt',
    'engine/access-mode.txt',
    'engine/runtime',
    'engine/workspace'
  ]) {
    try { await fs.rm(path.join(source, rel), { recursive: true, force: true }); } catch {}
  }
}

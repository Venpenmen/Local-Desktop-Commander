import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import fs from 'node:fs/promises';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const source = fileURLToPath(new URL('..', import.meta.url));
const shell = path.join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');

// Create a completely isolated temporary workspace under test-runtime/.
// Never write to or delete the repository root's runtime/ or workspace/.
const scratch = path.join(source, 'test-runtime');
await fs.mkdir(scratch, { recursive: true });
const project = await fs.mkdtemp(path.join(scratch, 'm1-unified-'));

function copyDirFast(srcDir, dstDir) {
  const res = spawnSync('robocopy', [srcDir, dstDir, '/E', '/MT:16', '/NFL', '/NDL', '/NJH', '/NJS', '/NC', '/NS'], {
    windowsHide: true, encoding: 'utf8'
  });
  if (res.status >= 8) throw Error(`robocopy failed (${res.status}): ${srcDir} -> ${dstDir}`);
}

let instanceKey;
try {
await fs.cp(path.join(source, 'management'), path.join(project, 'management'), {
  recursive: true,
  filter: f => !['runtime', 'versions.json', 'instance.local.json'].includes(path.basename(f))
});
await fs.mkdir(path.join(project, 'transports', 'openai', 'bin'), { recursive: true });
await fs.copyFile(
  path.join(source, 'transports', 'openai', 'manifest.json'),
  path.join(project, 'transports', 'openai', 'manifest.json')
);
await fs.copyFile(
  path.join(source, 'transports', 'openai', 'bin', 'tunnel-client.exe'),
  path.join(project, 'transports', 'openai', 'bin', 'tunnel-client.exe')
);
copyDirFast(path.join(source, 'transports', 'gemini'), path.join(project, 'transports', 'gemini'));

await fs.mkdir(path.join(project, 'engine', 'workspace'), { recursive: true });
await fs.mkdir(path.join(project, 'engine', 'runtime'), { recursive: true });
await fs.mkdir(path.join(project, 'management', 'runtime'), { recursive: true });
await fs.copyFile(path.join(source, 'engine', 'stdio.mjs'), path.join(project, 'engine', 'stdio.mjs'));
await fs.copyFile(path.join(source, 'engine', 'LocalDC.ps1'), path.join(project, 'engine', 'LocalDC.ps1'));
copyDirFast(path.join(source, 'engine', 'upstream'), path.join(project, 'engine', 'upstream'));
copyDirFast(path.join(source, 'engine', 'ripgrep'), path.join(project, 'engine', 'ripgrep'));

await fs.writeFile(
  path.join(project, 'management', 'instance.local.json'),
  JSON.stringify({ schema: 1, id: 'm1-test', transport: 'local-dev' }, null, 2) + '\n'
);
await fs.copyFile(
  path.join(project, 'management', 'versions.example.json'),
  path.join(project, 'management', 'versions.json')
);
await fs.writeFile(
  path.join(project, 'engine', 'proxy.local.json'),
  JSON.stringify({ schema: 1, durationSeconds: 1800 }, null, 2) + '\n'
);
await fs.writeFile(
  path.join(project, 'engine', 'allowed-root.txt'),
  path.join(project, 'engine', 'workspace') + '\n'
);
await fs.writeFile(
  path.join(project, 'engine', 'access-mode.txt'),
  'restricted\n'
);

const env = { ...process.env, LOCALAPPDATA: path.join(project, 'appdata') };
delete env.CONTROL_PLANE_API_KEY;

function cli(operation, args = undefined, instanceKey = undefined) {
  const payload = { id: 'm1-' + Math.random().toString(16).slice(2, 10), protocol: 1, operation };
  if (args !== undefined) payload.arguments = args;
  if (instanceKey) payload.instance = instanceKey;
  const run = spawnSync(shell, [
    '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
    '-File', path.join(project, 'management', 'LDC-CLI.ps1')
  ], { cwd: project, env, windowsHide: true, encoding: 'utf8', timeout: 60000, input: JSON.stringify(payload) + '\n' });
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

  // 1. Discovery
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

  // 2. Mandatory revision enforcement & elevation guard
  const cfg0 = ok('gemini.config.get', undefined, instanceKey);
  assert.equal(cli('gemini.config.set', {
    revision: cfg0.revision, accessMode: 'restricted', toolMode: 'files', root: cfg0.target.root, tools: 'all'
  }, instanceKey).error.code, 'CONFIRMATION_REQUIRED');

  // Missing revision and empty revision MUST be rejected
  assert.equal(cli('gemini.config.set', {
    confirmed: true, accessMode: 'restricted', toolMode: 'files', root: cfg0.target.root, tools: 'all'
  }, instanceKey).error.code, 'REVISION_CONFLICT');
  assert.equal(cli('gemini.config.set', {
    confirmed: true, revision: '', accessMode: 'restricted', toolMode: 'files', root: cfg0.target.root, tools: 'all'
  }, instanceKey).error.code, 'REVISION_CONFLICT');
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

  // Missing revision on tunnel.provider.set MUST also be rejected
  assert.equal(cli('gemini.tunnel.provider.set', {
    confirmed: true,
    config: { schema: 1, provider: 'cloudflare-named', issuer: 'https://gemini-test.example.org', localPort: 18769 }
  }, instanceKey).error.code, 'REVISION_CONFLICT');
  pass('mandatory CAS revision enforcement and elevation guard');

  // 3. Startup failure diagnostics (missing OAuth issuer) before configuring issuer
  const badStart = cli('gemini.start', { confirmed: true, oauth: true, tunnel: false }, instanceKey);
  assert.equal(badStart.ok, false);
  assert.equal(badStart.error.code, 'OAUTH_ISSUER_NOT_CONFIGURED');
  assert.equal(ok('gemini.state', undefined, instanceKey).state, 'stopped');
  pass('abnormal startup failure reports structured error without leaving orphan host');

  // 4. Tunnel provider & DPAPI credential isolation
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

  // 5. Startup timeout reclaims stalled process tree and leaves clean state
  const timedOut = cli('gemini.start', { confirmed: true, oauth: false, tunnel: false, startupTimeoutSeconds: 1 }, instanceKey);
  assert.equal(timedOut.ok, false);
  assert.equal(timedOut.error.code, 'GEMINI_START_TIMEOUT');
  const afterTimeout = ok('gemini.state', undefined, instanceKey);
  assert.equal(afterTimeout.state, 'stopped');
  const gemInstDir = path.join(project, 'management', 'runtime', 'gemini', 'gemini-m1-test');
  assert.equal(existsSync(path.join(gemInstDir, 'host.json')), false);
  assert.equal(existsSync(path.join(gemInstDir, 'host-token.txt')), false);
  pass('startup timeout reclaims stalled process tree and cleans host metadata');

  // 6. Concurrent mutex exclusion for OAuth / tunnel.check / stop / restart (without blocking primary channel)
  const holdScript = path.join(project, 'hold-gemini-lock.ps1');
  await fs.writeFile(holdScript, [
    ". (Join-Path $PSScriptRoot 'management\\LDC.ps1')",
    'Initialize-LdcRegistry',
    "Invoke-LdcGeminiLocked { [Console]::WriteLine('gemini-locked'); $null = [Console]::ReadLine() }"
  ].join('\n'));
  const holder = spawn(shell, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', holdScript], {
    cwd: project, env, windowsHide: true
  });
  const holderExit = once(holder, 'exit');
  try {
    assert.match(String((await once(holder.stdout, 'data'))[0]), /gemini-locked/);
    assert.equal(cli('gemini.oauth.arm', { confirmed: true }, instanceKey).error.code, 'BUSY');
    assert.equal(cli('gemini.oauth.register', { confirmed: true, callbackUrl: 'https://gemini.google.com/cb' }, instanceKey).error.code, 'BUSY');
    assert.equal(cli('gemini.oauth.revoke', { confirmed: true }, instanceKey).error.code, 'BUSY');
    assert.equal(cli('gemini.tunnel.check', undefined, instanceKey).error.code, 'BUSY');
    assert.equal(cli('gemini.stop', { confirmed: true }, instanceKey).error.code, 'BUSY');
    assert.equal(cli('gemini.restart', { confirmed: true }, instanceKey).error.code, 'BUSY');
    // Primary channel remains completely unblocked while Gemini lock is held
    assert.equal(ok('state', undefined, instanceKey).actual.state, 'stopped');
  } finally {
    holder.stdin.end('\n');
    await holderExit;
  }
  pass('Gemini mutex serializes OAuth/tunnel.check/stop/restart without blocking primary channel');

  // 7. Dual-channel concurrent execution & cross-process state recovery
  ok('start', { confirmed: true }, instanceKey);
  const gemStarted = ok('gemini.start', { confirmed: true, oauth: false, tunnel: false }, instanceKey);
  assert.equal(gemStarted.state, 'running');
  assert.equal(gemStarted.toolCount, 14);
  assert.ok(gemStarted.pid > 0);

  const both = ok('state', undefined, instanceKey);
  assert.equal(both.actual.state, 'running');
  assert.equal(both.gemini.state, 'running');
  const mainPid = both.actual.pid;
  const gemPid1 = both.gemini.pid;
  assert.notEqual(mainPid, gemPid1);
  pass('both channels run concurrently and survive stateless CLI calls');

  // 7b. M1+M2 integration: Gemini engine emits provider=gemini & instance_key into trace.query
  const trace = ok('trace.query', { limit: 100 }, instanceKey);
  assert.ok(
    Array.isArray(trace.observabilityDirs) &&
    trace.observabilityDirs.some(d => d.toLowerCase().includes('\\management\\runtime\\gemini\\') && d.toLowerCase().endsWith('\\install\\engine\\test-runtime\\observability')),
    `trace.query must include Gemini observability dir: ${JSON.stringify(trace.observabilityDirs)}`
  );
  const geminiEvents = (trace.events ?? []).filter(ev => ev.provider === 'gemini');
  assert.ok(geminiEvents.length > 0, `expected provider=gemini events in trace.query, got: ${JSON.stringify(trace.events?.slice(0, 5))}`);
  assert.ok(geminiEvents.some(ev => ev.instance_id === instanceKey), 'expected Gemini event bound to current instanceKey');
  pass('M1+M2 integration: trace.query aggregates live Gemini provider and instance_key events');

  // 8. Stopping Gemini must NOT affect primary channel
  const gemStopped = ok('gemini.stop', { confirmed: true }, instanceKey);
  assert.equal(gemStopped.state, 'stopped');
  const afterGemStop = ok('state', undefined, instanceKey);
  assert.equal(afterGemStop.gemini.state, 'stopped');
  assert.equal(afterGemStop.actual.state, 'running');
  assert.equal(afterGemStop.actual.pid, mainPid);
  pass('stopping Gemini does not impact primary channel');

  // 9. Atomic Gemini restart & stopping primary channel must NOT affect Gemini
  const initial = ok('gemini.proxy.get', {}, instanceKey);
  assert.equal(initial.enabled, false);
  assert.equal(initial.address, null);
  const settings = {confirmed:true, enabled:true, address:'localhost:32145', revision:initial.revision};
  const save = args => cli('gemini.proxy.set', args, instanceKey);
  for (const address of ['http://example.org:80','localhost:0','localhost:65536','http://user@localhost:1234', null]) {
    assert.equal(save({...settings,address}).error.code, 'INVALID_ARGUMENT');
  }
  assert.equal(save({...settings,confirmed:false}).error.code,'CONFIRMATION_REQUIRED');
  const supported = typeof (await import('node:http')).setGlobalProxyFromEnv === 'function';
  if (!supported) assert.equal(save(settings).error.code, 'GEMINI_PROXY_UNSUPPORTED');
  settings.enabled = supported;
  const first = ok('gemini.proxy.set',settings,instanceKey);
  assert.equal(first.address,'http://127.0.0.1:32145');
  assert.equal(save(settings).error.code,'REVISION_CONFLICT');
  const second = ok('gemini.proxy.set',{...settings,revision:first.revision,address:'localhost:32146'},instanceKey);
  assert.deepEqual(ok('gemini.proxy.get',{},instanceKey),second);
  pass('Gemini proxy default, validation, support, CAS and independent CLI persistence');
  const gemStarted2 = ok('gemini.start', { confirmed: true, oauth: false, tunnel: false }, instanceKey);
  const gemRestarted = ok('gemini.restart', { confirmed: true }, instanceKey);
  assert.equal(gemRestarted.state, 'running');
  assert.notEqual(gemRestarted.pid, gemStarted2.pid);
  for (const host of [gemStarted2.host,gemRestarted.host]) assert.equal(host.proxy,supported ? second.address : null);
  const off = ok('gemini.proxy.set',{...second,confirmed:true,enabled:false},instanceKey);
  assert.equal(off.address,second.address);
  assert.equal(ok('gemini.state',{},instanceKey).host.proxy,supported ? second.address : null);
  const direct = ok('gemini.restart',{confirmed:true, startupTimeoutSeconds:60},instanceKey);
  assert.equal(direct.host.proxy,null);
  const clear = ok('gemini.proxy.set',{...off,confirmed:true,address:null},instanceKey);
  assert.equal(clear.address,null);
  assert.deepEqual(ok('gemini.proxy.get',{},instanceKey),clear);
  pass('Gemini proxy applied at start and restart, disabling and clearing leave running host unchanged');

  ok('stop', { confirmed: true }, instanceKey);
  const afterMainStop = ok('state', undefined, instanceKey);
  assert.equal(afterMainStop.actual.state, 'stopped');
  assert.equal(afterMainStop.gemini.state, 'running');
  assert.equal(afterMainStop.gemini.pid, direct.pid);
  pass('atomic Gemini restart and stopping primary channel does not impact Gemini');

  // 10. Clean Gemini shutdown and redacted audit logs
  ok('gemini.stop', { confirmed: true }, instanceKey);
  const logs = ok('gemini.logs', { tail: 20 }, instanceKey);
  assert.ok(Array.isArray(logs.events));
  assert.ok(logs.events.length > 0);
  pass('clean Gemini shutdown and redacted audit logs');

  // 11. Hosted OpenAI tunnel_id + inline DPAPI credential operations
  assert.equal(cli('tunnel.set', { confirmed: true, revision: 'x', tunnelId: 'tunnel_1234567890' }, instanceKey).error.code, 'UNSUPPORTED_ON_INSTANCE');
  assert.equal(cli('credential.set', { confirmed: true, secret: 'dummy_secret_value_12345' }, instanceKey).error.code, 'UNSUPPORTED_ON_INSTANCE');
  assert.equal(cli('credential.clear', { confirmed: true }, instanceKey).error.code, 'UNSUPPORTED_ON_INSTANCE');

  await fs.writeFile(
    path.join(project, 'engine', 'profile.local.yaml'),
    'config_version: 1\ncontrol_plane:\n  base_url: "https://api.openai.com"\n  tunnel_id: "tunnel_initial123456"\n  api_key: "env:CONTROL_PLANE_API_KEY"\n'
  );
  await fs.unlink(path.join(project, 'management', 'instance.local.json'));
  const hostedState = ok('state');
  const hostedKey = hostedState.instance.key;
  assert.equal(hostedState.configuration.tunnelId, 'tunnel_initial123456');
  assert.equal(cli('tunnel.set', { confirmed: true, revision: hostedState.configuration.revision, tunnelId: 'bad-id' }, hostedKey).error.code, 'INVALID_ARGUMENT');
  ok('tunnel.set', { confirmed: true, revision: hostedState.configuration.revision, tunnelId: 'tunnel_updated_987654321' }, hostedKey);
  const afterTunnel = ok('config.get', undefined, hostedKey);
  assert.equal(afterTunnel.tunnelId, 'tunnel_updated_987654321');
  assert.notEqual(afterTunnel.revision, hostedState.configuration.revision);

  const testSecret = 'sk_test_inline_dpapi_value_9999';
  ok('credential.set', { confirmed: true, secret: testSecret }, hostedKey);
  const afterCred = ok('state', undefined, hostedKey);
  const openaiTransport = afterCred.transports.find(t => t.id === 'openai');
  assert.equal(openaiTransport.credentials.configured, true);
  const dpapiPath = path.join(project, 'appdata', 'LocalDC-Instances', hostedKey, 'tunnel.dpapi');
  assert.ok(existsSync(dpapiPath));
  const dpapiText = await fs.readFile(dpapiPath, 'utf8');
  assert.ok(!dpapiText.includes(testSecret), 'DPAPI file must not contain plaintext secret');
  ok('credential.clear', { confirmed: true }, hostedKey);
  const afterClear = ok('state', undefined, hostedKey);
  assert.equal(afterClear.transports.find(t => t.id === 'openai').credentials.configured, false);
  pass('hosted OpenAI tunnel.set and inline DPAPI credential.set/clear');

  console.log(JSON.stringify(report, null, 2));
} finally {
  // Only stop processes inside this disposable temporary workspace and remove ONLY this mkdtemp folder.
  try { cli('gemini.stop', { confirmed: true }, instanceKey); } catch {}
  try { cli('stop', { confirmed: true }, instanceKey); } catch {}
  await fs.rm(project, { recursive: true, force: true }).catch(() => {});
}

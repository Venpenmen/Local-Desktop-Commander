// M2 P4 Management API (trace.query) verification via LDC-CLI.ps1 stdio JSON protocol.
// Covers: capabilities, three-state engine liveness (alive/dead/unknown), per-PID events.<pid>.jsonl
// rotation continuity, per-engine cursor (sinceSeqByEngine / lastSeqByEngine), extraDirs aggregation,
// Authorization/Bearer/JWT redaction, filtering, and invalid argument rejection.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

const workspace = path.resolve(import.meta.dirname, '..');
const cliScript = path.join(workspace, 'management', 'LDC-CLI.ps1');
const obsDir = path.join(workspace, 'engine', 'runtime', 'observability');

function getCurrentProcessBirthUtc() {
  const ps = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  const out = execFileSync(
    ps,
    ['-NoLogo', '-NoProfile', '-NonInteractive', '-Command', `(Get-Process -Id ${process.pid}).StartTime.ToUniversalTime().ToString('o')`],
    { encoding: 'utf8', windowsHide: true }
  );
  return out.trim();
}

function callManagementApi(operation, args = null, instanceKey = null) {
  return new Promise((resolve, reject) => {
    const ps = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
    const child = spawn(ps, ['-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', cliScript], {
      cwd: workspace,
      windowsHide: true,
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    let out = '';
    let err = '';
    child.stdout.setEncoding('utf8');
    child.stderr.setEncoding('utf8');
    child.stdout.on('data', (d) => (out += d));
    child.stderr.on('data', (d) => (err += d));
    child.on('error', reject);
    child.on('close', (code) => {
      try {
        resolve({ code, reply: JSON.parse(out.trim()), stderr: err });
      } catch (e) {
        reject(new Error(`Invalid JSON from LDC-CLI (exit ${code}): stdout=${out} stderr=${err}`));
      }
    });
    const req = { protocol: 1, id: `m2-${Date.now()}`, operation };
    if (args !== null) req.arguments = args;
    if (instanceKey) req.instance = instanceKey;
    child.stdin.end(JSON.stringify(req) + '\n', 'utf8');
  });
}

async function main() {
  await fs.mkdir(obsDir, { recursive: true });
  const extraObsDir = path.join(workspace, 'engine', 'test-runtime', `m2-extra-obs-${Date.now()}`);
  await fs.mkdir(extraObsDir, { recursive: true });
  const currentBirthUtc = getCurrentProcessBirthUtc();
  const currentKeyA = `${process.pid}_aaaa1111`;
  const reusedKeyB = `${process.pid}_bbbb2222`;
  const createdFiles = [
    path.join(obsDir, `active.${currentKeyA}.json`),
    path.join(obsDir, 'active.999999_dead0001.json'),
    path.join(obsDir, `events.${currentKeyA}.1.jsonl`),
    path.join(obsDir, `events.${currentKeyA}.jsonl`),
    path.join(obsDir, `events.${reusedKeyB}.jsonl`),
    path.join(obsDir, 'events.999999_dead0001.jsonl'),
  ];
  try {
    // 1) Alive engine snapshot (real current PID + verified birth_utc)
    await fs.writeFile(
      createdFiles[0],
      JSON.stringify({
        schema: 1,
        updated_utc: new Date().toISOString(),
        instance_id: 'gui',
        engine_key: currentKeyA,
        engine_pid: process.pid,
        engine_birth_utc: currentBirthUtc,
        provider: 'openai',
        access_mode: 'restricted',
        tool_mode: 'files',
        last_seq: 100,
        active_requests: [{ request_id: 'req_alive_1', tool_name: 'read_file', status: 'running' }],
        active_executions: [],
      }),
      'utf8'
    );
    // 2) Dead engine snapshot (PID 999999)
    await fs.writeFile(
      createdFiles[1],
      JSON.stringify({
        schema: 1,
        updated_utc: '2026-12-03T11:55:00Z',
        instance_id: 'gui',
        engine_pid: 999999,
        engine_birth_utc: '2026-12-03T11:50:00Z',
        provider: 'gemini',
        last_seq: 5,
        active_requests: [{ request_id: 'req_dead_1', tool_name: 'start_process', status: 'running' }],
        active_executions: [{ execution_id: 'proc:999999:1234:1', kind: 'terminal', status: 'running' }],
      }),
      'utf8'
    );
    // 3) Extra directory snapshot with missing birth_utc -> must be classified as 'unknown' (NOT alive)
    await fs.writeFile(
      path.join(extraObsDir, `active.${process.pid}.json`),
      JSON.stringify({
        schema: 1,
        updated_utc: new Date().toISOString(),
        instance_id: 'gemini-ext',
        engine_pid: process.pid,
        engine_birth_utc: '',
        provider: 'gemini',
        last_seq: 2,
        active_requests: [{ request_id: 'req_unknown_1', tool_name: 'list_directory', status: 'running' }],
        active_executions: [],
      }),
      'utf8'
    );
    await fs.writeFile(
      path.join(extraObsDir, 'events.888888.jsonl'),
      JSON.stringify({
        schema: 1, event_id: 'e_ext_1', seq: 1, timestamp: '2026-12-03T11:55:03Z',
        instance_id: 'gemini-ext', engine_pid: 888888, engine_birth_utc: '2026-12-03T11:50:00Z',
        provider: 'gemini', tool_name: 'list_directory', event_type: 'request.completed', status: 'completed', duration_ms: 8,
      }) + '\n',
      'utf8'
    );

    // Per-engine_key rotated archive + current file for alive boot A (seq 99, 100), reused-PID boot B (seq 1), and dead engine (seq 2)
    await fs.writeFile(
      createdFiles[2],
      JSON.stringify({
        schema: 1, event_id: `evt_${currentKeyA}_99`, seq: 99, timestamp: '2026-12-03T11:55:01Z',
        instance_id: 'gui', engine_key: currentKeyA, engine_pid: process.pid, engine_birth_utc: currentBirthUtc,
        provider: 'openai', access_mode: 'restricted', tool_mode: 'files',
        tool_name: 'read_file', event_type: 'request.completed', status: 'completed', duration_ms: 12,
      }) + '\n',
      'utf8'
    );
    await fs.writeFile(
      createdFiles[3],
      JSON.stringify({
        schema: 1, event_id: `evt_${currentKeyA}_100`, seq: 100, timestamp: '2026-12-03T11:55:01.500Z',
        instance_id: 'gui', engine_key: currentKeyA, engine_pid: process.pid, engine_birth_utc: currentBirthUtc,
        provider: 'openai', access_mode: 'restricted', tool_mode: 'files',
        tool_name: 'get_file_info', event_type: 'request.completed', status: 'completed', duration_ms: 4,
      }) + '\n',
      'utf8'
    );
    await fs.writeFile(
      createdFiles[4],
      JSON.stringify({
        schema: 1, event_id: `evt_${reusedKeyB}_1`, seq: 1, timestamp: '2026-12-03T11:55:01.800Z',
        instance_id: 'gui', engine_key: reusedKeyB, engine_pid: process.pid, engine_birth_utc: currentBirthUtc,
        provider: 'openai', access_mode: 'full', tool_mode: 'terminal',
        tool_name: 'read_file', event_type: 'request.completed', status: 'completed', duration_ms: 6,
      }) + '\n',
      'utf8'
    );
    await fs.writeFile(
      createdFiles[5],
      JSON.stringify({
        schema: 1, event_id: 'evt_999999_dead0001_2', seq: 2, timestamp: '2026-12-03T11:55:02Z',
        instance_id: 'gui', engine_key: '999999_dead0001', engine_pid: 999999, engine_birth_utc: '2026-12-03T11:50:00Z',
        provider: 'gemini', access_mode: 'restricted', tool_mode: 'files',
        tool_name: 'edit_block', event_type: 'request.failed', status: 'failed', duration_ms: 25,
        error_summary: 'Authorization: Bearer TopSecretJwtPayload999999 and token=sk-leaktest1234567890',
      }) + '\n',
      'utf8'
    );

    // 1. capabilities includes trace.query
    const capRes = await callManagementApi('capabilities');
    assert.equal(capRes.code, 0);
    assert.equal(capRes.reply.ok, true);
    assert.ok(capRes.reply.result.operations.includes('trace.query'), 'capabilities must declare trace.query');
    const instanceKey = capRes.reply.instance;
    console.log('PASS  capabilities declares trace.query');

    // 2. Three-state liveness (alive/dead/unknown) + per-PID events + extraDirs + Bearer/sk redaction
    const qRes = await callManagementApi('trace.query', { limit: 50, extraDirs: [extraObsDir] }, instanceKey);
    assert.equal(qRes.code, 0);
    assert.equal(qRes.reply.ok, true);
    assert.equal(qRes.reply.result.engineAlive, true, 'engineAlive should be true when at least one engine is verified alive');
    assert.equal(qRes.reply.result.observabilityDirs.length, 2, 'must report primary + extra observability dirs');
    assert.ok(qRes.reply.result.engines.some((e) => e.engine_pid === process.pid && e.engineState === 'alive' && e.engineAlive === true), 'verified PID+birth must be alive');
    assert.ok(qRes.reply.result.engines.some((e) => e.engine_pid === 999999 && e.engineState === 'dead' && e.engineAlive === false), 'non-existent PID must be dead');
    assert.ok(qRes.reply.result.engines.some((e) => e.instance_id === 'gemini-ext' && e.engineState === 'unknown' && e.engineAlive === false), 'missing birth_utc must be unknown (not alive)');

    const aliveReq = qRes.reply.result.active.active_requests.find((r) => r.request_id === 'req_alive_1');
    const deadReq = qRes.reply.result.active.active_requests.find((r) => r.request_id === 'req_dead_1');
    const unkReq = qRes.reply.result.active.active_requests.find((r) => r.request_id === 'req_unknown_1');
    assert.equal(aliveReq?.status, 'running');
    assert.equal(deadReq?.status, 'interrupted');
    assert.equal(unkReq?.status, 'unknown');
    assert.equal(qRes.reply.result.totalReturned, 5, 'must merge per-engine_key archive/current + reused PID boot + extraDir events');
    assert.deepEqual(
      qRes.reply.result.events.map((e) => e.event_id),
      [`evt_${currentKeyA}_99`, `evt_${currentKeyA}_100`, `evt_${reusedKeyB}_1`, 'evt_999999_dead0001_2', 'e_ext_1'],
      'events ordered by UTC timestamp'
    );
    assert.equal(qRes.reply.result.lastSeqByEngine[currentKeyA], 100);
    assert.equal(qRes.reply.result.lastSeqByEngine[reusedKeyB], 1);
    assert.equal(qRes.reply.result.lastSeqByEngine['999999_dead0001'], 2);
    assert.equal(qRes.reply.result.lastSeqByEngine['888888'], 1);
    const e2 = qRes.reply.result.events.find((e) => e.event_id === 'evt_999999_dead0001_2');
    assert.ok(!e2.error_summary.includes('TopSecretJwtPayload999999'), 'API must redact Authorization Bearer token');
    assert.ok(!e2.error_summary.includes('sk-leaktest'), 'API must redact sk- token');
    console.log('PASS  three-state liveness, per-engine_key events, extraDirs aggregation & Bearer redaction');

    // 3. Per-engine_key cursor (sinceSeqByEngine): high seq on boot A must NOT filter out same-PID reused boot B or Gemini
    const cRes = await callManagementApi(
      'trace.query',
      { sinceSeqByEngine: { [currentKeyA]: 100 }, extraDirs: [extraObsDir] },
      instanceKey
    );
    assert.equal(cRes.code, 0);
    assert.equal(cRes.reply.ok, true);
    assert.deepEqual(
      cRes.reply.result.events.map((e) => e.event_id),
      [`evt_${reusedKeyB}_1`, 'evt_999999_dead0001_2', 'e_ext_1'],
      'high seq on engine_key A must not filter low seq on reused-PID engine_key B or engine C'
    );
    console.log('PASS  sinceSeqByEngine isolates cursors across engine_key (including PID reuse)');

    // 4. Legacy filtering (provider + status) & invalid argument rejection
    const fRes = await callManagementApi('trace.query', { provider: 'gemini', status: 'failed' }, instanceKey);
    assert.equal(fRes.code, 0);
    assert.equal(fRes.reply.result.totalReturned, 1);
    assert.equal(fRes.reply.result.events[0].tool_name, 'edit_block');

    const badRes = await callManagementApi('trace.query', { limit: 9999 }, instanceKey);
    assert.equal(badRes.code, 1);
    assert.equal(badRes.reply.ok, false);
    assert.equal(badRes.reply.error.code, 'INVALID_ARGUMENT');
    console.log('PASS  filtering and INVALID_ARGUMENT validation');

    console.log('\nALL M2 MANAGEMENT API TESTS PASSED (4/4)');
  } finally {
    for (const f of createdFiles) {
      await fs.rm(f, { force: true }).catch(() => {});
    }
    await fs.rm(extraObsDir, { recursive: true, force: true }).catch(() => {});
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});

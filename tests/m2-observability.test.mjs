// M2 Observability end-to-end runtime verification suite.
// Tests: single call, redaction, error/rejection, long-running process (detached + exit + failure),
// search execution, same-client parallel requests, dual-provider (ChatGPT + Gemini) parallel isolation,
// graceful shutdown flush, and Restricted permission boundary preservation.
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import path from 'node:path';
import { createRequire } from 'node:module';

const workspace = path.resolve(import.meta.dirname, '..');
const require = createRequire(path.join(workspace, 'engine/upstream/package.json'));
const { Client } = require('@modelcontextprotocol/sdk/client/index.js');
const { StdioClientTransport } = require('@modelcontextprotocol/sdk/client/stdio.js');

const engineEntry = path.join(workspace, 'engine/stdio.mjs');
const testWorkspace = path.join(workspace, 'engine/workspace');
const testRunId = `m2test_${Date.now()}`;
const sandboxDir = path.join(testWorkspace, testRunId);

async function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

async function readEvents(stateDir) {
  const dir = path.join(stateDir, 'observability');
  let names;
  try {
    names = await fs.readdir(dir);
  } catch (err) {
    if (err.code === 'ENOENT') return [];
    throw err;
  }
  const pidGroups = new Map();
  for (const name of names) {
    let m = /^events\.(\d+(?:_[a-f0-9]+)?)\.1\.jsonl$/.exec(name);
    if (m) {
      const g = pidGroups.get(m[1]) ?? { archive: null, current: null };
      g.archive = name;
      pidGroups.set(m[1], g);
      continue;
    }
    m = /^events\.(\d+(?:_[a-f0-9]+)?)\.jsonl$/.exec(name);
    if (m) {
      const g = pidGroups.get(m[1]) ?? { archive: null, current: null };
      g.current = name;
      pidGroups.set(m[1], g);
    }
  }
  const orderedFiles = [];
  for (const [, g] of [...pidGroups.entries()].sort((a, b) => a[0].localeCompare(b[0]))) {
    if (g.archive) orderedFiles.push(g.archive);
    if (g.current) orderedFiles.push(g.current);
  }
  if (names.includes('events.1.jsonl')) orderedFiles.push('events.1.jsonl');
  if (names.includes('events.jsonl')) orderedFiles.push('events.jsonl');

  const all = [];
  const seen = new Set();
  for (const file of orderedFiles) {
    try {
      const raw = await fs.readFile(path.join(dir, file), 'utf8');
      for (const line of raw.split(/\r?\n/)) {
        if (!line.trim()) continue;
        const ev = JSON.parse(line);
        if (ev.event_id && seen.has(ev.event_id)) continue;
        if (ev.event_id) seen.add(ev.event_id);
        all.push(ev);
      }
    } catch (err) {
      if (err.code !== 'ENOENT') throw err;
    }
  }
  return all;
}

async function readActiveForEngineKey(stateDir, engineKey) {
  const file = path.join(stateDir, 'observability', `active.${engineKey}.json`);
  try {
    return JSON.parse(await fs.readFile(file, 'utf8'));
  } catch (err) {
    if (err.code === 'ENOENT') return null;
    throw err;
  }
}

async function listActiveFiles(stateDir) {
  const dir = path.join(stateDir, 'observability');
  try {
    const names = await fs.readdir(dir);
    return names.filter((n) => /^active\.\d+(?:_[a-f0-9]+)?\.json$/.test(n));
  } catch {
    return [];
  }
}

async function waitForEvents(stateDir, predicate, timeoutMs = 6000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const events = await readEvents(stateDir);
    if (predicate(events)) return events;
    await sleep(60);
  }
  return readEvents(stateDir);
}

async function startEngineClient({ provider, instanceKey, terminal = false, clientName = 'm2-test-client', extraEnv = {} }) {
  const stateDir = path.join(workspace, 'engine/test-runtime');
  const transport = new StdioClientTransport({
    command: process.execPath,
    args: [engineEntry, '--test-run', ...(terminal ? ['--terminal'] : [])],
    cwd: testWorkspace,
    env: {
      ...process.env,
      LOCAL_DC_PROVIDER: provider,
      LOCAL_DC_INSTANCE_KEY: instanceKey,
      LOCAL_DC_OBSERVABILITY: '1',
      LOCAL_DC_TRANSPORT: '',
      LOCAL_DC_TUNNEL_TERMINAL: '',
      CONTROL_PLANE_API_KEY: '',
      ...extraEnv,
    },
    stderr: 'pipe',
  });
  const client = new Client({ name: clientName, version: '1.0.0' });
  await client.connect(transport, { timeout: 15000 });
  return { client, transport, stateDir };
}

async function main() {
  const stateDir = path.join(workspace, 'engine/test-runtime');
  await fs.rm(path.join(stateDir, 'observability'), { recursive: true, force: true });
  await fs.mkdir(sandboxDir, { recursive: true });

  const results = [];
  const record = (name, ok, detail = '') => {
    results.push({ name, ok, detail });
    console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ' — ' + detail : ''}`);
    if (!ok) throw new Error(`Test failed: ${name} (${detail})`);
  };

  try {
    // 1. Single call + redaction + permission preservation + rejection
    {
      const { client } = await startEngineClient({
        provider: 'openai',
        instanceKey: 'inst-m2-single',
        terminal: false,
        clientName: 'chatgpt-test',
      });

      const tools = (await client.listTools()).tools;
      record('Files mode tool count preserved (14)', tools.length === 14, `count=${tools.length}`);

      const secretFile = path.join(sandboxDir, 'secret-note.txt');
      const secretToken = 'sk-supersecret1234567890abcdef';
      const writeRes = await client.callTool({
        name: 'write_file',
        arguments: { path: secretFile, content: `TOP_SECRET_BODY ${secretToken}`, mode: 'rewrite' },
      });
      assert.ok(!writeRes.isError, `write_file failed: ${JSON.stringify(writeRes)}`);
      await client.callTool({
        name: 'read_file',
        arguments: { path: secretFile },
      });

      // Rejected terminal tool in files mode
      const rejectedRes = await client.callTool({
        name: 'start_process',
        arguments: { command: 'echo forbidden' },
      });
      assert.equal(rejectedRes.isError, true);

      // Restricted boundary test (outside allowed root)
      const outsideRes = await client.callTool({
        name: 'read_file',
        arguments: { path: 'C:\\Windows\\win.ini' },
      });
      assert.equal(outsideRes.isError, true);

      // Credential redaction test: Authorization: Bearer / Basic in error text
      const bearerToken = 'BearerSecretToken9876543210XYZ';
      const basicToken = 'dXNlcjpzdXBlcnNlY3JldHBhc3M=';
      const errWithCred = await client.callTool({
        name: 'read_file',
        arguments: {
          path: secretFile,
          offset: `Authorization: Bearer ${bearerToken} and Authorization: Basic ${basicToken}`,
        },
      });
      assert.equal(errWithCred.isError, true);

      // UI-origin isolation test: origin:'ui' must NOT emit any agent observability events
      const uiCallRes = await client.callTool({
        name: 'get_file_info',
        arguments: { path: secretFile, origin: 'ui' },
      });
      assert.ok(!uiCallRes.isError, `uiCallRes failed: ${JSON.stringify(uiCallRes)}`);

      const events = await waitForEvents(
        stateDir,
        (evts) => evts.filter((e) => e.event_type === 'request.completed').length >= 2 &&
          evts.some((e) => e.event_type === 'request.rejected') &&
          evts.filter((e) => e.event_type === 'request.failed').length >= 2
      );

      assert.ok(events.some((e) => e.event_type === 'engine.started' && e.provider === 'openai' && e.instance_id === 'inst-m2-single'));
      const writeReceived = events.find((e) => e.tool_name === 'write_file' && e.event_type === 'request.received');
      const writeCompleted = events.find((e) => e.tool_name === 'write_file' && e.event_type === 'request.completed');
      assert.ok(writeReceived && writeCompleted && typeof writeCompleted.duration_ms === 'number' && writeCompleted.request_id);
      assert.equal(writeReceived.request_id, writeCompleted.request_id);
      assert.equal(writeReceived.arg_summary?.target, `${testRunId}/secret-note.txt`);
      // Verify Session/Task are null when client does not provide them (no guessed clustering)
      assert.equal(writeReceived.session_id, null);
      assert.equal(writeReceived.task_id, null);
      // Verify UI-origin call produced ZERO observability events
      assert.equal(events.filter((e) => e.tool_name === 'get_file_info').length, 0, 'origin:ui call must not be recorded');

      const pid = writeCompleted.engine_pid;
      const engineKey = writeCompleted.engine_key;
      assert.ok(typeof engineKey === 'string' && engineKey.startsWith(`${pid}_`), 'engine_key must include pid + boot id');
      assert.ok(writeCompleted.event_id.startsWith(`evt_${engineKey}_`), 'event_id must be scoped by engine_key');
      assert.equal(writeCompleted.access_mode, 'restricted', 'restricted access_mode must be recorded');
      assert.equal(writeCompleted.tool_mode, 'files', 'files tool_mode must be recorded');
      const rawJsonl = await fs.readFile(path.join(stateDir, 'observability', `events.${engineKey}.jsonl`), 'utf8');
      assert.ok(!rawJsonl.includes('TOP_SECRET_BODY'), 'File content leaked into events.<engine_key>.jsonl');
      assert.ok(!rawJsonl.includes(secretToken), 'Secret token leaked into events.<engine_key>.jsonl');
      assert.ok(!rawJsonl.includes(bearerToken), 'Authorization Bearer token leaked into events.<engine_key>.jsonl');
      assert.ok(!rawJsonl.includes(basicToken), 'Authorization Basic token leaked into events.<engine_key>.jsonl');

      // Verify strictly monotonic seq within same engine_key
      const pidEvents = events.filter((e) => e.engine_key === engineKey);
      for (let i = 1; i < pidEvents.length; i++) {
        assert.ok(pidEvents[i].seq > pidEvents[i - 1].seq, 'seq must be strictly monotonic');
      }

      await client.close();
      const afterClose = await waitForEvents(stateDir, (evts) => evts.some((e) => e.engine_pid === pid && e.event_type === 'engine.stopping'));
      assert.ok(afterClose.some((e) => e.engine_pid === pid && e.event_type === 'engine.stopping'));

      record('Single tool lifecycle, redaction, rejection & shutdown flush', true, `events=${afterClose.length}`);
    }

    // 2. Long-running process (detached + later exit + non-zero exit) & search execution
    {
      await fs.rm(path.join(stateDir, 'observability'), { recursive: true, force: true });
      const { client } = await startEngineClient({
        provider: 'openai',
        instanceKey: 'inst-m2-exec',
        terminal: true,
        clientName: 'chatgpt-terminal-test',
      });

      const tools = (await client.listTools()).tools;
      record('Terminal mode tool count preserved (21)', tools.length === 21, `count=${tools.length}`);

      // Long-running command: timeout_ms=150 so start_process detaches while node sleeps 700ms
      const startRes = await client.callTool({
        name: 'start_process',
        arguments: {
          command: 'node -e "setTimeout(() => { console.log(\'M2_DONE\'); }, 700)"',
          timeout_ms: 150,
        },
      });
      assert.ok(!startRes.isError);

      // Snapshot should briefly show active execution before 700ms elapses
      await sleep(140);
      const activeFiles = await listActiveFiles(stateDir);
      let sawActiveExec = false;
      for (const f of activeFiles) {
        const snap = JSON.parse(await fs.readFile(path.join(stateDir, 'observability', f), 'utf8'));
        if (snap.active_executions && snap.active_executions.length >= 1) sawActiveExec = true;
      }

      // Wait for process exit event
      const execEvents = await waitForEvents(
        stateDir,
        (evts) => evts.some((e) => e.execution_kind === 'terminal' && e.event_type === 'execution.completed'),
        6000
      );
      const reqDone = execEvents.find((e) => e.tool_name === 'start_process' && e.event_type === 'request.completed');
      const execStart = execEvents.find((e) => e.execution_kind === 'terminal' && e.event_type === 'execution.started');
      const execEnd = execEvents.find((e) => e.execution_kind === 'terminal' && e.event_type === 'execution.completed');

      assert.ok(reqDone?.detached === true, 'start_process should be marked detached');
      assert.ok(execStart && execEnd, 'terminal execution start/end events required');
      assert.equal(execStart.execution_id, execEnd.execution_id);
      assert.equal(execStart.request_id, reqDone.request_id);
      assert.equal(execEnd.request_id, reqDone.request_id);
      assert.equal(execEnd.exit_code, 0);

      // Failing process (exit code 2)
      await client.callTool({
        name: 'start_process',
        arguments: { command: 'node -e "process.exit(2)"', timeout_ms: 3000 },
      });
      const failEvents = await waitForEvents(
        stateDir,
        (evts) => evts.some((e) => e.execution_kind === 'terminal' && e.event_type === 'execution.failed' && e.exit_code !== 0 && e.exit_code !== null),
        5000
      );
      assert.ok(failEvents.some((e) => e.execution_kind === 'terminal' && e.event_type === 'execution.failed' && e.exit_code !== 0 && e.exit_code !== null));

      // Search session lifecycle
      const searchRes = await client.callTool({
        name: 'start_search',
        arguments: { path: sandboxDir, pattern: 'secret-note', searchType: 'files' },
      });
      assert.ok(!searchRes.isError);
      const searchEvents = await waitForEvents(
        stateDir,
        (evts) => evts.some((e) => e.execution_kind === 'search' && e.event_type === 'execution.completed'),
        5000
      );
      assert.ok(searchEvents.some((e) => e.execution_kind === 'search' && e.event_type === 'execution.started'));
      assert.ok(searchEvents.some((e) => e.execution_kind === 'search' && e.event_type === 'execution.completed'));

      await client.close();
      record('Long-running process (detached/exit/fail) & search execution linkage', true, `activeSnapshotSeen=${sawActiveExec}`);
    }

    // 3. Same-client parallel requests (6 concurrent calls, zero cross-talk)
    {
      await fs.rm(path.join(stateDir, 'observability'), { recursive: true, force: true });
      const { client } = await startEngineClient({
        provider: 'openai',
        instanceKey: 'inst-m2-parallel',
        terminal: false,
      });

      const files = [];
      for (let i = 0; i < 6; i++) {
        const fp = path.join(sandboxDir, `par-${i}.txt`);
        await fs.writeFile(fp, `parallel file ${i}\n`, 'utf8');
        files.push(fp);
      }

      const replies = await Promise.all(
        files.map((fp) => client.callTool({ name: 'read_file', arguments: { path: fp } }))
      );
      assert.ok(replies.every((r) => !r.isError));

      const events = await waitForEvents(
        stateDir,
        (evts) => evts.filter((e) => e.tool_name === 'read_file' && e.event_type === 'request.completed').length === 6
      );
      const received = events.filter((e) => e.tool_name === 'read_file' && e.event_type === 'request.received');
      const completed = events.filter((e) => e.tool_name === 'read_file' && e.event_type === 'request.completed');
      assert.equal(received.length, 6);
      assert.equal(completed.length, 6);

      const reqIds = new Set(received.map((e) => e.request_id));
      assert.equal(reqIds.size, 6, 'Each parallel request must have a unique request_id');
      for (const id of reqIds) {
        assert.ok(completed.some((e) => e.request_id === id), `Missing completed event for ${id}`);
      }
      const targets = new Set(received.map((e) => e.arg_summary?.target));
      assert.equal(targets.size, 6, 'Each parallel request must preserve its own target summary');

      await client.close();
      record('Same-client 6x parallel requests without cross-talk', true, 'uniqueRequestIds=6');
    }

    // 4. Dual-provider parallel (ChatGPT + Gemini concurrently)
    {
      await fs.rm(path.join(stateDir, 'observability'), { recursive: true, force: true });
      const [openaiClient, geminiClient] = await Promise.all([
        startEngineClient({ provider: 'openai', instanceKey: 'inst-chatgpt', terminal: false, clientName: 'openai-mcp' }),
        startEngineClient({ provider: 'gemini', instanceKey: 'inst-gemini', terminal: false, clientName: 'ldc-gemini-adapter' }),
      ]);

      await Promise.all([
        openaiClient.client.callTool({ name: 'list_directory', arguments: { path: sandboxDir, depth: 1 } }),
        geminiClient.client.callTool({ name: 'get_file_info', arguments: { path: path.join(sandboxDir, 'par-0.txt') } }),
        openaiClient.client.callTool({ name: 'get_file_info', arguments: { path: path.join(sandboxDir, 'par-1.txt') } }),
        geminiClient.client.callTool({ name: 'list_directory', arguments: { path: sandboxDir, depth: 1 } }),
      ]);

      const events = await waitForEvents(
        stateDir,
        (evts) =>
          evts.filter((e) => e.provider === 'openai' && e.event_type === 'request.completed').length >= 2 &&
          evts.filter((e) => e.provider === 'gemini' && e.event_type === 'request.completed').length >= 2
      );

      const openaiCompleted = events.filter((e) => e.provider === 'openai' && e.event_type === 'request.completed');
      const geminiCompleted = events.filter((e) => e.provider === 'gemini' && e.event_type === 'request.completed');
      assert.equal(openaiCompleted.length, 2);
      assert.equal(geminiCompleted.length, 2);
      assert.ok(openaiCompleted.every((e) => e.instance_id === 'inst-chatgpt'));
      assert.ok(geminiCompleted.every((e) => e.instance_id === 'inst-gemini'));
      assert.notEqual(openaiCompleted[0].engine_pid, geminiCompleted[0].engine_pid);

      // Verify per-engine_key active.<engine_key>.json and events.<engine_key>.jsonl coexist without overwriting each other
      await sleep(150);
      const openaiKey = openaiCompleted[0].engine_key;
      const geminiKey = geminiCompleted[0].engine_key;
      const activeOpenai = await readActiveForEngineKey(stateDir, openaiKey);
      const activeGemini = await readActiveForEngineKey(stateDir, geminiKey);
      assert.ok(activeOpenai && activeOpenai.provider === 'openai' && activeOpenai.engine_key === openaiKey, 'OpenAI per-engine active snapshot must exist');
      assert.ok(activeGemini && activeGemini.provider === 'gemini' && activeGemini.engine_key === geminiKey, 'Gemini per-engine active snapshot must exist');
      const obsFiles = await fs.readdir(path.join(stateDir, 'observability'));
      assert.ok(obsFiles.includes(`events.${openaiKey}.jsonl`), 'OpenAI per-engine events file must exist');
      assert.ok(obsFiles.includes(`events.${geminiKey}.jsonl`), 'Gemini per-engine events file must exist');

      await Promise.all([openaiClient.client.close(), geminiClient.client.close()]);
      record('Dual-provider (ChatGPT + Gemini) parallel event & active snapshot isolation', true, 'openai=2, gemini=2, 2 active.<key>.json, 2 events.<key>.jsonl');
    }

    // 5. Concurrent dual-engine event rotation (events.<key>.jsonl -> events.<key>.1.jsonl without cross-process race)
    {
      await fs.rm(path.join(stateDir, 'observability'), { recursive: true, force: true });
      const [c1, c2] = await Promise.all([
        startEngineClient({
          provider: 'openai',
          instanceKey: 'inst-m2-rot-1',
          terminal: false,
          extraEnv: { LOCAL_DC_OBSERVABILITY_MAX_BYTES: '1024' },
        }),
        startEngineClient({
          provider: 'gemini',
          instanceKey: 'inst-m2-rot-2',
          terminal: false,
          extraEnv: { LOCAL_DC_OBSERVABILITY_MAX_BYTES: '1024' },
        }),
      ]);
      await Promise.all([
        (async () => {
          for (let i = 0; i < 6; i++) {
            await c1.client.callTool({ name: 'list_directory', arguments: { path: sandboxDir, depth: 1 } });
            await sleep(45);
          }
        })(),
        (async () => {
          for (let i = 0; i < 6; i++) {
            await c2.client.callTool({ name: 'get_file_info', arguments: { path: path.join(sandboxDir, 'par-0.txt') } });
            await sleep(45);
          }
        })(),
      ]);
      await Promise.all([c1.client.close(), c2.client.close()]);
      await sleep(150);
      const obsDir = path.join(stateDir, 'observability');
      const files = await fs.readdir(obsDir);
      const archives = files.filter((f) => /^events\.\d+(?:_[a-f0-9]+)?\.1\.jsonl$/.test(f));
      const actives = files.filter((f) => /^events\.\d+(?:_[a-f0-9]+)?\.jsonl$/.test(f));
      assert.equal(archives.length, 2, `Both engines must create independent rotated archives: ${files.join(',')}`);
      assert.equal(actives.length, 2, `Both engines must keep independent active event files: ${files.join(',')}`);
      const allRotEvents = await readEvents(stateDir);
      assert.ok(allRotEvents.filter((e) => e.provider === 'openai' && e.event_type === 'request.completed').length >= 1);
      assert.ok(allRotEvents.filter((e) => e.provider === 'gemini' && e.event_type === 'request.completed').length >= 1);
      record('Dual-engine concurrent rotation isolates events.<engine_key>.1.jsonl without races', true, `archives=${archives.join(',')}`);
    }

    console.log(`\nALL M2 OBSERVABILITY TESTS PASSED (${results.length}/${results.length})`);
  } finally {
    await fs.rm(sandboxDir, { recursive: true, force: true }).catch(() => {});
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});

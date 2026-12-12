// Package B unit + privacy boundary + E2E verification suite.
// Verifies:
// 1. Restricted mode relative path summary inside LOCAL_DC_ROOT (nested & root)
// 2. Sibling prefix spoof (Project vs Project-Backup) falls back to basename
// 3. Outside-root absolute path falls back to basename (never leaks absolute path)
// 4. Junction / reparse point inside root pointing outside falls back to basename
// 5. Non-existent write targets validated via nearest existing parent (inside -> relative, outside -> basename)
// 6. Full mode ALWAYS falls back to basename even for paths inside LOCAL_DC_ROOT
// 7. Numeric-only result_bytes & result_lines (UTF-8 multi-byte + newline counting) and exception safety
// 8. End-to-end MCP tool call writes relative path + numeric result_bytes/result_lines with zero raw content leakage
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';

const workspace = path.resolve(import.meta.dirname, '..');
const obsModuleUrl = pathToFileURL(path.join(workspace, 'engine/upstream/dist/utils/observability.js')).href;
const { safePathSummary, computeResultMetrics, summarizeToolArgs } = await import(obsModuleUrl);

const require = createRequire(path.join(workspace, 'engine/upstream/package.json'));
const { Client } = require('@modelcontextprotocol/sdk/client/index.js');
const { StdioClientTransport } = require('@modelcontextprotocol/sdk/client/stdio.js');

async function main() {
  const tempBase = await fs.mkdtemp(path.join(os.tmpdir(), 'ldc-pkgb-'));
  const projectRoot = path.join(tempBase, 'Project');
  const siblingSpoof = path.join(tempBase, 'Project-Backup');
  const outsideDir = path.join(tempBase, 'OutsideSecret');
  const prevRoot = process.env.LOCAL_DC_ROOT;
  const prevAccess = process.env.LOCAL_DC_FILE_ACCESS;

  try {
    await fs.mkdir(path.join(projectRoot, 'src', 'nested'), { recursive: true });
    await fs.mkdir(siblingSpoof, { recursive: true });
    await fs.mkdir(outsideDir, { recursive: true });

    const insideFile = path.join(projectRoot, 'src', 'nested', 'demo.ts');
    const spoofFile = path.join(siblingSpoof, 'secret.txt');
    const outsideFile = path.join(outsideDir, 'hosts');
    await fs.writeFile(insideFile, 'hello\n', 'utf8');
    await fs.writeFile(spoofFile, 'spoof\n', 'utf8');
    await fs.writeFile(outsideFile, 'outside\n', 'utf8');

    // Create a Windows junction inside projectRoot pointing to outsideDir
    const escapeJunction = path.join(projectRoot, 'escape-link');
    await fs.symlink(outsideDir, escapeJunction, 'junction');
    const viaJunctionFile = path.join(escapeJunction, 'hosts');

    // --- Unit & privacy boundary tests ---
    process.env.LOCAL_DC_ROOT = projectRoot;
    process.env.LOCAL_DC_FILE_ACCESS = 'restricted';

    // 1. Inside authorized root -> relative path with '/'
    assert.equal(safePathSummary(insideFile), 'src/nested/demo.ts');
    assert.equal(safePathSummary(projectRoot), '.');
    console.log('PASS  Restricted mode emits relative path inside LOCAL_DC_ROOT');

    // 2. Prefix-spoof sibling directory -> basename fallback
    assert.equal(safePathSummary(spoofFile), 'secret.txt');
    assert.ok(!safePathSummary(spoofFile).includes('Project-Backup'));
    console.log('PASS  Sibling prefix spoof (Project vs Project-Backup) falls back to basename');

    // 3. Outside root -> basename fallback
    assert.equal(safePathSummary(outsideFile), 'hosts');
    assert.equal(safePathSummary('C:\\Windows\\System32\\drivers\\etc\\hosts'), 'hosts');
    console.log('PASS  Outside-root path falls back to basename (never leaks absolute path)');

    // 4. Junction / reparse point inside root pointing outside -> basename fallback
    assert.equal(safePathSummary(escapeJunction), 'escape-link');
    assert.equal(safePathSummary(viaJunctionFile), 'hosts');
    console.log('PASS  Junction / reparse point falls back to basename');

    // 5. Non-existent write targets validated via nearest existing parent
    const newInside = path.join(projectRoot, 'src', 'brand-new', 'created.txt');
    const newOutside = path.join(siblingSpoof, 'brand-new', 'evil.txt');
    const newViaJunction = path.join(escapeJunction, 'sub', 'evil2.txt');
    assert.equal(safePathSummary(newInside), 'src/brand-new/created.txt');
    assert.equal(safePathSummary(newOutside), 'evil.txt');
    assert.equal(safePathSummary(newViaJunction), 'evil2.txt');
    console.log('PASS  Non-existent write target validated via nearest existing parent');

    // 6. Full mode ALWAYS returns basename even for paths inside LOCAL_DC_ROOT
    process.env.LOCAL_DC_FILE_ACCESS = 'full';
    assert.equal(safePathSummary(insideFile), 'demo.ts');
    assert.equal(summarizeToolArgs('read_file', { path: insideFile })?.target, 'demo.ts');
    console.log('PASS  Full mode strictly falls back to basename');

    // 7. Numeric-only result_bytes & result_lines + exception safety
    const m1 = computeResultMetrics({ content: [{ type: 'text', text: 'hello\n世界\n' }] });
    assert.deepEqual(m1, { result_bytes: Buffer.byteLength('hello\n世界\n', 'utf8'), result_lines: 2 });
    const m2 = computeResultMetrics({ content: [{ type: 'text', text: 'line1\nline2' }] });
    assert.deepEqual(m2, { result_bytes: 11, result_lines: 2 });
    const m3 = computeResultMetrics({ content: [{ type: 'image', data: 'abc' }] });
    assert.equal(m3, null);
    const throwingObj = { get content() { throw new Error('boom'); } };
    assert.equal(computeResultMetrics(throwingObj), null, 'metrics failure must never throw');
    console.log('PASS  Numeric-only result_bytes/result_lines calculation and exception safety');

    // --- End-to-end MCP call verification ---
    const engineEntry = path.join(workspace, 'engine/stdio.mjs');
    const testWorkspace = path.join(workspace, 'engine/workspace');
    const stateDir = path.join(workspace, 'engine/test-runtime');
    const e2eSub = path.join(testWorkspace, `pkgb_${Date.now()}`, 'sub');
    await fs.rm(path.join(stateDir, 'observability'), { recursive: true, force: true });
    await fs.mkdir(e2eSub, { recursive: true });

    try {
      const transport = new StdioClientTransport({
        command: process.execPath,
        args: [engineEntry, '--test-run'],
        cwd: testWorkspace,
        env: {
          ...process.env,
          LOCAL_DC_PROVIDER: 'openai',
          LOCAL_DC_INSTANCE_KEY: 'inst-pkgb',
          LOCAL_DC_OBSERVABILITY: '1',
          LOCAL_DC_TRANSPORT: '',
          LOCAL_DC_FILE_ACCESS: undefined,
          LOCAL_DC_ROOT: undefined,
        },
        stderr: 'pipe',
      });
      const client = new Client({ name: 'pkgb-test', version: '1.0.0' });
      await client.connect(transport, { timeout: 15000 });

      const targetFile = path.join(e2eSub, 'sample.txt');
      const secretPayload = 'PRIVATE_LINE_ONE\nPRIVATE_LINE_TWO_中文\n';
      const wRes = await client.callTool({
        name: 'write_file',
        arguments: { path: targetFile, content: secretPayload, mode: 'rewrite' },
      });
      assert.ok(!wRes.isError);
      const rRes = await client.callTool({
        name: 'read_file',
        arguments: { path: targetFile },
      });
      assert.ok(!rRes.isError);
      await client.close();

      await new Promise((r) => setTimeout(r, 150));
      const obsDir = path.join(stateDir, 'observability');
      const files = (await fs.readdir(obsDir)).filter((f) => /^events\..+\.jsonl$/.test(f));
      assert.ok(files.length >= 1, 'events file must exist');
      const raw = await fs.readFile(path.join(obsDir, files[0]), 'utf8');
      assert.ok(!raw.includes('PRIVATE_LINE_ONE'), 'raw file content must NEVER appear in events JSONL');
      assert.ok(!raw.includes('PRIVATE_LINE_TWO'), 'raw file content must NEVER appear in events JSONL');

      const events = raw.split(/\r?\n/).filter((l) => l.trim()).map((l) => JSON.parse(l));
      const readRecv = events.find((e) => e.tool_name === 'read_file' && e.event_type === 'request.received');
      const readDone = events.find((e) => e.tool_name === 'read_file' && e.event_type === 'request.completed');
      assert.ok(readRecv && readDone);
      assert.ok(readRecv.arg_summary?.target?.endsWith('/sub/sample.txt'), `expected relative path, got: ${readRecv.arg_summary?.target}`);
      assert.ok(!readRecv.arg_summary.target.includes(':'), 'relative path must not contain drive letter');
      assert.ok(typeof readDone.result_bytes === 'number' && readDone.result_bytes > 0, 'result_bytes must be positive integer');
      assert.ok(typeof readDone.result_lines === 'number' && readDone.result_lines >= 2, 'result_lines must be positive integer');
      console.log(`PASS  E2E MCP call records relative target (${readRecv.arg_summary.target}) & numeric metrics (bytes=${readDone.result_bytes}, lines=${readDone.result_lines}) with zero content leakage`);
    } finally {
      await fs.rm(path.dirname(e2eSub), { recursive: true, force: true }).catch(() => {});
    }

    // 9. P1.2: Custom absolute shell path is sanitized to executable basename in both events and active snapshot
    const obsMod = await import(new URL('../engine/upstream/dist/utils/observability.js', import.meta.url));
    assert.equal(obsMod.sanitizeShellExecutableName('C:\\Users\\SecretOwner\\PrivateTools\\custom-pwsh.exe'), 'custom-pwsh.exe');
    assert.equal(obsMod.sanitizeShellExecutableName('"/opt/internal/bin/zsh"'), 'zsh');
    assert.equal(obsMod.sanitizeShellExecutableName('   '), null);
    assert.equal(obsMod.sanitizeShellExecutableName('..'), null);
    assert.equal(obsMod.sanitizeShellExecutableName('C:\\tools\\bad\x07shell.exe'), null);
    assert.equal(obsMod.sanitizeShellExecutableName('/usr/bin/ansi\x1b[31msh'), null);
    assert.equal(obsMod.sanitizeShellExecutableName('/usr/bin/del\x7fsh'), null);
    assert.equal(obsMod.sanitizeShellExecutableName('tab\tshell.exe'), null);

    const shellStateDir = path.join(tempBase, 'shell-privacy-state');
    await fs.mkdir(shellStateDir, { recursive: true });
    const { spawnSync } = await import('node:child_process');
    const obsUrl = new URL('../engine/upstream/dist/utils/observability.js', import.meta.url).href;
    const childCode = `
      const { observability } = await import(${JSON.stringify(obsUrl)});
      const execId = observability.recordTerminalStarted(88888, {
        shell: 'C:\\\\Users\\\\SecretOwner\\\\PrivateTools\\\\custom-pwsh.exe',
      });
      await new Promise((r) => setTimeout(r, 300));
      console.log(execId);
    `;
    const run = spawnSync(process.execPath, ['--input-type=module', '-e', childCode], {
      env: { ...process.env, LOCAL_DC_STATE_DIR: shellStateDir },
      encoding: 'utf8',
      windowsHide: true,
    });
    assert.equal(run.status, 0, run.stderr);
    const execId = run.stdout.trim();
    const shellObsDir = path.join(shellStateDir, 'observability');
    const evFiles = (await fs.readdir(shellObsDir)).filter((f) => /^events\..+\.jsonl$/.test(f));
    const snapFiles = (await fs.readdir(shellObsDir)).filter((f) => /^active\..+\.json$/.test(f));
    assert.ok(evFiles.length >= 1, 'shell privacy events file must exist');
    assert.ok(snapFiles.length >= 1, 'shell privacy active snapshot must exist');
    const evRaw = await fs.readFile(path.join(shellObsDir, evFiles[0]), 'utf8');
    const snapRaw = await fs.readFile(path.join(shellObsDir, snapFiles[0]), 'utf8');
    assert.ok(!evRaw.includes('SecretOwner') && !evRaw.includes('PrivateTools'), 'events JSONL must not leak absolute shell path');
    assert.ok(!snapRaw.includes('SecretOwner') && !snapRaw.includes('PrivateTools'), 'active snapshot must not leak absolute shell path');
    const startedEv = evRaw.split(/\r?\n/).filter((l) => l.trim()).map((l) => JSON.parse(l))
      .find((e) => e.execution_id === execId && e.event_type === 'execution.started');
    assert.ok(startedEv, 'execution.started event must exist');
    assert.equal(startedEv.arg_summary?.shell, 'custom-pwsh.exe');
    const snapObj = JSON.parse(snapRaw);
    const activeExec = (snapObj.active_executions ?? []).find((x) => x.execution_id === execId);
    assert.ok(activeExec, 'active snapshot must contain running terminal execution');
    assert.equal(activeExec.detail?.shell, 'custom-pwsh.exe');
    console.log('PASS  P1.2 custom absolute shell path sanitized to executable basename in events and active snapshot');

    console.log('\nALL PACKAGE B TESTS PASSED (9/9)');
  } finally {
    if (prevRoot === undefined) delete process.env.LOCAL_DC_ROOT;
    else process.env.LOCAL_DC_ROOT = prevRoot;
    if (prevAccess === undefined) delete process.env.LOCAL_DC_FILE_ACCESS;
    else process.env.LOCAL_DC_FILE_ACCESS = prevAccess;
    await fs.rm(tempBase, { recursive: true, force: true }).catch(() => {});
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});

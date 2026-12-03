import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const hostScript = join(here, 'host.mjs');

async function waitForFile(path, timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (existsSync(path)) return;
    await new Promise(r => setTimeout(r, 150));
  }
  throw Error(`Timed out waiting for ${path}`);
}

async function waitForExit(pid, timeoutMs = 10000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try { process.kill(pid, 0); }
    catch (err) { if (err.code === 'ESRCH') return; }
    await new Promise(r => setTimeout(r, 150));
  }
  throw Error(`Process ${pid} did not exit within ${timeoutMs}ms`);
}

test('detached host runs across stateless control calls, enforces token auth, and shuts down cleanly', async () => {
  const runtime = mkdtempSync(join(tmpdir(), 'ldc-gemini-host-'));
  const instanceId = 'gemini-host-test';
  const instanceDir = join(runtime, instanceId);
  const hostFile = join(instanceDir, 'host.json');
  const tokenFile = join(instanceDir, 'host-token.txt');

  const child = spawn(process.execPath, [hostScript, '--runtime', runtime, '--instance', instanceId], {
    detached: true,
    windowsHide: true,
    stdio: 'ignore'
  });
  child.unref();

  try {
    await waitForFile(hostFile, 25000);
    assert.equal(existsSync(tokenFile), true);
    const meta = JSON.parse(readFileSync(hostFile, 'utf8'));
    const token = readFileSync(tokenFile, 'utf8').trim();
    assert.equal(meta.schema, 1);
    assert.equal(meta.instanceId, instanceId);
    assert.equal(meta.pid, child.pid);
    assert.ok(meta.controlPort > 0 && meta.controlPort <= 65535);

    const baseUrl = `http://127.0.0.1:${meta.controlPort}`;

    // Unauthorized request must be rejected with 401
    const unauth = await fetch(`${baseUrl}/status`);
    assert.equal(unauth.status, 401);

    // Cross-origin request must be rejected with 403
    const withOrigin = await fetch(`${baseUrl}/status`, {
      headers: { Authorization: `Bearer ${token}`, Origin: 'https://evil.example' }
    });
    assert.equal(withOrigin.status, 403);

    // Authorized status read succeeds
    const statusRes = await fetch(`${baseUrl}/status`, {
      headers: { Authorization: `Bearer ${token}` }
    });
    assert.equal(statusRes.status, 200);
    const body = await statusRes.json();
    assert.equal(body.ok, true);
    assert.equal(body.status.state, 'running');
    assert.equal(body.status.transport, 'gemini');
    assert.equal(body.status.fileAccess.actual.accessMode, 'restricted');
    assert.equal(body.host.pid, child.pid);

    // Graceful shutdown cleans up host.json, host-token.txt, and exits process
    const stopRes = await fetch(`${baseUrl}/shutdown`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}` }
    });
    assert.equal(stopRes.status, 200);
    await waitForExit(child.pid, 15000);
    assert.equal(existsSync(hostFile), false);
    assert.equal(existsSync(tokenFile), false);
  } finally {
    try { process.kill(child.pid); } catch {}
    rmSync(runtime, { recursive: true, force: true });
  }
});

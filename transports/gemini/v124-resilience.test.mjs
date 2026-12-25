import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { EventEmitter } from 'node:events';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { createCloudflareNamedSupervisor, verifyCloudflaredBinary, verifyNamedPublic } from './cloudflare-named-agent.mjs';
import { createSecretStore } from './secret-store.mjs';
import { GeminiRunner } from './runner.mjs';

const issuer = 'https://resilience-test.example.com';

test('verifyNamedPublic runs all 3 probes concurrently and fails if any fails', async () => {
  const started = [];
  let active = 0;
  let maxActive = 0;
  const makeResponse = (status, headers = {}, body = {}) => ({
    status,
    headers: { get: k => headers[k.toLowerCase()] ?? headers[k] ?? null },
    json: async () => body
  });

  const okFetcher = async (url) => {
    started.push(url);
    active++;
    maxActive = Math.max(maxActive, active);
    await sleep(60);
    active--;
    if (url.endsWith('/.well-known/oauth-authorization-server')) {
      return makeResponse(200, { 'content-type': 'application/json' }, { issuer: issuer + '/' });
    }
    if (url.endsWith('/.well-known/oauth-protected-resource/mcp')) {
      return makeResponse(200, { 'content-type': 'application/json' }, {
        resource: issuer + '/mcp',
        authorization_servers: [issuer + '/']
      });
    }
    return makeResponse(401, { 'www-authenticate': 'Bearer realm="ldc"' }, {});
  };

  const t0 = performance.now();
  const ok = await verifyNamedPublic(issuer, { fetcher: okFetcher });
  const elapsed = performance.now() - t0;
  assert.equal(ok, true);
  assert.equal(started.length, 3);
  assert.ok(maxActive >= 2, `Expected concurrent probes, maxActive=${maxActive}`);
  assert.ok(elapsed < 170, `Expected concurrent completion <170ms, got ${elapsed}ms`);

  const failOneFetcher = async (url) => {
    if (url.endsWith('/mcp')) return makeResponse(500, {}, {});
    return okFetcher(url);
  };
  assert.equal(await verifyNamedPublic(issuer, { fetcher: failOneFetcher }), false);
});

test('verifyCloudflaredBinary rejects hash mismatch', () => {
  const dir = mkdtempSync(join(tmpdir(), 'ldc-cf-hash-'));
  try {
    const fakeBin = join(dir, 'cloudflared.exe');
    writeFileSync(fakeBin, 'not-real-cloudflared');
    assert.throws(() => verifyCloudflaredBinary(fakeBin), /CLOUDFLARED_BINARY_HASH_MISMATCH/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('createCloudflareNamedSupervisor asyncPublicProbe returns connecting then ready', async () => {
  const root = mkdtempSync(join(tmpdir(), 'ldc-named-async-'));
  try {
    const runDir = join(root, 'inst', 'tunnel');
    let resolveProbe;
    const probeGate = new Promise(r => { resolveProbe = r; });
    const events = [];
    const fakeChild = Object.assign(new EventEmitter(), {
      pid: 999991,
      exitCode: null,
      signalCode: null,
      stdout: null,
      stderr: null,
      kill() { this.exitCode = 0; this.emit('exit', 0); }
    });
    const sup = createCloudflareNamedSupervisor({
      issuer,
      port: 18770,
      binary: 'unused',
      runDir,
      token: 'A'.repeat(48),
      spawnAgent: () => fakeChild,
      verify: async () => { await probeGate; return true; },
      onEvent: e => events.push(e.event),
      asyncPublicProbe: true
    });
    const initial = await sup.start();
    assert.equal(initial.state, 'connecting');
    assert.equal(initial.verified, false);
    assert.ok(!events.includes('tunnel-public-verified'));

    resolveProbe();
    await sleep(30);
    const after = sup.status();
    assert.equal(after.state, 'ready');
    assert.equal(after.verified, true);
    assert.ok(after.lastVerifiedUtc);
    assert.ok(after.lastProbeUtc);
    assert.equal(after.lastFailureUtc, null);
    assert.ok(events.includes('tunnel-public-verified'));
    await sup.stop();
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('probe failure updates lastProbeUtc and lastFailureUtc without changing lastVerifiedUtc', async () => {
  const root = mkdtempSync(join(tmpdir(), 'ldc-named-probe-ts-'));
  try {
    const runDir = join(root, 'inst', 'tunnel');
    let shouldPass = true;
    const fakeChild = Object.assign(new EventEmitter(), {
      pid: 999993,
      exitCode: null,
      signalCode: null,
      stdout: null,
      stderr: null,
      kill() { this.exitCode = 0; this.emit('exit', 0); }
    });
    const sup = createCloudflareNamedSupervisor({
      issuer,
      port: 18770,
      binary: 'unused',
      runDir,
      token: 'C'.repeat(48),
      spawnAgent: () => fakeChild,
      verify: async () => shouldPass,
      asyncPublicProbe: false
    });
    const okState = await sup.start();
    assert.equal(okState.verified, true);
    const verifiedTs = okState.lastVerifiedUtc;
    assert.ok(verifiedTs);

    shouldPass = false;
    await sleep(15);
    const rechecked = await sup.recheck();
    assert.equal(rechecked, false);
    const failState = sup.status();
    assert.equal(failState.verified, false);
    assert.equal(failState.lastVerifiedUtc, verifiedTs);
    assert.ok(failState.lastFailureUtc);
    assert.ok(failState.lastProbeUtc >= failState.lastFailureUtc);
    await sup.stop();
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('stopping during asyncPublicProbe does not transition to ready', async () => {
  const root = mkdtempSync(join(tmpdir(), 'ldc-named-stop-probe-'));
  try {
    const runDir = join(root, 'inst', 'tunnel');
    let resolveProbe;
    const probeGate = new Promise(r => { resolveProbe = r; });
    const fakeChild = Object.assign(new EventEmitter(), {
      pid: 999994,
      exitCode: null,
      signalCode: null,
      stdout: null,
      stderr: null,
      kill() { this.exitCode = 0; this.emit('exit', 0); }
    });
    const sup = createCloudflareNamedSupervisor({
      issuer,
      port: 18770,
      binary: 'unused',
      runDir,
      token: 'D'.repeat(48),
      spawnAgent: () => fakeChild,
      verify: async () => { await probeGate; return true; },
      asyncPublicProbe: true
    });
    await sup.start();
    await sup.stop();
    resolveProbe();
    await sleep(30);
    const after = sup.status();
    assert.equal(after.state, 'stopped');
    assert.equal(after.verified, false);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('named owner lock recovers from all-zero corruption and rejects non-zero garbage', async () => {
  const root = mkdtempSync(join(tmpdir(), 'ldc-named-zero-'));
  try {
    const runDir = join(root, 'inst', 'tunnel');
    const ownersDir = join(root, '.named-owners');
    mkdirSync(runDir, { recursive: true });
    mkdirSync(ownersDir, { recursive: true });
    const ownerFile = join(ownersDir, createHash('sha256').update(issuer).digest('hex') + '.json');
    const privateOwnerFile = join(runDir, 'cloudflare-named-owner.json');
    const tokenFile = join(runDir, 'cloudflare-named-token.tmp');
    writeFileSync(ownerFile, Buffer.alloc(64, 0));
    writeFileSync(privateOwnerFile, Buffer.alloc(32, 0));
    writeFileSync(tokenFile, Buffer.alloc(16, 0));

    const events = [];
    const fakeChild = Object.assign(new EventEmitter(), {
      pid: 999992,
      exitCode: null,
      signalCode: null,
      stdout: null,
      stderr: null,
      kill() { this.exitCode = 0; this.emit('exit', 0); }
    });
    const sup = createCloudflareNamedSupervisor({
      issuer,
      port: 18770,
      binary: 'unused',
      runDir,
      token: 'B'.repeat(48),
      spawnAgent: () => fakeChild,
      verify: async () => true,
      onEvent: e => events.push(e.event),
      asyncPublicProbe: false
    });
    const started = await sup.start();
    assert.equal(started.state, 'ready');
    assert.ok(events.includes('recovered-corrupt-lock'));
    await sup.stop();

    // Non-zero garbage must STILL throw NAMED_OWNER_UNREADABLE
    writeFileSync(ownerFile, '{corrupt-not-json');
    await assert.rejects(() => sup.start(), /NAMED_OWNER_UNREADABLE/);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('GeminiRunner recovers from all-zero owner.lock and rejects non-zero garbage', () => {
  const runtime = mkdtempSync(join(tmpdir(), 'ldc-runner-zero-'));
  try {
    const events = [];
    const runner = new GeminiRunner(runtime, { id: 'zero-test', onEvent: e => events.push(e.event) });
    writeFileSync(runner.lockFile, Buffer.alloc(48, 0));
    runner.acquireOwner();
    assert.equal(runner.recoveredFromInterrupted, true);
    assert.ok(events.includes('recovered-corrupt-lock'));
    assert.ok(existsSync(runner.lockFile));
    const parsed = JSON.parse(readFileSync(runner.lockFile, 'utf8'));
    assert.equal(parsed.pid, process.pid);
    runner.releaseOwner();

    writeFileSync(runner.lockFile, '{corrupt-json');
    assert.throws(() => runner.acquireOwner(), /INSTANCE_LOCK_UNREADABLE/);
  } finally {
    rmSync(runtime, { recursive: true, force: true });
  }
});

test('GeminiRunner refuses all-zero owner.lock recovery when live Host uses split --runtime and --instance args', async () => {
  const runtime = mkdtempSync(join(tmpdir(), 'ldc-runner-split-'));
  let holder = null;
  try {
    const id = 'split-host-test';
    const runner = new GeminiRunner(runtime, { id });
    const dummyScript = join(runtime, 'dummy-host.mjs');
    writeFileSync(dummyScript, 'setTimeout(()=>{}, 15000);');
    // Spawn a real dummy node.exe with split --runtime and --instance arguments (like LDC-Gemini/Claude.ps1).
    holder = spawn(process.execPath, [dummyScript, '--runtime', runner.runtime, '--instance', id], {
      windowsHide: true,
      stdio: 'ignore'
    });
    await sleep(400);
    writeFileSync(runner.lockFile, Buffer.alloc(48, 0));
    assert.throws(() => runner.tryRecoverCorruptLock(true), /INSTANCE_BUSY/);
    assert.ok(existsSync(runner.lockFile));
  } finally {
    if (holder && holder.exitCode === null) {
      try { holder.kill(); } catch {}
      await sleep(150);
    }
    rmSync(runtime, { recursive: true, force: true });
  }
});

test('secret-store reports OAUTH_STATE_CORRUPTED for all-zero oauth-state.dpapi', () => {
  const inst = mkdtempSync(join(tmpdir(), 'ldc-dpapi-zero-'));
  try {
    const store = createSecretStore(inst, 'oauth-state.dpapi');
    writeFileSync(store.file, Buffer.alloc(128, 0));
    assert.throws(() => store.read(), /OAUTH_STATE_CORRUPTED/);

    const tunnelStore = createSecretStore(inst, 'tunnel-cloudflare-named.dpapi');
    writeFileSync(tunnelStore.file, Buffer.alloc(64, 0));
    assert.throws(() => tunnelStore.read(), /DPAPI_UNPROTECT_FAILED/);
  } finally {
    rmSync(inst, { recursive: true, force: true });
  }
});

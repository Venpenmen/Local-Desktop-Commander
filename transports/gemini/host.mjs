import { randomBytes, timingSafeEqual } from 'node:crypto';
import http from 'node:http';
import { createServer } from 'node:http';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, unlinkSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { GeminiRunner } from './runner.mjs';
import { writeAtomicJson } from './config.mjs';

function parseArgs(argv) {
  const opts = { runtime: null, instance: 'gemini-hosted', instanceKey: null, oauth: false, tunnel: false, profile: 'gemini', cloudflaredBinary: null };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--runtime' && argv[i + 1]) { opts.runtime = resolve(argv[++i]); }
    else if (a === '--instance' && argv[i + 1]) { opts.instance = argv[++i]; }
    else if (a === '--instance-key' && argv[i + 1]) { opts.instanceKey = argv[++i]; }
    else if (a === '--profile' && argv[i + 1]) { opts.profile = argv[++i]; }
    else if (a === '--cloudflared' && argv[i + 1]) { opts.cloudflaredBinary = resolve(argv[++i]); }
    else if (a === '--proxy-port') {
      const port = argv[++i];
      if (!/^[1-9][0-9]{0,4}$/.test(port) || Number(port) > 65535) throw Error('INVALID_ARGUMENT');
      opts.proxy = 'http://127.0.0.1:' + port;
    }
    else if (a === '--oauth') { opts.oauth = true; }
    else if (a === '--tunnel') { opts.tunnel = true; }
  }
  if (!opts.runtime) throw Error('RUNTIME_REQUIRED');
  if (opts.tunnel) opts.oauth = true;
  return opts;
}

function restrictFileAcl(file) {
  if (process.platform !== 'win32') return { hardened: true };
  try {
    const icacls = join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'icacls.exe');
    const user = process.env.USERDOMAIN
      ? `${process.env.USERDOMAIN}\\${process.env.USERNAME}`
      : process.env.USERNAME;
    if (!user) return { hardened: false, code: 'USER_UNKNOWN' };
    execFileSync(icacls, [file, '/inheritance:r', '/grant:r', `${user}:(M)`, 'SYSTEM:(F)'], {
      windowsHide: true, stdio: 'ignore', timeout: 8000
    });
    return { hardened: true };
  } catch (error) {
    const rawCode = typeof error?.code === 'string' ? error.code.toUpperCase() : '';
    const code = /^[A-Z0-9_]{1,32}$/.test(rawCode) ? rawCode : 'ICACLS_FAILED';
    try { process.stderr.write(`ACL_WARNING: ${code}\n`); } catch {}
    return { hardened: false, code };
  }
}

function readJsonBody(req, limit = 65536) {
  return new Promise((resolveBody, rejectBody) => {
    let size = 0;
    const chunks = [];
    req.on('data', chunk => {
      size += chunk.length;
      if (size > limit) {
        req.destroy();
        rejectBody(Error('BODY_TOO_LARGE'));
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      if (chunks.length === 0) return resolveBody({});
      try { resolveBody(JSON.parse(Buffer.concat(chunks).toString('utf8'))); }
      catch { rejectBody(Error('INVALID_JSON')); }
    });
    req.on('error', rejectBody);
  });
}

function tokenMatches(expected, header) {
  if (typeof header !== 'string' || !header.startsWith('Bearer ')) return false;
  const provided = Buffer.from(header.slice(7), 'utf8');
  const actual = Buffer.from(expected, 'utf8');
  if (provided.length !== actual.length) return false;
  return timingSafeEqual(provided, actual);
}

function sendJson(res, statusCode, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Content-Length': Buffer.byteLength(body)
  });
  res.end(body);
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  // Process-local agents only. Do not export proxy settings to tools or tunnel children.
  if (opts.proxy) {
    if (typeof http.setGlobalProxyFromEnv !== 'function') {
      process.stderr.write('GEMINI_PROXY_UNSUPPORTED\n');
      process.exit(1);
    }
    http.setGlobalProxyFromEnv({
      HTTP_PROXY: opts.proxy, HTTPS_PROXY: opts.proxy,
      NO_PROXY: 'localhost,127.0.0.1,::1,[::1]'
    });
  }
  const runner = new GeminiRunner(opts.runtime, {
    id: opts.instance,
    instanceKey: opts.instanceKey,
    clientProfile: opts.profile,
    ...(opts.cloudflaredBinary ? { cloudflaredBinary: opts.cloudflaredBinary } : {}),
    onEvent: () => {}
  });
  const hostFile = join(runner.instance, 'host.json');
  const tokenFile = join(runner.instance, 'host-token.txt');
  const controlToken = randomBytes(32).toString('hex');
  const startedUtc = new Date().toISOString();

  let server = null;
  let shuttingDown = false;
  let shutdownStarted = false;
  let controlBusy = false;
  let activeControl = null;
  let aclHardened = true;

  const cleanupFiles = () => {
    for (const file of [hostFile, tokenFile]) {
      try { if (existsSync(file)) unlinkSync(file); } catch {}
    }
  };

  const shutdown = async (exitCode = 0) => {
    if (shutdownStarted) return;
    shutdownStarted = true;
    shuttingDown = true;
    const serverClosed = server ? new Promise(r => server.close(r)) : Promise.resolve();
    if (activeControl) {
      let drainTimer = null;
      const drained = await Promise.race([
        activeControl.then(() => true, () => true),
        new Promise(r => { drainTimer = setTimeout(() => r(false), 15000); })
      ]);
      if (drainTimer) clearTimeout(drainTimer);
      if (!drained) {
        try { process.stderr.write('SHUTDOWN_DRAIN_TIMEOUT\n'); } catch {}
      }
    }
    try {
      if (server) {
        server.closeAllConnections?.();
        await serverClosed;
      }
    } catch {}
    try { await runner.stop(); } catch {}
    cleanupFiles();
    process.exit(exitCode);
  };

  process.on('SIGINT', () => { void shutdown(0); });
  process.on('SIGTERM', () => { void shutdown(0); });
  process.on('uncaughtException', error => {
    try { process.stderr.write(`UNCAUGHT_EXCEPTION: ${String(error?.message ?? error)}\n`); } catch {}
    void shutdown(1);
  });
  process.on('unhandledRejection', reason => {
    try { process.stderr.write(`UNHANDLED_REJECTION: ${String(reason?.message ?? reason)}\n`); } catch {}
    void shutdown(1);
  });

  try {
    await runner.start({ oauth: opts.oauth, tunnel: opts.tunnel });

    server = createServer(async (req, res) => {
      if (req.headers.origin) return sendJson(res, 403, { ok: false, error: 'ORIGIN_FORBIDDEN' });
      if (!tokenMatches(controlToken, req.headers.authorization)) {
        return sendJson(res, 401, { ok: false, error: 'UNAUTHORIZED' });
      }
      if (shuttingDown) {
        return sendJson(res, 409, { ok: false, error: 'HOST_STOPPING' });
      }
      const url = new URL(req.url ?? '/', 'http://127.0.0.1');
      if (req.method === 'GET' && url.pathname === '/status') {
        return sendJson(res, 200, {
          ok: true,
          status: runner.status,
          host: {
            pid: process.pid,
            startedUtc,
            proxy: opts.proxy ?? null,
            oauth: opts.oauth,
            tunnel: opts.tunnel,
            aclHardened
          }
        });
      }
      if (controlBusy) {
        return sendJson(res, 409, { ok: false, error: 'BUSY' });
      }
      if (req.method === 'POST' && url.pathname === '/shutdown') {
        shuttingDown = true;
        sendJson(res, 200, { ok: true, stopping: true });
        setImmediate(() => { void shutdown(0); });
        return;
      }
      controlBusy = true;
      const controlTask = (async () => {
        try {
          if (req.method === 'POST' && url.pathname === '/tunnel/check') {
            if (!runner.tunnel) return sendJson(res, 409, { ok: false, error: 'TUNNEL_NOT_RUNNING' });
            const verified = await runner.tunnel.recheck();
            return sendJson(res, 200, { ok: true, result: { verified, ...runner.tunnel.status() } });
          }
          if (req.method === 'POST' && url.pathname === '/oauth/register') {
            if (runner.status.connection.mode !== 'oauth') {
              return sendJson(res, 409, { ok: false, error: 'OAUTH_GATEWAY_NOT_RUNNING' });
            }
            const body = await readJsonBody(req);
            const registered = runner.gateway.registerManual(body.callbackUrl);
            return sendJson(res, 200, { ok: true, result: { clientConfigured: true, updated: registered.updated } });
          }
          if (req.method === 'POST' && url.pathname === '/oauth/arm') {
            if (runner.status.connection.mode !== 'oauth') {
              return sendJson(res, 409, { ok: false, error: 'OAUTH_GATEWAY_NOT_RUNNING' });
            }
            const body = await readJsonBody(req);
            return sendJson(res, 200, { ok: true, result: runner.gateway.armApproval({ allowDynamicClient: body?.allowDynamicClient === true }) });
          }
          if (req.method === 'POST' && url.pathname === '/oauth/revoke') {
            if (runner.status.connection.mode !== 'oauth') {
              return sendJson(res, 409, { ok: false, error: 'OAUTH_GATEWAY_NOT_RUNNING' });
            }
            return sendJson(res, 200, { ok: true, result: runner.gateway.revokeAll() });
          }
          return sendJson(res, 404, { ok: false, error: 'UNKNOWN_ROUTE' });
        } catch (error) {
          return sendJson(res, 400, { ok: false, error: String(error?.message ?? 'OPERATION_FAILED') });
        } finally {
          controlBusy = false;
        }
      })();
      activeControl = controlTask;
      try { await controlTask; } finally {
        if (activeControl === controlTask) activeControl = null;
      }
    });

    await new Promise((resolveListen, rejectListen) => {
      server.once('error', rejectListen);
      server.listen(0, '127.0.0.1', resolveListen);
    });

    const controlPort = server.address().port;
    mkdirSync(runner.instance, { recursive: true });
    writeFileSync(tokenFile, controlToken, { encoding: 'utf8', mode: 0o600 });
    const aclResult = restrictFileAcl(tokenFile);
    aclHardened = aclResult.hardened;
    writeAtomicJson(hostFile, {
      schema: 1,
      runtime: opts.runtime,
      instanceId: opts.instance,
      pid: process.pid,
      controlPort,
      startedUtc,
      oauth: opts.oauth,
      tunnel: opts.tunnel,
      aclHardened
    });
  } catch (error) {
    cleanupFiles();
    try { await runner.stop(); } catch {}
    process.stderr.write(String(error?.message ?? error) + '\n');
    process.exit(1);
  }
}

void main();

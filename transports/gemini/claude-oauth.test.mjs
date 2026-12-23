import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { createGeminiOAuth } from './oauth.mjs';

const revision = 'a'.repeat(64);
const issuer = new URL('https://ldc-claude-test.example.org');
const pkce = verifier => createHash('sha256').update(verifier).digest('base64url');

function createHarness() {
  const dir = mkdtempSync(join(tmpdir(), 'ldc-claude-oauth-'));
  const events = [];
  const oauth = createGeminiOAuth({
    issuer,
    instance: dir,
    configRevision: revision,
    clientProfile: 'claude',
    log: event => events.push(event),
    serveMcp: (_req, res) => res.json({ ok: true, mcp: true })
  });
  return { dir, events, oauth, cleanup: () => rmSync(dir, { recursive: true, force: true }) };
}

async function withServer(app, fn) {
  const server = createServer(app);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  try {
    return await fn(base);
  } finally {
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
  }
}

test('claude profile allows claude.ai and claude.com callbacks and rejects others', () => {
  const h = createHarness();
  try {
    const first = h.oauth.registerManual('https://claude.ai/api/mcp/auth_callback');
    assert.equal(first.updated, true);
    assert.equal(first.client.client_name, 'Local DC Claude');

    const second = h.oauth.registerManual('https://claude.com/api/mcp/auth_callback');
    assert.equal(second.updated, true);

    assert.throws(
      () => h.oauth.registerManual('https://oauth-redirect.googleusercontent.com/r/abc'),
      /INVALID_CLAUDE_CALLBACK/
    );
    assert.throws(
      () => h.oauth.registerManual('https://evil.example.org/api/mcp/auth_callback'),
      /INVALID_CLAUDE_CALLBACK/
    );
  } finally {
    h.cleanup();
  }
});

test('claude manual client flow enforces preapproval and exchanges PKCE code for bearer token', async () => {
  const h = createHarness();
  try {
    const { client } = h.oauth.registerManual('https://claude.ai/api/mcp/auth_callback');
    const verifier = 'v'.repeat(48);
    const challenge = pkce(verifier);
    await withServer(h.oauth.app, async base => {
      const meta = await fetch(`${base}/.well-known/oauth-protected-resource`).then(r => r.json());
      assert.equal(meta.resource_name, 'Local DC Claude');

      const authParams = new URLSearchParams({
        response_type: 'code',
        client_id: client.client_id,
        redirect_uri: client.redirect_uris[0],
        scope: 'ldc:invoke',
        resource: `${issuer.origin}/`,
        code_challenge: challenge,
        code_challenge_method: 'S256',
        state: 'state-1'
      });

      const denied = await fetch(`${base}/authorize?${authParams}`, { redirect: 'manual' });
      assert.equal(denied.status, 403);

      h.oauth.armApproval();
      const allowed = await fetch(`${base}/authorize?${authParams}`, { redirect: 'manual' });
      assert.equal(allowed.status, 303);
      const code = new URL(allowed.headers.get('location')).searchParams.get('code');
      assert.ok(code);

      const basic = Buffer.from(`${client.client_id}:${client.client_secret}`).toString('base64');
      const tokenRes = await fetch(`${base}/token`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          Authorization: `Basic ${basic}`
        },
        body: new URLSearchParams({
          grant_type: 'authorization_code',
          code,
          code_verifier: verifier,
          redirect_uri: client.redirect_uris[0],
          resource: `${issuer.origin}/mcp`
        })
      });
      assert.equal(tokenRes.status, 200);
      const tokens = await tokenRes.json();
      assert.ok(tokens.access_token);

      const mcpRes = await fetch(`${base}/mcp`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${tokens.access_token}` }
      });
      assert.equal(mcpRes.status, 200);
      assert.deepEqual(await mcpRes.json(), { ok: true, mcp: true });
    });
  } finally {
    h.cleanup();
  }
});

test('claude DCR client flow works only when dynamic preapproval is armed', async () => {
  const h = createHarness();
  try {
    const verifier = 'd'.repeat(48);
    const challenge = pkce(verifier);
    await withServer(h.oauth.app, async base => {
      const regRes = await fetch(`${base}/register`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          redirect_uris: ['https://claude.ai/api/mcp/auth_callback'],
          token_endpoint_auth_method: 'none',
          grant_types: ['authorization_code', 'refresh_token'],
          response_types: ['code'],
          client_name: 'Claude Desktop DCR'
        })
      });
      assert.equal(regRes.status, 201);
      const client = await regRes.json();

      const authParams = new URLSearchParams({
        response_type: 'code',
        client_id: client.client_id,
        redirect_uri: 'https://claude.ai/api/mcp/auth_callback',
        scope: 'ldc:invoke',
        resource: `${issuer.origin}/mcp`,
        code_challenge: challenge,
        code_challenge_method: 'S256'
      });

      const denied = await fetch(`${base}/authorize?${authParams}`, { redirect: 'manual' });
      assert.equal(denied.status, 403);

      h.oauth.armApproval({ allowDynamicClient: true });
      const allowed = await fetch(`${base}/authorize?${authParams}`, { redirect: 'manual' });
      assert.equal(allowed.status, 303);
      const code = new URL(allowed.headers.get('location')).searchParams.get('code');
      assert.ok(code);

      const tokenRes = await fetch(`${base}/token`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({
          grant_type: 'authorization_code',
          client_id: client.client_id,
          code,
          code_verifier: verifier,
          redirect_uri: 'https://claude.ai/api/mcp/auth_callback',
          resource: `${issuer.origin}/mcp`
        })
      });
      assert.equal(tokenRes.status, 200);
      const tokens = await tokenRes.json();
      assert.ok(tokens.access_token);

      const mcpRes = await fetch(`${base}/mcp`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${tokens.access_token}` }
      });
      assert.equal(mcpRes.status, 200);

      assert.ok(h.events.some(e => e.event === 'oauth-authorize-request' && e.clientMode === 'dcr'));
      assert.ok(h.events.every(e => !JSON.stringify(e).includes(tokens.access_token)));
    });
  } finally {
    h.cleanup();
  }
});

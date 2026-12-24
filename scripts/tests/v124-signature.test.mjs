import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const helper = path.resolve(__dirname, '../../management/release-signature.mjs');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'ldc-sig-test-'));

try {
  const priv = path.join(tmp, 'priv.pem');
  const pub = path.join(tmp, 'pub.pem');
  const pubWrong = path.join(tmp, 'pub-wrong.pem');
  const privWrong = path.join(tmp, 'priv-wrong.pem');
  const manifest = path.join(tmp, 'LDC-RELEASE-MANIFEST.json');
  const sig = path.join(tmp, 'LDC-RELEASE-MANIFEST.sig.json');

  fs.writeFileSync(manifest, JSON.stringify({ schema: 1, version: '1.2.4', files: { 'a.txt': 'abc' } }), 'utf8');

  // 1. Keygen
  execFileSync(process.execPath, [helper, '--keygen', '--priv', priv, '--pub', pub], { stdio: 'pipe' });
  execFileSync(process.execPath, [helper, '--keygen', '--priv', privWrong, '--pub', pubWrong], { stdio: 'pipe' });

  // 2. Sign
  execFileSync(process.execPath, [helper, '--sign', manifest, '--key', priv, '--out', sig], { stdio: 'pipe' });

  // 3. Verify valid
  const out = execFileSync(process.execPath, [helper, '--verify', manifest, '--sig', sig, '--pub', pub], { encoding: 'utf8' });
  assert.match(out, /SIGNATURE_VALID/);

  // 4. Reject wrong public key
  assert.throws(() => {
    execFileSync(process.execPath, [helper, '--verify', manifest, '--sig', sig, '--pub', pubWrong], { stdio: 'pipe' });
  });

  // 5. Reject tampered manifest
  fs.writeFileSync(manifest, JSON.stringify({ schema: 1, version: '1.2.4', files: { 'a.txt': 'TAMPERED' } }), 'utf8');
  assert.throws(() => {
    execFileSync(process.execPath, [helper, '--verify', manifest, '--sig', sig, '--pub', pub], { stdio: 'pipe' });
  });

  console.log('V124_SIGNATURE_TEST_PASS 3/3');
} finally {
  fs.rmSync(tmp, { recursive: true, force: true });
}

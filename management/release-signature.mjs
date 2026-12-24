#!/usr/bin/env node
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

function parseArgs(argv) {
  const args = {};
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    if (token.startsWith('--')) {
      const key = token.slice(2);
      const next = argv[i + 1];
      if (next !== undefined && !next.startsWith('--')) {
        args[key] = next;
        i += 1;
      } else {
        args[key] = true;
      }
    }
  }
  return args;
}

function sha256Hex(buffer) {
  return crypto.createHash('sha256').update(buffer).digest('hex');
}

function main() {
  const args = parseArgs(process.argv.slice(2));

  if (args.keygen) {
    const privPath = typeof args.priv === 'string' ? args.priv : '';
    const pubPath = typeof args.pub === 'string' ? args.pub : '';
    if (!privPath || !pubPath) {
      console.error('USAGE: --keygen --priv <privatePem> --pub <publicPem>');
      process.exit(2);
    }
    const { privateKey, publicKey } = crypto.generateKeyPairSync('ed25519');
    fs.mkdirSync(path.dirname(path.resolve(privPath)), { recursive: true });
    fs.mkdirSync(path.dirname(path.resolve(pubPath)), { recursive: true });
    fs.writeFileSync(privPath, privateKey.export({ type: 'pkcs8', format: 'pem' }), { encoding: 'utf8', mode: 0o600 });
    fs.writeFileSync(pubPath, publicKey.export({ type: 'spki', format: 'pem' }), { encoding: 'utf8' });
    console.log('KEYGEN_OK');
    return;
  }

  if (typeof args.sign === 'string') {
    const manifestPath = args.sign;
    const keyPath = typeof args.key === 'string' ? args.key : '';
    const outPath = typeof args.out === 'string' ? args.out : '';
    if (!keyPath || !outPath) {
      console.error('USAGE: --sign <manifestPath> --key <privatePem> --out <sigJsonPath>');
      process.exit(2);
    }
    const payload = fs.readFileSync(manifestPath);
    const privateKeyPem = fs.readFileSync(keyPath, 'utf8');
    const signature = crypto.sign(null, payload, privateKeyPem);
    const record = {
      schema: 1,
      algorithm: 'Ed25519',
      manifestSha256: sha256Hex(payload),
      signature: signature.toString('base64')
    };
    fs.mkdirSync(path.dirname(path.resolve(outPath)), { recursive: true });
    fs.writeFileSync(outPath, JSON.stringify(record, null, 2) + '\n', 'utf8');
    console.log('SIGNATURE_WRITTEN');
    return;
  }

  if (typeof args.verify === 'string') {
    const manifestPath = args.verify;
    const sigPath = typeof args.sig === 'string' ? args.sig : '';
    const pubPath = typeof args.pub === 'string' ? args.pub : '';
    if (!sigPath || !pubPath) {
      console.error('USAGE: --verify <manifestPath> --sig <sigJsonPath> --pub <publicPem>');
      process.exit(2);
    }
    const payload = fs.readFileSync(manifestPath);
    const sigRecord = JSON.parse(fs.readFileSync(sigPath, 'utf8'));
    if (sigRecord.schema !== 1 || sigRecord.algorithm !== 'Ed25519' || typeof sigRecord.signature !== 'string' || typeof sigRecord.manifestSha256 !== 'string') {
      console.error('SIGNATURE_INVALID');
      process.exit(1);
    }
    const actualSha = sha256Hex(payload);
    if (actualSha.toLowerCase() !== sigRecord.manifestSha256.toLowerCase()) {
      console.error('SIGNATURE_INVALID');
      process.exit(1);
    }
    const publicKeyPem = fs.readFileSync(pubPath, 'utf8');
    const ok = crypto.verify(null, payload, publicKeyPem, Buffer.from(sigRecord.signature, 'base64'));
    if (!ok) {
      console.error('SIGNATURE_INVALID');
      process.exit(1);
    }
    console.log('SIGNATURE_VALID');
    return;
  }

  console.error('USAGE: release-signature.mjs (--keygen | --sign | --verify) ...');
  process.exit(2);
}

try {
  main();
} catch (err) {
  console.error('SIGNATURE_ERROR:', err && err.message ? err.message : String(err));
  process.exit(1);
}

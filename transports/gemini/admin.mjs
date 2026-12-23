import { existsSync, readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { GeminiRunner } from './runner.mjs';
import { capabilities, providerIds } from './tunnel-contract.mjs';
import { modes, toolSets } from './config.mjs';

function readStdin() {
  return new Promise((resolveIn, rejectIn) => {
    const chunks = [];
    process.stdin.on('data', c => chunks.push(c));
    process.stdin.on('end', () => resolveIn(Buffer.concat(chunks).toString('utf8')));
    process.stdin.on('error', rejectIn);
  });
}

function readRedactedAudit(instanceDir, tail = 40) {
  const path = join(instanceDir, 'logs', 'events.ndjson');
  if (!existsSync(path)) return { auditPath: path, events: [] };
  const lines = readFileSync(path, 'utf8').split(/\r?\n/).filter(Boolean).slice(-tail);
  const events = [];
  for (const line of lines) {
    try {
      const parsed = JSON.parse(line);
      events.push(parsed);
    } catch {
      events.push({ raw: line.replace(/[\x00-\x1f\x7f]/g, ' ') });
    }
  }
  return { auditPath: path, events };
}

async function main() {
  const raw = (await readStdin()).trim();
  let req;
  try { req = JSON.parse(raw); }
  catch {
    process.stdout.write(JSON.stringify({ ok: false, error: 'INVALID_REQUEST' }) + '\n');
    process.exit(1);
  }
  try {
    const runtime = resolve(req.runtime);
    const instance = req.instance ?? 'gemini-hosted';
    const clientProfile = req.clientProfile ?? 'gemini';
    const op = req.operation;
    const args = req.arguments ?? {};
    const runner = new GeminiRunner(runtime, { id: instance, clientProfile, onEvent: () => {} });

    let result;
    switch (op) {
      case 'offline.state':
        result = runner.status;
        break;
      case 'config.get':
        result = runner.status.fileAccess;
        break;
      case 'config.set': {
        if (typeof args.revision !== 'string' || !args.revision || args.revision !== runner.status.fileAccess.revision) {
          throw Error('REVISION_CONFLICT');
        }
        const { revision, confirmed, riskAcknowledged, ...target } = args;
        const elevated = target.accessMode === 'full' || target.toolMode === 'terminal';
        if (elevated && riskAcknowledged !== true) throw Error('ELEVATED_CONFIRMATION_REQUIRED');
        target.elevatedAcknowledged = elevated;
        result = runner.setTarget(target).fileAccess;
        break;
      }
      case 'tunnel.capabilities':
        result = { schema: 1, providers: capabilities, providerIds, accessModes: modes, toolModes: toolSets };
        break;
      case 'tunnel.provider.get':
        result = { ...runner.tunnelConfig, revision: runner.status.connection.tunnelConfigRevision };
        break;
      case 'tunnel.provider.set': {
        if (typeof args.revision !== 'string' || !args.revision || args.revision !== runner.status.connection.tunnelConfigRevision) {
          throw Error('REVISION_CONFLICT');
        }
        if (args.resetAuth === true && args.riskAcknowledged !== true) {
          throw Error('ELEVATED_CONFIRMATION_REQUIRED');
        }
        result = runner.setTunnelProvider(args.config, {
          clearExistingAuthorization: args.resetAuth === true
        }).connection;
        break;
      }
      case 'tunnel.credential.set':
        result = runner.setTunnelCredential(args.provider, args.secret);
        break;
      case 'tunnel.credential.clear':
        result = runner.clearTunnelCredential(args.provider);
        break;
      case 'logs':
        result = readRedactedAudit(runner.instance, Number.isInteger(args.tail) ? args.tail : 40);
        break;
      default:
        throw Error('UNKNOWN_OPERATION');
    }
    process.stdout.write(JSON.stringify({ ok: true, result }) + '\n');
  } catch (error) {
    process.stdout.write(JSON.stringify({ ok: false, error: String(error?.message ?? 'OPERATION_FAILED') }) + '\n');
    process.exit(1);
  }
}

void main();

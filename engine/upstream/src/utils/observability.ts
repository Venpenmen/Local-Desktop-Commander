import { AsyncLocalStorage } from 'node:async_hooks';
import { randomBytes } from 'node:crypto';
import * as fs from 'node:fs';
import * as path from 'node:path';
import { CONFIG_DIR } from '../config.js';
import { isInsideUiOriginCall, sanitizeError } from './capture.js';

export type ObservabilityEventType =
  | 'engine.started'
  | 'engine.stopping'
  | 'request.received'
  | 'request.rejected'
  | 'request.completed'
  | 'request.failed'
  | 'request.cancelled'
  | 'request.aborted'
  | 'execution.started'
  | 'execution.waiting_input'
  | 'execution.completed'
  | 'execution.failed'
  | 'execution.terminated';

export type ObservabilityStatus =
  | 'running'
  | 'waiting_input'
  | 'completed'
  | 'failed'
  | 'cancelled'
  | 'aborted'
  | 'terminated'
  | 'rejected';

export type ExecutionKind = 'terminal' | 'search';

export interface ObservabilityEvent {
  schema: 1;
  event_id: string;
  seq: number;
  timestamp: string;
  instance_id: string;
  engine_key: string;
  engine_pid: number;
  engine_birth_utc: string;
  provider: string;
  access_mode: 'restricted' | 'full' | null;
  tool_mode: 'files' | 'terminal' | null;
  client_name: string | null;
  session_id: string | null;
  request_id: string | null;
  rpc_id: string | number | null;
  task_id: string | null;
  execution_id: string | null;
  execution_kind: ExecutionKind | null;
  tool_name: string | null;
  event_type: ObservabilityEventType;
  status: ObservabilityStatus;
  duration_ms: number | null;
  detached?: boolean;
  exit_code?: number | null;
  signal?: string | null;
  result_bytes?: number | null;
  result_lines?: number | null;
  arg_summary?: Record<string, unknown> | null;
  error_summary?: string | null;
}

export interface RequestTraceContext {
  requestId: string;
  rpcId: string | number | null;
  toolName: string;
  sessionId: string | null;
  taskId: string | null;
  clientName: string | null;
  startedAtMs: number;
  startedAtUtc: string;
  argSummary: Record<string, unknown> | null;
  executionIds: string[];
  detached: boolean;
  cancelled: boolean;
  finished: boolean;
}

interface ActiveExecutionRecord {
  executionId: string;
  kind: ExecutionKind;
  originRequestId: string | null;
  toolName: string;
  startedAtMs: number;
  startedAtUtc: string;
  status: 'running' | 'waiting_input';
  pid?: number;
  detail?: Record<string, unknown> | null;
}

const DEFAULT_MAX_EVENT_FILE_BYTES = 2 * 1024 * 1024; // 2 MiB per file, 1 rotated archive => <= 4 MiB total
function getMaxEventFileBytes(): number {
  const raw = process.env.LOCAL_DC_OBSERVABILITY_MAX_BYTES;
  if (!raw) return DEFAULT_MAX_EVENT_FILE_BYTES;
  const parsed = Number.parseInt(raw, 10);
  return Number.isFinite(parsed) && parsed >= 512 ? parsed : DEFAULT_MAX_EVENT_FILE_BYTES;
}
const FLUSH_DEBOUNCE_MS = 40;
const SNAPSHOT_DEBOUNCE_MS = 100;
const MAX_ERROR_SUMMARY_LEN = 256;

const SENSITIVE_PATTERN =
  /\bauthorization\s*[:=]\s*(?:bearer|basic|digest|token)\s+[^\s,;'"`]+|\b(?:bearer|basic)\s+[A-Za-z0-9._~+/=-]{8,}|\b(?:authorization|x-api-key|api[_ -]?key|credential|secret|password|passwd|pwd|access[_ -]?token|refresh[_ -]?token|id[_ -]?token|token)\b\s*(?::|=|\s)\s*(?:(?:bearer|basic)\s+)?[^\s,;'"`]+|\b(?:sk-[a-z0-9_-]{10,}|ghp_[a-z0-9]{20,}|github_pat_[a-z0-9_]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})\b/gi;
const URL_QUERY_PATTERN = /(https?:\/\/[^\s?]+)\?[^\s]+/gi;

const requestTraceStorage = new AsyncLocalStorage<RequestTraceContext>();

export function isObservabilityEnabled(): boolean {
  if (process.env.LOCAL_DC_OBSERVABILITY === '0') return false;
  return Boolean(process.env.LOCAL_DC_ROOT || process.env.LOCAL_DC_OBSERVABILITY === '1');
}

function resolveProvider(): string {
  const explicit = process.env.LOCAL_DC_PROVIDER?.trim();
  if (explicit) return explicit;
  if (process.env.LOCAL_DC_TRANSPORT === 'local-dev') return 'local-dev';
  if (process.env.LOCAL_DC_TRANSPORT === 'gemini-stdio') return 'gemini';
  if (process.env.LOCAL_DC_REMOTE === '1') return 'openai';
  return 'stdio';
}

function resolveInstanceId(): string {
  const key = process.env.LOCAL_DC_INSTANCE_KEY?.trim();
  return key || 'unknown';
}

function resolveAccessMode(): 'restricted' | 'full' | null {
  const mode = process.env.LOCAL_DC_FILE_ACCESS?.trim().toLowerCase();
  if (mode === 'full') return 'full';
  if (mode === 'restricted') return 'restricted';
  return null;
}

function resolveToolMode(): 'files' | 'terminal' | null {
  if (process.env.LOCAL_DC_TERMINAL === '1') return 'terminal';
  if (process.env.LOCAL_DC_TERMINAL === '0') return 'files';
  return null;
}

function resolveProcessBirthUtc(): string {
  const uptimeMs = Math.max(0, Math.floor(process.uptime() * 1000));
  return new Date(Date.now() - uptimeMs).toISOString();
}

function safeBasename(value: unknown): string | undefined {
  if (typeof value !== 'string' || !value.trim()) return undefined;
  const trimmed = value.trim();
  const base = path.basename(trimmed);
  return (base || trimmed).slice(0, 80);
}

export function sanitizeShellExecutableName(rawShell: unknown): string | null {
  if (typeof rawShell !== 'string') return null;
  const trimmed = rawShell.trim().replace(/^["']+|["']+$/g, '').trim();
  if (!trimmed) return null;
  const segments = trimmed.split(/[\\/]+/).filter(Boolean);
  const candidate = segments.length > 0 ? segments[segments.length - 1] : trimmed;
  if (!candidate || candidate === '.' || candidate === '..' || /[\x00-\x1f\x7f]/.test(candidate)) {
    return null;
  }
  return candidate.length > 64 ? candidate.slice(0, 64) : candidate;
}

function isRelativeInsideRoot(rel: string): boolean {
  if (rel === '') return true;
  if (rel === '..' || rel.startsWith('..' + path.sep) || rel.startsWith('../')) return false;
  if (path.isAbsolute(rel) || /^[A-Za-z]:/.test(rel)) return false;
  return true;
}

/**
 * Package B safe path summary:
 * - Restricted mode only: returns relative path inside LOCAL_DC_ROOT (using '/') after canonical realpath
 *   and reparse-point boundary checks (supporting non-existent write targets via nearest existing parent).
 * - Full mode, outside root, prefix-spoof sibling dirs, symlinks/junctions, or any error: falls back to basename.
 * - Never emits an absolute path.
 */
export function safePathSummary(value: unknown): string | undefined {
  const fallback = safeBasename(value);
  if (!fallback || typeof value !== 'string') return fallback;
  if (resolveAccessMode() !== 'restricted') return fallback;
  const allowedRoot = process.env.LOCAL_DC_ROOT?.trim();
  if (!allowedRoot) return fallback;

  try {
    const resolvedRoot = path.resolve(allowedRoot);
    const rootStat = fs.lstatSync(resolvedRoot);
    if (!rootStat.isDirectory() || rootStat.isSymbolicLink()) return fallback;
    const realRoot = fs.realpathSync.native(resolvedRoot);

    const trimmed = value.trim();
    const resolvedTarget = path.resolve(realRoot, trimmed);

    // Walk up to nearest existing ancestor to validate non-existent write targets safely
    let cursor = resolvedTarget;
    const remaining: string[] = [];
    while (!fs.existsSync(cursor)) {
      const parent = path.dirname(cursor);
      if (parent === cursor) return fallback;
      remaining.push(path.basename(cursor));
      cursor = parent;
    }

    const cursorStat = fs.lstatSync(cursor);
    if (cursorStat.isSymbolicLink()) return fallback;
    const realCursor = fs.realpathSync.native(cursor);
    // Reject any intermediate junction/reparse point that alters the canonical path
    if (realCursor.toLowerCase() !== cursor.toLowerCase()) return fallback;
    if (!isRelativeInsideRoot(path.relative(realRoot, realCursor))) return fallback;

    const finalTarget = remaining.length > 0
      ? path.resolve(realCursor, ...remaining.reverse())
      : realCursor;
    const rel = path.relative(realRoot, finalTarget);
    if (!isRelativeInsideRoot(rel)) return fallback;

    const normalized = rel === '' ? '.' : rel.split(path.sep).join('/');
    if (path.isAbsolute(normalized) || /^[A-Za-z]:/.test(normalized)) return fallback;
    return normalized.length <= 160 ? normalized : fallback;
  } catch {
    return fallback;
  }
}

/**
 * Package B numeric-only result size metrics:
 * Counts UTF-8 byte length and line count directly across text content blocks without serializing
 * the full result object or storing any raw content. Never throws.
 */
export function computeResultMetrics(result: unknown): { result_bytes: number; result_lines: number } | null {
  try {
    if (!result || typeof result !== 'object') return null;
    const content = (result as { content?: unknown }).content;
    if (!Array.isArray(content) || content.length === 0) return null;
    let bytes = 0;
    let lines = 0;
    let sawText = false;
    for (const item of content) {
      if (!item || typeof item !== 'object') continue;
      const entry = item as { type?: unknown; text?: unknown };
      if (entry.type !== 'text' || typeof entry.text !== 'string') continue;
      sawText = true;
      const text = entry.text;
      bytes += Buffer.byteLength(text, 'utf8');
      if (text.length > 0) {
        let nl = 0;
        for (let i = 0; i < text.length; i++) {
          if (text.charCodeAt(i) === 10) nl++;
        }
        lines += text.charCodeAt(text.length - 1) === 10 ? nl : nl + 1;
      }
    }
    return sawText ? { result_bytes: bytes, result_lines: lines } : null;
  } catch {
    return null;
  }
}

function safeExecutableName(command: unknown): string | undefined {
  if (typeof command !== 'string' || !command.trim()) return undefined;
  const trimmed = command.trim();
  const match = /^"([^"]+)"|^'([^']+)'|^(\S+)/.exec(trimmed);
  const token = match?.[1] || match?.[2] || match?.[3];
  if (!token) return undefined;
  return path.basename(token).slice(0, 64);
}

export function sanitizeErrorSummary(error: unknown): string {
  const sanitized = sanitizeError(error);
  const firstLine = (sanitized.message || 'Unknown error').split(/\r?\n/)[0] || 'Unknown error';
  const cleaned = firstLine
    .replace(/[\x00-\x1f\x7f]/g, ' ')
    .replace(SENSITIVE_PATTERN, '[REDACTED]')
    .replace(URL_QUERY_PATTERN, '$1?[REDACTED]')
    .trim();
  if (!cleaned) return 'Unknown error';
  return cleaned.length > MAX_ERROR_SUMMARY_LEN
    ? cleaned.slice(0, MAX_ERROR_SUMMARY_LEN - 1) + '…'
    : cleaned;
}

export function summarizeToolArgs(toolName: string, args: unknown): Record<string, unknown> | null {
  if (!args || typeof args !== 'object' || Array.isArray(args)) return null;
  const obj = args as Record<string, unknown>;
  const summary: Record<string, unknown> = {};

  switch (toolName) {
    case 'read_file':
    case 'write_file':
    case 'get_file_info':
    case 'list_directory':
    case 'create_directory':
    case 'write_pdf': {
      const target = safePathSummary(obj.path ?? obj.outputPath);
      if (target) summary.target = target;
      if (typeof obj.offset === 'number') summary.offset = obj.offset;
      if (typeof obj.length === 'number') summary.length = obj.length;
      if (typeof obj.depth === 'number') summary.depth = obj.depth;
      if (typeof obj.mode === 'string') summary.mode = obj.mode.slice(0, 24);
      if (typeof obj.isUrl === 'boolean') summary.is_url = obj.isUrl;
      break;
    }
    case 'edit_block': {
      const target = safePathSummary(obj.file_path);
      if (target) summary.target = target;
      if (typeof obj.expected_replacements === 'number') {
        summary.expected_replacements = obj.expected_replacements;
      }
      break;
    }
    case 'move_file': {
      const src = safePathSummary(obj.source);
      const dst = safePathSummary(obj.destination);
      if (src) summary.source = src;
      if (dst) summary.destination = dst;
      break;
    }
    case 'read_multiple_files': {
      if (Array.isArray(obj.paths)) summary.file_count = obj.paths.length;
      break;
    }
    case 'start_process': {
      const execName = safeExecutableName(obj.command);
      if (execName) summary.executable = execName;
      if (typeof obj.shell === 'string' && obj.shell.trim()) {
        summary.shell = path.basename(obj.shell.trim()).slice(0, 40);
      }
      if (typeof obj.timeout_ms === 'number') summary.timeout_ms = obj.timeout_ms;
      break;
    }
    case 'read_process_output':
    case 'interact_with_process':
    case 'force_terminate':
    case 'kill_process': {
      if (typeof obj.pid === 'number') summary.pid = obj.pid;
      if (typeof obj.timeout_ms === 'number') summary.timeout_ms = obj.timeout_ms;
      if (typeof obj.offset === 'number') summary.offset = obj.offset;
      if (typeof obj.length === 'number') summary.length = obj.length;
      break;
    }
    case 'start_search': {
      if (typeof obj.searchType === 'string') summary.search_type = obj.searchType.slice(0, 24);
      if (typeof obj.pattern === 'string') summary.pattern_len = obj.pattern.length;
      if (typeof obj.filePattern === 'string') summary.has_file_pattern = obj.filePattern.length > 0;
      if (typeof obj.timeout_ms === 'number') summary.timeout_ms = obj.timeout_ms;
      if (typeof obj.maxResults === 'number') summary.max_results = obj.maxResults;
      const rootName = safePathSummary(obj.path);
      if (rootName) summary.target = rootName;
      break;
    }
    case 'get_more_search_results':
    case 'stop_search': {
      if (typeof obj.sessionId === 'string') summary.search_id = obj.sessionId.slice(0, 64);
      if (typeof obj.offset === 'number') summary.offset = obj.offset;
      if (typeof obj.length === 'number') summary.length = obj.length;
      break;
    }
    default: {
      const keys = Object.keys(obj).slice(0, 12);
      if (keys.length > 0) summary.arg_keys = keys;
      break;
    }
  }

  return Object.keys(summary).length > 0 ? summary : null;
}

class ObservabilityRecorder {
  private readonly enginePid = process.pid;
  private readonly engineBootId = randomBytes(4).toString('hex');
  private readonly engineKey = `${process.pid}_${this.engineBootId}`;
  private readonly engineBirthUtc = resolveProcessBirthUtc();
  private seq = 0;
  private pendingLines: string[] = [];
  private flushTimer: NodeJS.Timeout | null = null;
  private snapshotTimer: NodeJS.Timeout | null = null;
  private dirReady = false;
  private activeRequests = new Map<string, RequestTraceContext>();
  private activeExecutions = new Map<string, ActiveExecutionRecord>();
  private terminalExecutionIds = new Map<number, string>();
  private searchExecutionIds = new Map<string, string>();
  private warnedError = false;

  private get obsDir(): string {
    return path.join(CONFIG_DIR, 'observability');
  }

  private get eventsPath(): string {
    return path.join(this.obsDir, `events.${this.engineKey}.jsonl`);
  }

  private get archiveEventsPath(): string {
    return path.join(this.obsDir, `events.${this.engineKey}.1.jsonl`);
  }

  private get activePath(): string {
    return path.join(this.obsDir, `active.${this.engineKey}.json`);
  }

  private ensureDir(): boolean {
    if (this.dirReady) return true;
    try {
      fs.mkdirSync(this.obsDir, { recursive: true });
      this.dirReady = true;
      return true;
    } catch {
      return false;
    }
  }

  private nextSeq(): number {
    return ++this.seq;
  }

  private emit(partial: Omit<ObservabilityEvent, 'schema' | 'event_id' | 'seq' | 'timestamp' | 'instance_id' | 'engine_key' | 'engine_pid' | 'engine_birth_utc' | 'provider' | 'access_mode' | 'tool_mode'>, immediate = false): void {
    if (!isObservabilityEnabled() || isInsideUiOriginCall()) return;
    const seq = this.nextSeq();
    const event: ObservabilityEvent = {
      schema: 1,
      event_id: `evt_${this.engineKey}_${seq}`,
      seq,
      timestamp: new Date().toISOString(),
      instance_id: resolveInstanceId(),
      engine_key: this.engineKey,
      engine_pid: this.enginePid,
      engine_birth_utc: this.engineBirthUtc,
      provider: resolveProvider(),
      access_mode: resolveAccessMode(),
      tool_mode: resolveToolMode(),
      ...partial,
    };

    try {
      this.pendingLines.push(JSON.stringify(event) + '\n');
      if (immediate || this.pendingLines.length >= 32) {
        this.flushSync();
      } else if (!this.flushTimer) {
        this.flushTimer = setTimeout(() => {
          this.flushTimer = null;
          this.flushSync();
        }, FLUSH_DEBOUNCE_MS);
        this.flushTimer.unref();
      }
    } catch {
      // Observability must never impact MCP execution
    }
  }

  private rotateIfNeeded(): void {
    try {
      if (!fs.existsSync(this.eventsPath)) return;
      const stat = fs.statSync(this.eventsPath);
      if (stat.size < getMaxEventFileBytes()) return;
      try {
        if (fs.existsSync(this.archiveEventsPath)) {
          fs.unlinkSync(this.archiveEventsPath);
        }
      } catch {
        // Ignore cleanup failure
      }
      fs.renameSync(this.eventsPath, this.archiveEventsPath);
    } catch {
      // Ignore rotation failure
    }
  }

  public flushSync(): void {
    if (!isObservabilityEnabled() || this.pendingLines.length === 0) return;
    if (!this.ensureDir()) return;
    const batch = this.pendingLines.join('');
    this.pendingLines = [];
    try {
      this.rotateIfNeeded();
      fs.appendFileSync(this.eventsPath, batch, 'utf8');
    } catch (err) {
      if (!this.warnedError) {
        this.warnedError = true;
        process.stderr.write(`[LDC-Observability] write degraded: ${err instanceof Error ? err.message : String(err)}\n`);
      }
    }
  }

  private scheduleSnapshot(immediate = false): void {
    if (!isObservabilityEnabled()) return;
    if (immediate) {
      if (this.snapshotTimer) {
        clearTimeout(this.snapshotTimer);
        this.snapshotTimer = null;
      }
      this.writeSnapshotSync();
      return;
    }
    if (this.snapshotTimer) return;
    this.snapshotTimer = setTimeout(() => {
      this.snapshotTimer = null;
      this.writeSnapshotSync();
    }, SNAPSHOT_DEBOUNCE_MS);
    this.snapshotTimer.unref();
  }

  private writeSnapshotSync(): void {
    if (!isObservabilityEnabled()) return;
    if (!this.ensureDir()) return;
    const payload = {
      schema: 1,
      updated_utc: new Date().toISOString(),
      instance_id: resolveInstanceId(),
      engine_key: this.engineKey,
      engine_pid: this.enginePid,
      engine_birth_utc: this.engineBirthUtc,
      provider: resolveProvider(),
      access_mode: resolveAccessMode(),
      tool_mode: resolveToolMode(),
      last_seq: this.seq,
      active_requests: Array.from(this.activeRequests.values()).map((r) => ({
        request_id: r.requestId,
        rpc_id: r.rpcId,
        tool_name: r.toolName,
        client_name: r.clientName,
        session_id: r.sessionId,
        started_utc: r.startedAtUtc,
        execution_ids: [...r.executionIds],
        arg_summary: r.argSummary,
      })),
      active_executions: Array.from(this.activeExecutions.values()).map((e) => ({
        execution_id: e.executionId,
        kind: e.kind,
        origin_request_id: e.originRequestId,
        tool_name: e.toolName,
        status: e.status,
        started_utc: e.startedAtUtc,
        pid: e.pid ?? null,
        detail: e.detail ?? null,
      })),
    };
    const tmp = path.join(this.obsDir, `active.${this.engineKey}.${randomBytes(3).toString('hex')}.tmp`);
    try {
      fs.writeFileSync(tmp, JSON.stringify(payload), 'utf8');
      fs.renameSync(tmp, this.activePath);
    } catch {
      try {
        if (fs.existsSync(tmp)) fs.unlinkSync(tmp);
      } catch {
        // Ignore cleanup failure
      }
    }
  }

  public recordEngineStarted(detail?: Record<string, unknown>): void {
    if (!isObservabilityEnabled()) return;
    this.emit(
      {
        client_name: null,
        session_id: null,
        request_id: null,
        rpc_id: null,
        task_id: null,
        execution_id: null,
        execution_kind: null,
        tool_name: null,
        event_type: 'engine.started',
        status: 'running',
        duration_ms: null,
        arg_summary: detail ?? null,
      },
      true
    );
    this.scheduleSnapshot(true);
  }

  public recordEngineStopping(reason = 'shutdown'): void {
    if (!isObservabilityEnabled()) return;
    const now = Date.now();
    for (const req of this.activeRequests.values()) {
      if (req.finished) continue;
      req.finished = true;
      this.emit(
        {
          client_name: req.clientName,
          session_id: req.sessionId,
          request_id: req.requestId,
          rpc_id: req.rpcId,
          task_id: req.taskId,
          execution_id: req.executionIds[req.executionIds.length - 1] ?? null,
          execution_kind: null,
          tool_name: req.toolName,
          event_type: 'request.aborted',
          status: 'aborted',
          duration_ms: Math.max(0, now - req.startedAtMs),
          error_summary: `Engine stopping (${reason})`,
        },
        false
      );
    }
    this.activeRequests.clear();

    for (const exec of this.activeExecutions.values()) {
      this.emit(
        {
          client_name: null,
          session_id: null,
          request_id: exec.originRequestId,
          rpc_id: null,
          task_id: null,
          execution_id: exec.executionId,
          execution_kind: exec.kind,
          tool_name: exec.toolName,
          event_type: 'execution.terminated',
          status: 'terminated',
          duration_ms: Math.max(0, now - exec.startedAtMs),
          error_summary: `Engine stopping (${reason})`,
        },
        false
      );
    }
    this.activeExecutions.clear();
    this.terminalExecutionIds.clear();
    this.searchExecutionIds.clear();

    this.emit(
      {
        client_name: null,
        session_id: null,
        request_id: null,
        rpc_id: null,
        task_id: null,
        execution_id: null,
        execution_kind: null,
        tool_name: null,
        event_type: 'engine.stopping',
        status: 'terminated',
        duration_ms: null,
        arg_summary: { reason },
      },
      true
    );
    this.scheduleSnapshot(true);
  }

  public runToolRequest<T>(
    params: {
      toolName: string;
      args: unknown;
      rpcId?: string | number | null;
      sessionId?: string | null;
      taskId?: string | null;
      clientName?: string | null;
      signal?: AbortSignal;
    },
    fn: (ctx: RequestTraceContext) => Promise<T>
  ): Promise<T> {
    if (!isObservabilityEnabled()) {
      const dummy: RequestTraceContext = {
        requestId: '',
        rpcId: null,
        toolName: params.toolName,
        sessionId: null,
        taskId: null,
        clientName: null,
        startedAtMs: Date.now(),
        startedAtUtc: new Date().toISOString(),
        argSummary: null,
        executionIds: [],
        detached: false,
        cancelled: false,
        finished: false,
      };
      return fn(dummy);
    }

    const startedAtMs = Date.now();
    const requestId = `req_${this.engineKey}_${this.seq + 1}_${randomBytes(2).toString('hex')}`;
    const ctx: RequestTraceContext = {
      requestId,
      rpcId: params.rpcId ?? null,
      toolName: params.toolName,
      sessionId: params.sessionId ?? null,
      taskId: params.taskId ?? null,
      clientName: params.clientName ?? null,
      startedAtMs,
      startedAtUtc: new Date(startedAtMs).toISOString(),
      argSummary: summarizeToolArgs(params.toolName, params.args),
      executionIds: [],
      detached: false,
      cancelled: false,
      finished: false,
    };

    this.activeRequests.set(requestId, ctx);
    this.emit({
      client_name: ctx.clientName,
      session_id: ctx.sessionId,
      request_id: ctx.requestId,
      rpc_id: ctx.rpcId,
      task_id: ctx.taskId,
      execution_id: null,
      execution_kind: null,
      tool_name: ctx.toolName,
      event_type: 'request.received',
      status: 'running',
      duration_ms: null,
      arg_summary: ctx.argSummary,
    });
    this.scheduleSnapshot();

    const onAbort = () => {
      if (ctx.finished || ctx.cancelled) return;
      ctx.cancelled = true;
      this.emit({
        client_name: ctx.clientName,
        session_id: ctx.sessionId,
        request_id: ctx.requestId,
        rpc_id: ctx.rpcId,
        task_id: ctx.taskId,
        execution_id: ctx.executionIds[ctx.executionIds.length - 1] ?? null,
        execution_kind: null,
        tool_name: ctx.toolName,
        event_type: 'request.cancelled',
        status: 'cancelled',
        duration_ms: Math.max(0, Date.now() - ctx.startedAtMs),
      });
    };

    if (params.signal) {
      if (params.signal.aborted) {
        onAbort();
      } else {
        params.signal.addEventListener('abort', onAbort, { once: true });
      }
    }

    return requestTraceStorage.run(ctx, async () => {
      try {
        return await fn(ctx);
      } finally {
        if (params.signal) {
          params.signal.removeEventListener('abort', onAbort);
        }
      }
    });
  }

  public finishToolRequest(
    ctx: RequestTraceContext,
    outcome: {
      status: 'completed' | 'failed' | 'rejected' | 'cancelled';
      errorSummary?: string | null;
      detached?: boolean;
      resultMetrics?: { result_bytes: number; result_lines: number } | null;
    }
  ): void {
    if (!isObservabilityEnabled() || !ctx.requestId || ctx.finished) return;
    ctx.finished = true;
    this.activeRequests.delete(ctx.requestId);

    const finalStatus = ctx.cancelled ? 'cancelled' : outcome.status;
    const eventType: ObservabilityEventType =
      finalStatus === 'completed'
        ? 'request.completed'
        : finalStatus === 'rejected'
          ? 'request.rejected'
          : finalStatus === 'cancelled'
            ? 'request.cancelled'
            : 'request.failed';

    const executionId = ctx.executionIds[ctx.executionIds.length - 1] ?? null;
    const detached = Boolean(outcome.detached || ctx.detached);

    this.emit({
      client_name: ctx.clientName,
      session_id: ctx.sessionId,
      request_id: ctx.requestId,
      rpc_id: ctx.rpcId,
      task_id: ctx.taskId,
      execution_id: executionId,
      execution_kind: executionId
        ? executionId.startsWith('proc:')
          ? 'terminal'
          : executionId.startsWith('search:')
            ? 'search'
            : null
        : null,
      tool_name: ctx.toolName,
      event_type: eventType,
      status: finalStatus,
      duration_ms: Math.max(0, Date.now() - ctx.startedAtMs),
      detached: detached || undefined,
      result_bytes: outcome.resultMetrics ? outcome.resultMetrics.result_bytes : undefined,
      result_lines: outcome.resultMetrics ? outcome.resultMetrics.result_lines : undefined,
      error_summary: outcome.errorSummary ?? null,
    });
    this.scheduleSnapshot();
  }

  public getCurrentRequestContext(): RequestTraceContext | undefined {
    return requestTraceStorage.getStore();
  }

  public linkExecutionToCurrentRequest(executionId: string, detached = false): void {
    const ctx = requestTraceStorage.getStore();
    if (!ctx) return;
    if (!ctx.executionIds.includes(executionId)) {
      ctx.executionIds.push(executionId);
    }
    if (detached) ctx.detached = true;
  }

  public getTerminalExecutionId(pid: number): string | undefined {
    return this.terminalExecutionIds.get(pid);
  }

  public getSearchExecutionId(searchSessionId: string): string | undefined {
    return this.searchExecutionIds.get(searchSessionId);
  }

  public recordTerminalStarted(pid: number, detail?: Record<string, unknown>): string {
    const startedAtMs = Date.now();
    const executionId = `proc:${this.enginePid}:${pid}:${startedAtMs}`;
    if (isInsideUiOriginCall()) return executionId;
    this.terminalExecutionIds.set(pid, executionId);
    const ctx = requestTraceStorage.getStore();
    if (ctx && !ctx.executionIds.includes(executionId)) {
      ctx.executionIds.push(executionId);
    }

    if (!isObservabilityEnabled()) return executionId;

    let sanitizedDetail: Record<string, unknown> | null = null;
    if (detail) {
      sanitizedDetail = { ...detail };
      if ('shell' in sanitizedDetail) {
        const safeShell = sanitizeShellExecutableName(sanitizedDetail.shell);
        if (safeShell) {
          sanitizedDetail.shell = safeShell;
        } else {
          delete sanitizedDetail.shell;
        }
      }
      if (Object.keys(sanitizedDetail).length === 0) {
        sanitizedDetail = null;
      }
    }

    const record: ActiveExecutionRecord = {
      executionId,
      kind: 'terminal',
      originRequestId: ctx?.requestId ?? null,
      toolName: ctx?.toolName ?? 'start_process',
      startedAtMs,
      startedAtUtc: new Date(startedAtMs).toISOString(),
      status: 'running',
      pid,
      detail: sanitizedDetail,
    };
    this.activeExecutions.set(executionId, record);

    this.emit({
      client_name: ctx?.clientName ?? null,
      session_id: ctx?.sessionId ?? null,
      request_id: ctx?.requestId ?? null,
      rpc_id: ctx?.rpcId ?? null,
      task_id: ctx?.taskId ?? null,
      execution_id: executionId,
      execution_kind: 'terminal',
      tool_name: record.toolName,
      event_type: 'execution.started',
      status: 'running',
      duration_ms: null,
      arg_summary: { pid, ...(sanitizedDetail ?? {}) },
    });
    this.scheduleSnapshot();
    return executionId;
  }

  public recordTerminalWaitingInput(pid: number): void {
    if (!isObservabilityEnabled()) return;
    const executionId = this.terminalExecutionIds.get(pid);
    if (!executionId) return;
    const record = this.activeExecutions.get(executionId);
    if (!record || record.status === 'waiting_input') return;
    record.status = 'waiting_input';

    const ctx = requestTraceStorage.getStore();
    this.emit({
      client_name: ctx?.clientName ?? null,
      session_id: ctx?.sessionId ?? null,
      request_id: ctx?.requestId ?? record.originRequestId,
      rpc_id: ctx?.rpcId ?? null,
      task_id: ctx?.taskId ?? null,
      execution_id: executionId,
      execution_kind: 'terminal',
      tool_name: record.toolName,
      event_type: 'execution.waiting_input',
      status: 'waiting_input',
      duration_ms: Math.max(0, Date.now() - record.startedAtMs),
      arg_summary: { pid },
    });
    this.scheduleSnapshot();
  }

  public recordTerminalFinished(
    pid: number,
    outcome: {
      exitCode?: number | null;
      signal?: string | null;
      terminated?: boolean;
      errorSummary?: string | null;
    }
  ): void {
    const executionId = this.terminalExecutionIds.get(pid);
    if (!executionId) return;
    this.terminalExecutionIds.delete(pid);
    const record = this.activeExecutions.get(executionId);
    this.activeExecutions.delete(executionId);
    if (!isObservabilityEnabled()) return;

    const failed = Boolean(outcome.errorSummary) || (outcome.exitCode !== null && outcome.exitCode !== undefined && outcome.exitCode !== 0);
    const status: ObservabilityStatus = outcome.terminated
      ? 'terminated'
      : failed
        ? 'failed'
        : 'completed';
    const eventType: ObservabilityEventType = outcome.terminated
      ? 'execution.terminated'
      : failed
        ? 'execution.failed'
        : 'execution.completed';

    this.emit({
      client_name: null,
      session_id: null,
      request_id: record?.originRequestId ?? null,
      rpc_id: null,
      task_id: null,
      execution_id: executionId,
      execution_kind: 'terminal',
      tool_name: record?.toolName ?? 'start_process',
      event_type: eventType,
      status,
      duration_ms: record ? Math.max(0, Date.now() - record.startedAtMs) : null,
      exit_code: outcome.exitCode ?? null,
      signal: outcome.signal ?? null,
      arg_summary: { pid },
      error_summary: outcome.errorSummary ?? null,
    });
    this.scheduleSnapshot();
  }

  public recordSearchStarted(searchSessionId: string, detail?: Record<string, unknown>): string {
    const startedAtMs = Date.now();
    const executionId = `search:${this.enginePid}:${searchSessionId}`;
    if (isInsideUiOriginCall()) return executionId;
    this.searchExecutionIds.set(searchSessionId, executionId);
    const ctx = requestTraceStorage.getStore();
    if (ctx && !ctx.executionIds.includes(executionId)) {
      ctx.executionIds.push(executionId);
    }

    if (!isObservabilityEnabled()) return executionId;

    const record: ActiveExecutionRecord = {
      executionId,
      kind: 'search',
      originRequestId: ctx?.requestId ?? null,
      toolName: ctx?.toolName ?? 'start_search',
      startedAtMs,
      startedAtUtc: new Date(startedAtMs).toISOString(),
      status: 'running',
      detail: { search_id: searchSessionId, ...(detail ?? {}) },
    };
    this.activeExecutions.set(executionId, record);

    this.emit({
      client_name: ctx?.clientName ?? null,
      session_id: ctx?.sessionId ?? null,
      request_id: ctx?.requestId ?? null,
      rpc_id: ctx?.rpcId ?? null,
      task_id: ctx?.taskId ?? null,
      execution_id: executionId,
      execution_kind: 'search',
      tool_name: record.toolName,
      event_type: 'execution.started',
      status: 'running',
      duration_ms: null,
      arg_summary: record.detail,
    });
    this.scheduleSnapshot();
    return executionId;
  }

  public recordSearchFinished(
    searchSessionId: string,
    outcome: {
      outcome?: string;
      totalMatches?: number;
      runtimeMs?: number;
      errorSummary?: string | null;
    }
  ): void {
    const executionId = this.searchExecutionIds.get(searchSessionId);
    if (!executionId) return;
    this.searchExecutionIds.delete(searchSessionId);
    const record = this.activeExecutions.get(executionId);
    this.activeExecutions.delete(executionId);
    if (!isObservabilityEnabled()) return;

    const isStopped = outcome.outcome === 'stopped' || outcome.outcome === 'timed_out';
    const isFailed = outcome.outcome === 'failed' || Boolean(outcome.errorSummary);
    const status: ObservabilityStatus = isFailed
      ? 'failed'
      : isStopped
        ? 'terminated'
        : 'completed';
    const eventType: ObservabilityEventType = isFailed
      ? 'execution.failed'
      : isStopped
        ? 'execution.terminated'
        : 'execution.completed';

    this.emit({
      client_name: null,
      session_id: null,
      request_id: record?.originRequestId ?? null,
      rpc_id: null,
      task_id: null,
      execution_id: executionId,
      execution_kind: 'search',
      tool_name: record?.toolName ?? 'start_search',
      event_type: eventType,
      status,
      duration_ms: outcome.runtimeMs ?? (record ? Math.max(0, Date.now() - record.startedAtMs) : null),
      arg_summary: {
        search_id: searchSessionId,
        outcome: outcome.outcome ?? 'completed',
        total_matches: outcome.totalMatches ?? 0,
      },
      error_summary: outcome.errorSummary ?? null,
    });
    this.scheduleSnapshot();
  }
}

export const observability = new ObservabilityRecorder();

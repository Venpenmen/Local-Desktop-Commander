using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.CompilerServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace LocalDC.Gui;

public sealed class ActivityTimelineStep
{
    public string When { get; init; } = "";
    public string Label { get; init; } = "";
    public string Detail { get; init; } = "";
    public string Display => string.IsNullOrWhiteSpace(Detail) ? $"{When}  {Label}" : $"{When}  {Label} · {Detail}";
}

public sealed class ActivityRow
{
    public string Key { get; init; } = "";
    public string RequestId { get; init; } = "";
    public string? ExecutionId { get; set; }
    public string? ExecutionKind { get; set; }
    public string Provider { get; init; } = "unknown";
    public string ProviderLabel => Provider switch
    {
        "openai" => "ChatGPT",
        "gemini" => "Gemini",
        "local-dev" => "本地开发",
        "stdio" => "本地 stdio",
        _ => Provider
    };
    public string ToolName { get; init; } = "—";
    public string Status { get; set; } = "running";
    public string? ExecutionStatus { get; set; }
    public bool Detached { get; set; }
    public int? ExitCode { get; set; }
    public long? DurationMs { get; set; }
    public DateTimeOffset StartedUtc { get; init; }
    public DateTimeOffset UpdatedUtc { get; set; }
    public long LastSeq { get; set; }
    public string ArgSummary { get; set; } = "—";
    public string ErrorSummary { get; set; } = "";
    public int EnginePid { get; init; }
    public string? ClientName { get; set; }
    public HashSet<string> LinkedExecutionIds { get; } = new(StringComparer.Ordinal);
    public List<ActivityTimelineStep> Steps { get; } = [];

    public bool IsActive => Status is "running" or "waiting_input" || ExecutionStatus is "running" or "waiting_input";
    public bool HasError => !string.IsNullOrWhiteSpace(ErrorSummary);

    public string EffectiveStatus =>
        ExecutionStatus is "running" or "waiting_input" or "interrupted" or "failed" or "terminated"
            ? ExecutionStatus
            : Status;

    public string StatusBadge => EffectiveStatus switch
    {
        "running" => Detached ? "● 后台运行中" : "● 运行中",
        "waiting_input" => "⏳ 等待输入",
        "completed" => "✓ 成功",
        "failed" => "✕ 失败",
        "rejected" => "⊘ 已拒绝",
        "cancelled" => "⊘ 已取消",
        "aborted" => "◌ 已中止",
        "terminated" => "■ 已终止",
        "interrupted" => "◌ 已中断",
        _ => EffectiveStatus
    };

    public string StartedLocal => StartedUtc == default ? "时间未知" : StartedUtc.ToLocalTime().ToString("MM-dd HH:mm:ss");
    public string DurationText => DurationMs is null ? "—" : DurationMs < 1000 ? $"{DurationMs} ms" : $"{DurationMs / 1000.0:0.00} s";
    public string Subtitle
    {
        get
        {
            var parts = new List<string> { ProviderLabel, StartedLocal, DurationText };
            if (!string.IsNullOrWhiteSpace(ExecutionKind))
                parts.Add(ExecutionKind == "terminal" ? "终端进程" : "后台搜索");
            if (ExitCode is not null)
                parts.Add($"exit {ExitCode}");
            return string.Join(" · ", parts);
        }
    }
    public string StepsText => string.Join(Environment.NewLine, Steps.Select(s => s.Display));
}

/// <summary>Read-only observability view model for M2 tool-call and execution timelines.</summary>
public sealed class M2ActivityCenter : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;

    public const int MaxTrackedRows = 400;
    public const int MaxSeenEvents = 4000;
    public const int MaxExecutionMappings = 1600;
    public const int MaxLinkedExecutionsPerRow = 64;
    public const int MaxStepsPerRow = 100;
    private const long InitialTailBytes = 262144;

    private static readonly Regex PerPidEventsRegex = new(
        @"^events\.(\d+)\.jsonl$",
        RegexOptions.Compiled | RegexOptions.IgnoreCase, TimeSpan.FromMilliseconds(100));

    private static readonly Regex ExtraSensitive = new(
        """(?i)\bauthorization\s*[:=]\s*(?:bearer|basic|digest|token)\s+[^\s,;'"`]+|\b(?:bearer|basic)\s+[A-Za-z0-9._~+/=-]{8,}|\b(?:x-api-key|passwd|pwd|access[_ -]?token|refresh[_ -]?token|id[_ -]?token)\b\s*(?::|=|\s)\s*[^\s,;'"`]+|\b(?:ghp_[a-z0-9]{20,}|github_pat_[a-z0-9_]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})\b""",
        RegexOptions.Compiled, TimeSpan.FromMilliseconds(100));

    private readonly Dictionary<string, ActivityRow> byRequest = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> executionToRequest = new(StringComparer.Ordinal);
    private readonly Queue<string> executionOrder = new();
    private readonly HashSet<string> seenEventIds = new(StringComparer.Ordinal);
    private readonly Queue<string> seenEventOrder = new();
    private readonly List<string> insertionOrder = [];

    private readonly Dictionary<string, long> fileOffsets = new(StringComparer.OrdinalIgnoreCase);
    private string? trackedObsDir;
    private string providerFilter = "全部";
    private string statusFilter = "全部";
    private string search = "";
    private bool autoRefresh = true;
    private string statusText = "尚未读取调用观测数据";
    private ActivityRow? selectedRow;
    private int activeRequestsCount;
    private int activeExecutionsCount;
    private int successCount;
    private int failedCount;

    public ObservableCollection<ActivityRow> Rows { get; } = [];
    public string ProviderFilter { get => providerFilter; set { providerFilter = value ?? "全部"; RefreshView(); } }
    public string StatusFilter { get => statusFilter; set { statusFilter = value ?? "全部"; RefreshView(); } }
    public string Search { get => search; set { search = value ?? ""; RefreshView(); } }
    public bool AutoRefresh { get => autoRefresh; set { autoRefresh = value; Notify(); } }
    public string StatusText { get => statusText; set { statusText = value; Notify(); } }
    public ActivityRow? SelectedRow { get => selectedRow; set { selectedRow = value; Notify(); Notify(nameof(HasSelection)); } }
    public bool HasSelection => selectedRow is not null;
    public bool HasNoMatches => Rows.Count == 0;
    public int ActiveRequestsCount { get => activeRequestsCount; private set { activeRequestsCount = value; Notify(); } }
    public int ActiveExecutionsCount { get => activeExecutionsCount; private set { activeExecutionsCount = value; Notify(); } }
    public int SuccessCount { get => successCount; private set { successCount = value; Notify(); } }
    public int FailedCount { get => failedCount; private set { failedCount = value; Notify(); } }
    public int TotalCount => byRequest.Count;
    public int SeenEventCount => seenEventIds.Count;
    public int ExecutionMappingCount => executionToRequest.Count;
    public string ExportText => string.Join(Environment.NewLine, Rows.Select(r =>
        $"{r.StartedLocal} [{r.ProviderLabel}] {r.ToolName} ({r.StatusBadge}) {r.DurationText} req={r.RequestId}" +
        (string.IsNullOrWhiteSpace(r.ErrorSummary) ? "" : $" err={r.ErrorSummary}")));

    public void Notify([CallerMemberName] string? property = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(property));

    public static string RedactText(string? value)
    {
        if (string.IsNullOrEmpty(value)) return "";
        string pre;
        try { pre = ExtraSensitive.Replace(value, "[凭据信息已隐藏]"); }
        catch (RegexMatchTimeoutException) { return "[日志内容已隐藏]"; }
        return B4LogCenter.Redact(pre);
    }

    public void Reset()
    {
        byRequest.Clear();
        executionToRequest.Clear();
        executionOrder.Clear();
        seenEventIds.Clear();
        seenEventOrder.Clear();
        insertionOrder.Clear();
        fileOffsets.Clear();
        trackedObsDir = null;
        SelectedRow = null;
        RefreshView();
    }

    public void ApplyApiResponse(JsonElement result)
    {
        if (result.ValueKind != JsonValueKind.Object)
            throw new InvalidDataException("调用观测接口未返回对象");

        if (result.TryGetProperty("events", out var events) && events.ValueKind == JsonValueKind.Array)
        {
            foreach (var ev in events.EnumerateArray())
                IngestEvent(ev);
        }

        if (result.TryGetProperty("engines", out var engines) && engines.ValueKind == JsonValueKind.Array && engines.GetArrayLength() > 0)
        {
            foreach (var eng in engines.EnumerateArray())
            {
                if (eng.ValueKind != JsonValueKind.Object) continue;
                var state = Str(eng, "engineState")
                    ?? (eng.TryGetProperty("engineAlive", out var ea) && ea.ValueKind == JsonValueKind.True ? "alive" : "dead");
                ReconcileActiveSnapshot(eng, state);
            }
        }
        else if (result.TryGetProperty("active", out var active) && active.ValueKind == JsonValueKind.Object)
        {
            var state = Str(result, "engineState")
                ?? (result.TryGetProperty("engineAlive", out var ea) && ea.ValueKind == JsonValueKind.True ? "alive" : "dead");
            ReconcileActiveSnapshot(active, state);
        }

        RefreshView();
        StatusText = $"已追踪 {byRequest.Count} 次调用 · 活跃请求 {ActiveRequestsCount} · 后台执行 {ActiveExecutionsCount} · {DateTime.Now:HH:mm:ss}（来源：管理 API）";
    }

    public bool TryReadDirectIncremental(string observabilityDir)
    {
        if (string.IsNullOrWhiteSpace(observabilityDir) || !Directory.Exists(observabilityDir))
            return false;
        if (IsReparsePoint(observabilityDir))
            return false;

        if (!string.Equals(trackedObsDir, observabilityDir, StringComparison.OrdinalIgnoreCase))
        {
            trackedObsDir = observabilityDir;
            fileOffsets.Clear();
        }

        // Discover per-PID event files (events.<pid>.jsonl + archive events.<pid>.1.jsonl) plus legacy events.jsonl
        var pairs = new List<(string Current, string Archive)>();
        try
        {
            foreach (var file in Directory.GetFiles(observabilityDir, "events.*.jsonl"))
            {
                var name = Path.GetFileName(file);
                var m = PerPidEventsRegex.Match(name);
                if (!m.Success) continue;
                var pidStr = m.Groups[1].Value;
                pairs.Add((file, Path.Combine(observabilityDir, $"events.{pidStr}.1.jsonl")));
            }
        }
        catch { }

        var legacyEvents = Path.Combine(observabilityDir, "events.jsonl");
        var legacyArchive = Path.Combine(observabilityDir, "events.1.jsonl");
        if (File.Exists(legacyEvents) || File.Exists(legacyArchive))
            pairs.Add((legacyEvents, legacyArchive));

        var activePaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var (eventsFile, archiveFile) in pairs)
        {
            activePaths.Add(eventsFile);
            if (IsReparsePoint(eventsFile) || IsReparsePoint(archiveFile))
                continue;

            if (!fileOffsets.TryGetValue(eventsFile, out var offset))
            {
                var currentLen = File.Exists(eventsFile) ? new FileInfo(eventsFile).Length : 0;
                if (currentLen < InitialTailBytes && File.Exists(archiveFile))
                {
                    var archiveBudget = InitialTailBytes - currentLen;
                    ReadTailCompleteLines(archiveFile, archiveBudget);
                }
                fileOffsets[eventsFile] = File.Exists(eventsFile)
                    ? ReadTailCompleteLines(eventsFile, InitialTailBytes)
                    : 0;
            }
            else if (File.Exists(eventsFile))
            {
                var currentLen = new FileInfo(eventsFile).Length;
                if (currentLen < offset)
                {
                    // Rotation detected: drain unread tail of rotated archive starting from previous offset.
                    if (File.Exists(archiveFile))
                    {
                        var archiveLen = new FileInfo(archiveFile).Length;
                        if (archiveLen > offset)
                            _ = ReadCompleteLinesFromOffset(archiveFile, offset);
                        else if (archiveLen > 0)
                            _ = ReadTailCompleteLines(archiveFile, InitialTailBytes);
                    }
                    offset = 0;
                }
                if (currentLen > offset)
                {
                    offset = ReadCompleteLinesFromOffset(eventsFile, offset);
                }
                fileOffsets[eventsFile] = offset;
            }
        }

        // Prune offsets for deleted event files
        if (fileOffsets.Count > activePaths.Count)
        {
            foreach (var stale in fileOffsets.Keys.Where(k => !activePaths.Contains(k)).ToList())
                fileOffsets.Remove(stale);
        }

        // Reconcile all per-engine active snapshots (active.<pid>.json + legacy active.json)
        var snapshotFiles = new List<string>();
        try
        {
            snapshotFiles.AddRange(Directory.GetFiles(observabilityDir, "active.*.json"));
        }
        catch { }
        var legacyActive = Path.Combine(observabilityDir, "active.json");
        if (File.Exists(legacyActive)) snapshotFiles.Add(legacyActive);

        foreach (var af in snapshotFiles)
        {
            if (IsReparsePoint(af)) continue;
            try
            {
                using var afs = new FileStream(af, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
                using var doc = JsonDocument.Parse(afs);
                var root = doc.RootElement;
                var pid = root.TryGetProperty("engine_pid", out var p) && p.TryGetInt32(out var pidVal) ? pidVal : 0;
                var birth = root.TryGetProperty("engine_birth_utc", out var b) ? b.GetString() : null;
                var state = GetProcessState(pid, birth);
                ReconcileActiveSnapshot(root, state);
            }
            catch { /* atomic rename in progress; next tick will read cleanly */ }
        }

        RefreshView();
        StatusText = $"已追踪 {byRequest.Count} 次调用 · 活跃请求 {ActiveRequestsCount} · 后台执行 {ActiveExecutionsCount} · {DateTime.Now:HH:mm:ss}（准实时只读）";
        return true;
    }

    /// <summary>
    /// Reads only complete '\n'-terminated lines starting from startOffset.
    /// Trailing partial lines (no '\n' yet) are left unconsumed so the next tick reads them whole.
    /// </summary>
    private long ReadCompleteLinesFromOffset(string filePath, long startOffset)
    {
        using var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        if (startOffset < 0 || startOffset >= fs.Length) return startOffset;

        var toRead = fs.Length - startOffset;
        if (toRead > 4 * 1024 * 1024) toRead = 4 * 1024 * 1024;
        var buffer = new byte[toRead];
        fs.Seek(startOffset, SeekOrigin.Begin);
        var bytesRead = 0;
        while (bytesRead < buffer.Length)
        {
            var n = fs.Read(buffer, bytesRead, buffer.Length - bytesRead);
            if (n <= 0) break;
            bytesRead += n;
        }
        if (bytesRead == 0) return startOffset;

        var lastNewline = Array.LastIndexOf(buffer, (byte)'\n', bytesRead - 1);
        if (lastNewline < 0)
            return startOffset; // Partial line only; do NOT advance offset

        var completeLen = lastNewline + 1;
        var text = Encoding.UTF8.GetString(buffer, 0, completeLen);
        IngestLinesText(text);
        return startOffset + completeLen;
    }

    private long ReadTailCompleteLines(string filePath, long maxBytes)
    {
        using var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        if (fs.Length == 0) return 0;
        if (fs.Length <= maxBytes)
            return ReadCompleteLinesFromOffset(filePath, 0);

        var start = fs.Length - maxBytes;
        fs.Seek(start, SeekOrigin.Begin);
        var buf = new byte[maxBytes];
        var bytesRead = 0;
        while (bytesRead < buf.Length)
        {
            var n = fs.Read(buf, bytesRead, buf.Length - bytesRead);
            if (n <= 0) break;
            bytesRead += n;
        }
        if (bytesRead == 0) return start;

        var firstNewline = Array.IndexOf(buf, (byte)'\n', 0, bytesRead);
        if (firstNewline < 0) return start; // No complete line in window; do NOT skip trailing partial line
        if (firstNewline + 1 >= bytesRead) return start + firstNewline + 1;
        var lastNewline = Array.LastIndexOf(buf, (byte)'\n', bytesRead - 1);
        if (lastNewline <= firstNewline) return start + firstNewline + 1;

        var sliceStart = firstNewline + 1;
        var sliceLen = lastNewline - firstNewline;
        var text = Encoding.UTF8.GetString(buf, sliceStart, sliceLen);
        IngestLinesText(text);
        return start + lastNewline + 1;
    }

    private void IngestLinesText(string text)
    {
        using var reader = new StringReader(text);
        string? line;
        while ((line = reader.ReadLine()) is not null)
        {
            if (string.IsNullOrWhiteSpace(line)) continue;
            try
            {
                using var doc = JsonDocument.Parse(line);
                IngestEvent(doc.RootElement);
            }
            catch { /* skip malformed line */ }
        }
    }

    private bool TrackSeenEvent(string eventId)
    {
        if (!seenEventIds.Add(eventId)) return false;
        seenEventOrder.Enqueue(eventId);
        while (seenEventOrder.Count > MaxSeenEvents)
        {
            var evicted = seenEventOrder.Dequeue();
            seenEventIds.Remove(evicted);
        }
        return true;
    }

    private void TrackExecutionMapping(string execId, string requestKey)
    {
        if (!executionToRequest.TryAdd(execId, requestKey)) return;
        executionOrder.Enqueue(execId);
        while (executionOrder.Count > MaxExecutionMappings)
        {
            var evicted = executionOrder.Dequeue();
            executionToRequest.Remove(evicted);
        }
    }

    private void IngestEvent(JsonElement ev)
    {
        if (ev.ValueKind != JsonValueKind.Object) return;
        var eventId = Str(ev, "event_id");
        if (!string.IsNullOrWhiteSpace(eventId) && !TrackSeenEvent(eventId)) return;

        var eventType = Str(ev, "event_type") ?? "";
        if (eventType.StartsWith("engine.", StringComparison.Ordinal)) return;

        var reqId = Str(ev, "request_id");
        var execId = Str(ev, "execution_id");
        if (string.IsNullOrWhiteSpace(reqId) && !string.IsNullOrWhiteSpace(execId) &&
            executionToRequest.TryGetValue(execId, out var mapped))
        {
            reqId = mapped;
        }
        var key = !string.IsNullOrWhiteSpace(reqId) ? reqId : execId;
        if (string.IsNullOrWhiteSpace(key)) return;

        var ts = ParseTime(Str(ev, "timestamp"));
        var seq = ev.TryGetProperty("seq", out var s) && s.TryGetInt64(out var seqVal) ? seqVal : 0;
        var status = Str(ev, "status") ?? "running";
        var tool = Str(ev, "tool_name") ?? "—";
        var provider = Str(ev, "provider") ?? "unknown";
        var enginePid = ev.TryGetProperty("engine_pid", out var ep) && ep.TryGetInt32(out var epv) ? epv : 0;

        if (!byRequest.TryGetValue(key, out var row))
        {
            row = new ActivityRow
            {
                Key = key,
                RequestId = reqId ?? key,
                Provider = provider,
                ToolName = tool,
                Status = status,
                StartedUtc = ts,
                UpdatedUtc = ts,
                LastSeq = seq,
                EnginePid = enginePid,
                ClientName = Str(ev, "client_name")
            };
            byRequest[key] = row;
            insertionOrder.Add(key);
            if (insertionOrder.Count > MaxTrackedRows)
            {
                var oldest = insertionOrder[0];
                insertionOrder.RemoveAt(0);
                if (byRequest.Remove(oldest, out var removedRow))
                {
                    foreach (var linked in removedRow.LinkedExecutionIds)
                        executionToRequest.Remove(linked);
                }
            }
        }

        row.UpdatedUtc = ts;
        if (seq > row.LastSeq) row.LastSeq = seq;
        if (!string.IsNullOrWhiteSpace(execId))
        {
            row.ExecutionId = execId;
            if (row.LinkedExecutionIds.Count < MaxLinkedExecutionsPerRow)
                row.LinkedExecutionIds.Add(execId);
            TrackExecutionMapping(execId, key);
        }
        var execKind = Str(ev, "execution_kind");
        if (!string.IsNullOrWhiteSpace(execKind)) row.ExecutionKind = execKind;

        if (ev.TryGetProperty("detached", out var det) && det.ValueKind == JsonValueKind.True)
            row.Detached = true;
        if (ev.TryGetProperty("exit_code", out var ec) && ec.TryGetInt32(out var ecVal))
            row.ExitCode = ecVal;
        if (ev.TryGetProperty("duration_ms", out var dur) && dur.TryGetInt64(out var durVal))
            row.DurationMs = durVal;

        if (ev.TryGetProperty("arg_summary", out var argSum) && argSum.ValueKind == JsonValueKind.Object && row.ArgSummary == "—")
            row.ArgSummary = FormatArgSummary(argSum);

        var err = Str(ev, "error_summary");
        if (!string.IsNullOrWhiteSpace(err))
            row.ErrorSummary = RedactText(err);

        if (eventType.StartsWith("execution.", StringComparison.Ordinal))
        {
            row.ExecutionStatus = status;
        }
        else
        {
            row.Status = status;
        }

        if (row.Steps.Count < MaxStepsPerRow)
        {
            row.Steps.Add(new ActivityTimelineStep
            {
                When = ts == default ? "时间未知" : ts.ToLocalTime().ToString("HH:mm:ss.fff"),
                Label = FormatEventLabel(eventType, row.Detached),
                Detail = FormatStepDetail(ev)
            });
        }
    }

    private void ReconcileActiveSnapshot(JsonElement active, string engineState)
    {
        var pid = active.TryGetProperty("engine_pid", out var p) && p.TryGetInt32(out var pidVal) ? pidVal : 0;
        if (engineState == "dead" && pid > 0)
        {
            foreach (var row in byRequest.Values)
            {
                if (row.EnginePid == pid)
                {
                    if (row.Status is "running" or "waiting_input") row.Status = "interrupted";
                    if (row.ExecutionStatus is "running" or "waiting_input") row.ExecutionStatus = "interrupted";
                }
            }
        }
    }

    private void RefreshView()
    {
        var selectedKey = SelectedRow?.Key;
        var activeReq = 0;
        var activeExec = 0;
        var ok = 0;
        var fail = 0;

        foreach (var r in byRequest.Values)
        {
            if (r.Status is "running" or "waiting_input") activeReq++;
            if (r.ExecutionStatus is "running" or "waiting_input") activeExec++;
            if (r.EffectiveStatus == "completed") ok++;
            else if (r.EffectiveStatus is "failed" or "rejected" or "aborted" or "interrupted") fail++;
        }

        ActiveRequestsCount = activeReq;
        ActiveExecutionsCount = activeExec;
        SuccessCount = ok;
        FailedCount = fail;

        var filtered = byRequest.Values
            .Where(MatchesFilter)
            .OrderByDescending(r => r.IsActive)
            .ThenByDescending(r => r.StartedUtc)
            .ThenByDescending(r => r.LastSeq)
            .ToList();

        Rows.Clear();
        foreach (var r in filtered) Rows.Add(r);

        if (selectedKey is not null)
            SelectedRow = Rows.FirstOrDefault(r => r.Key == selectedKey);

        Notify(nameof(Rows));
        Notify(nameof(HasNoMatches));
        Notify(nameof(TotalCount));
        Notify(nameof(ExportText));
    }

    private bool MatchesFilter(ActivityRow r)
    {
        if (ProviderFilter != "全部" && !string.Equals(r.ProviderLabel, ProviderFilter, StringComparison.Ordinal))
            return false;
        if (StatusFilter != "全部")
        {
            var match = StatusFilter switch
            {
                "运行中" => r.IsActive,
                "成功" => r.EffectiveStatus == "completed",
                "失败" => r.EffectiveStatus is "failed" or "rejected",
                "中断/取消" => r.EffectiveStatus is "cancelled" or "aborted" or "terminated" or "interrupted",
                _ => true
            };
            if (!match) return false;
        }
        var q = Search.Trim();
        if (q.Length > 0)
        {
            var hay = $"{r.ToolName} {r.ProviderLabel} {r.RequestId} {r.ExecutionId} {r.ArgSummary} {r.ErrorSummary}";
            if (!hay.Contains(q, StringComparison.OrdinalIgnoreCase)) return false;
        }
        return true;
    }

    private static string FormatEventLabel(string eventType, bool detached) => eventType switch
    {
        "request.received" => "收到 MCP 请求",
        "request.completed" => detached ? "MCP 返回（后台继续执行）" : "MCP 请求完成",
        "request.failed" => "MCP 请求失败",
        "request.rejected" => "MCP 请求被拒绝",
        "request.cancelled" => "MCP 请求已取消",
        "request.aborted" => "MCP 请求因停机中止",
        "execution.started" => "后台执行体启动",
        "execution.waiting_input" => "进程等待输入",
        "execution.completed" => "后台执行体完成",
        "execution.failed" => "后台执行体失败",
        "execution.terminated" => "后台执行体已终止",
        _ => eventType
    };

    private static string FormatStepDetail(JsonElement ev)
    {
        var parts = new List<string>();
        if (ev.TryGetProperty("duration_ms", out var d) && d.TryGetInt64(out var dm))
            parts.Add(dm < 1000 ? $"{dm} ms" : $"{dm / 1000.0:0.00} s");
        if (ev.TryGetProperty("exit_code", out var ec) && ec.TryGetInt32(out var code))
            parts.Add($"exit={code}");
        var err = Str(ev, "error_summary");
        if (!string.IsNullOrWhiteSpace(err))
            parts.Add(RedactText(err));
        return string.Join(" · ", parts);
    }

    private static string FormatArgSummary(JsonElement obj)
    {
        var parts = new List<string>();
        foreach (var prop in obj.EnumerateObject())
        {
            var val = prop.Value.ValueKind == JsonValueKind.String ? prop.Value.GetString() : prop.Value.GetRawText();
            if (!string.IsNullOrWhiteSpace(val))
                parts.Add($"{prop.Name}={RedactText(val)}");
        }
        return parts.Count == 0 ? "—" : string.Join(", ", parts);
    }

    private static string? Str(JsonElement obj, string name) =>
        obj.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

    private static DateTimeOffset ParseTime(string? text) =>
        DateTimeOffset.TryParse(text, out var dt) ? dt : default;

    private static bool IsReparsePoint(string path)
    {
        try
        {
            if (!File.Exists(path) && !Directory.Exists(path)) return false;
            return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0;
        }
        catch { return true; }
    }

    public static string GetProcessState(int pid, string? birthUtc)
    {
        if (pid <= 0) return "dead";
        try
        {
            using var proc = Process.GetProcessById(pid);
            if (proc.HasExited) return "dead";
            if (string.IsNullOrWhiteSpace(birthUtc) || !DateTimeOffset.TryParse(birthUtc, out var expected))
                return "unknown";
            var delta = Math.Abs((proc.StartTime.ToUniversalTime() - expected.UtcDateTime).TotalSeconds);
            return delta <= 15 ? "alive" : "dead";
        }
        catch { return "dead"; }
    }
}

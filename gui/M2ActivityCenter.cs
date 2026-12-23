using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.CompilerServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace LocalDC.Gui;

public sealed class GuiUserPreferences
{
    public bool ActivityAdvancedMode { get; set; }
    public bool ActivityTimelineView { get; set; } = true;

    public static string DefaultPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "LocalDC",
        "gui-preferences.json");

    public static GuiUserPreferences Load(string? path = null)
    {
        var target = string.IsNullOrWhiteSpace(path) ? DefaultPath : path;
        try
        {
            if (!File.Exists(target)) return new GuiUserPreferences();
            var raw = File.ReadAllText(target, Encoding.UTF8);
            var parsed = JsonSerializer.Deserialize<GuiUserPreferences>(raw, new JsonSerializerOptions
            {
                PropertyNameCaseInsensitive = true
            });
            return parsed ?? new GuiUserPreferences();
        }
        catch
        {
            return new GuiUserPreferences();
        }
    }

    public static void Save(GuiUserPreferences prefs, string? path = null)
    {
        var target = string.IsNullOrWhiteSpace(path) ? DefaultPath : path;
        try
        {
            var dir = Path.GetDirectoryName(target);
            if (!string.IsNullOrWhiteSpace(dir)) Directory.CreateDirectory(dir);
            var json = JsonSerializer.Serialize(prefs, new JsonSerializerOptions { WriteIndented = true });
            File.WriteAllText(target, json, new UTF8Encoding(false));
        }
        catch { /* Best-effort GUI preference persistence */ }
    }
}

public sealed class EngineStatusItem
{
    public string EngineKey { get; init; } = "";
    public int EnginePid { get; init; }
    public string Provider { get; init; } = "unknown";
    public string ProviderLabel => M2ActivityCenter.FormatProviderLabel(Provider);
    public string EngineState { get; init; } = "unknown";
    public string? AccessMode { get; init; }
    public string? ToolMode { get; init; }
    public string StateLabel => EngineState switch
    {
        "alive" => "运行中",
        "dead" => "已退出",
        _ => "状态未知"
    };
    public string AccessLabel => M2ActivityCenter.FormatAccessMode(AccessMode);
    public string ToolModeLabel => M2ActivityCenter.FormatToolMode(ToolMode);
    public string BirthLocal { get; init; } = "未知";
    public string Display
    {
        get
        {
            var idText = string.IsNullOrWhiteSpace(EngineKey) ? $"PID {EnginePid}" : EngineKey;
            var ctx = $"{AccessLabel} · {ToolModeLabel}";
            return $"{ProviderLabel} · {idText} · {StateLabel} · {ctx}（启动：{BirthLocal}）";
        }
    }
}

public sealed class EngineLifecycleItem
{
    public string When { get; init; } = "";
    public int EnginePid { get; init; }
    public string Provider { get; init; } = "unknown";
    public string ProviderLabel => M2ActivityCenter.FormatProviderLabel(Provider);
    public string EventType { get; init; } = "";
    public string Label => EventType == "engine.started" ? "─── 引擎启动 ───" : "─── 引擎停止 ───";
    public string Display => $"{When}  {Label}  {ProviderLabel} (PID {EnginePid})";
}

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
    public string ProviderLabel => M2ActivityCenter.FormatProviderLabel(Provider);
    internal string IdentityScope = "";
    internal long RequestSeq, ExecutionSeq;
    internal Dictionary<string,string> SummaryFields = new();
    public string ToolName { get; set; } = "—";
    public string OperationCategory => M2ActivityCenter.ClassifyTool(ToolName);
    public string Status { get; set; } = "running";
    public string? ExecutionStatus { get; set; }
    public bool Detached { get; set; }
    public int? ExitCode { get; set; }
    public long? DurationMs { get; set; }
    public DateTimeOffset StartedUtc { get; init; }
    public DateTimeOffset UpdatedUtc { get; set; }
    public long LastSeq { get; set; }
    public string TargetSummary { get; set; } = "—";
    public string ArgSummary { get; set; } = "—";
    public string ErrorSummary { get; set; } = "";
    public string? EngineKey { get; set; }
    public int EnginePid { get; init; }
    public string? AccessMode { get; set; }
    public string? ToolMode { get; set; }
    public string? ClientName { get; set; }
    public string? RpcId { get; set; }
    public string? SessionId { get; set; }
    public string? TaskId { get; set; }
    public string? InstanceId { get; set; }
    public HashSet<string> LinkedExecutionIds { get; } = new(StringComparer.Ordinal);
    public List<string> LinkedExecutionList => LinkedExecutionIds.ToList();
    public List<ActivityTimelineStep> Steps { get; } = [];

    public bool IsActive => Status is "running" or "waiting_input" || ExecutionStatus is "running" or "waiting_input";

    // M2.5: Explicit redacted audit view (执行者 → 动作 → 被执行者 → 结果/送达态)
    public string ActorDisplay
    {
        get
        {
            var client = string.IsNullOrWhiteSpace(ClientName) ? "客户端未知" : ClientName;
            var engine = EnginePid > 0 ? $"engine PID {EnginePid}" : "engine 未知";
            return $"{ProviderLabel}（{client} · {engine}）";
        }
    }
    public string TargetDisplay =>
        string.IsNullOrWhiteSpace(TargetSummary) || TargetSummary == "—"
            ? (string.IsNullOrWhiteSpace(ExecutionId) ? "—" : ExecutionId)
            : TargetSummary;
    public string DeliveryStateLabel => Status switch
    {
        "received" => "已接收",
        "running" or "waiting_input" => "执行中",
        "completed" => "本地已完成（客户端回传以对端为准）",
        "rejected" => "权限/策略拒绝",
        "interrupted" => "进程中断（结果未知，请核对磁盘）",
        "aborted" or "cancelled" => "已中止（结果未知，请核对磁盘）",
        "failed" => "执行失败",
        _ => Status
    };
    public bool HasError => !string.IsNullOrWhiteSpace(ErrorSummary);
    public bool HasExecutionId => !string.IsNullOrWhiteSpace(ExecutionId);
    public bool HasLinkedExecutions => LinkedExecutionIds.Count > 0;

    public string EffectiveStatus =>
        ExecutionStatus is "running" or "waiting_input" or "interrupted" or "failed" or "terminated"
            ? ExecutionStatus
            : Status;

    public string FailureCategory => M2ActivityCenter.ClassifyFailure(EffectiveStatus, ErrorSummary);

    public string StatusBadge => EffectiveStatus switch
    {
        "running" => Detached ? "● 后台运行中" : "● 运行中",
        "waiting_input" => "⏳ 等待输入",
        "completed" => "✓ 成功",
        "rejected" => "⊘ 工具策略拒绝",
        "failed" => FailureCategory switch
        {
            "权限拒绝" => "⊘ 权限拒绝",
            "工具策略拒绝" => "⊘ 工具策略拒绝",
            "参数错误" => "✕ 参数错误",
            _ => "✕ 执行失败"
        },
        "cancelled" => "⊘ 已取消",
        "aborted" => "◌ 进程中断",
        "terminated" => "■ 进程中断",
        "interrupted" => "◌ 进程中断",
        _ => EffectiveStatus
    };

    public string StartedLocal => StartedUtc == default ? "时间未知" : StartedUtc.ToLocalTime().ToString("MM-dd HH:mm:ss");
    public string StartedTimeOnly => StartedUtc == default ? "--:--:--" : StartedUtc.ToLocalTime().ToString("HH:mm:ss");
    public string DurationText => DurationMs is null ? "—" : DurationMs < 1000 ? $"{DurationMs} ms" : $"{DurationMs / 1000.0:0.00} s";
    public string StatusTone => EffectiveStatus switch
    {
        "completed" => "success",
        "running" => "running",
        "waiting_input" => "warning",
        "failed" or "rejected" => "danger",
        "cancelled" or "aborted" or "terminated" or "interrupted" => "warning",
        _ => "muted"
    };
    public string TimelineSummary
    {
        get
        {
            if (HasError) return TargetSummary == "—" ? ErrorSummary : $"{TargetSummary} · {ErrorSummary}";
            if (!string.IsNullOrWhiteSpace(TargetSummary) && TargetSummary != "—") return TargetSummary;
            if (!string.IsNullOrWhiteSpace(ArgSummary) && ArgSummary != "—") return ArgSummary;
            return OperationCategory;
        }
    }
    public string CardHeader => $"{ProviderLabel} · {OperationCategory}";
    public string CardTarget => TargetSummary == "—" ? (ArgSummary == "—" ? "未记录" : ArgSummary) : TargetSummary;
    public string CardMeta => $"{StartedLocal} · {DurationText} · {ToolName}";
    public string CardTechHint
    {
        get
        {
            var parts = new List<string> { $"PID {EnginePid}" };
            if (!string.IsNullOrWhiteSpace(RpcId)) parts.Add($"RPC {RpcId}");
            if (!string.IsNullOrWhiteSpace(ExecutionId)) parts.Add(ExecutionId);
            return string.Join(" · ", parts);
        }
    }
    public string ClientNameDisplay => string.IsNullOrWhiteSpace(ClientName) ? "未提供" : ClientName;
    public string AccessModeDisplay => M2ActivityCenter.FormatAccessMode(AccessMode);
    public string ToolModeDisplay => M2ActivityCenter.FormatToolMode(ToolMode);
    public string RpcIdDisplay => string.IsNullOrWhiteSpace(RpcId) ? "未提供" : RpcId;
    public string SessionIdDisplay => string.IsNullOrWhiteSpace(SessionId) ? "未提供" : SessionId;
    public string TaskIdDisplay => string.IsNullOrWhiteSpace(TaskId) ? "未提供" : TaskId;
    public string InstanceIdDisplay => string.IsNullOrWhiteSpace(InstanceId) ? "未提供" : InstanceId;
    public string ExecutionIdDisplay => string.IsNullOrWhiteSpace(ExecutionId) ? "无" : ExecutionId;
    public string LinkedExecutionsText => LinkedExecutionIds.Count == 0 ? "无" : string.Join(", ", LinkedExecutionIds);
    public string Subtitle
    {
        get
        {
            var parts = new List<string> { ProviderLabel, OperationCategory, StartedLocal, DurationText };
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
    public const int MaxEngineEvents = 50;
    private const long InitialTailBytes = 262144;

    private static readonly HashSet<string> ReadOnlyTools = new(StringComparer.Ordinal)
    {
        "read_file", "read_multiple_files", "list_directory", "get_file_info",
        "start_search", "get_more_search_results", "list_searches", "stop_search",
        "get_config", "get_usage_stats", "get_recent_tool_calls", "list_sessions", "list_processes"
    };

    private static readonly HashSet<string> FileWriteTools = new(StringComparer.Ordinal)
    {
        "write_file", "write_pdf", "edit_block", "create_directory", "move_file", "set_config_value"
    };

    private static readonly HashSet<string> TerminalTools = new(StringComparer.Ordinal)
    {
        "start_process", "read_process_output", "interact_with_process", "force_terminate", "kill_process"
    };

    private static readonly Regex PerPidEventsRegex = new(
        @"^events\.(\d+(?:_[a-f0-9]+)?)\.jsonl$",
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
    private readonly Dictionary<string, EngineStatusItem> enginesByKey = new(StringComparer.OrdinalIgnoreCase);
    private readonly HashSet<string> trackedObsDirs = new(StringComparer.OrdinalIgnoreCase);
    private string? preferencesPath;
    private string providerFilter = "全部";
    private string statusFilter = "全部";
    private string executionFilter = "";
    private string search = "";
    private bool autoRefresh = true;
    private bool isAdvancedMode;
    private bool isTimelineView = true;
    private bool isEnginePanelExpanded;
    private string statusText = "尚未读取调用观测数据";
    private ActivityRow? selectedRow;
    private int activeRequestsCount;
    private int activeExecutionsCount;
    private int successCount;
    private int failedCount;

    public ObservableCollection<ActivityRow> Rows { get; } = [];
    public ObservableCollection<EngineStatusItem> Engines { get; } = [];
    public ObservableCollection<EngineLifecycleItem> EngineEvents { get; } = [];

    public string ProviderFilter { get => providerFilter; set { providerFilter = value ?? "全部"; RefreshView(); } }
    public string StatusFilter { get => statusFilter; set { statusFilter = value ?? "全部"; RefreshView(); } }
    public string ExecutionFilter
    {
        get => executionFilter;
        set
        {
            executionFilter = value?.Trim() ?? "";
            Notify();
            Notify(nameof(HasExecutionFilter));
            Notify(nameof(ExecutionFilterLabel));
            RefreshView();
        }
    }
    public bool HasExecutionFilter => !string.IsNullOrWhiteSpace(executionFilter);
    public string ExecutionFilterLabel => HasExecutionFilter ? $"执行体联动筛选：{executionFilter}" : "";
    public string Search { get => search; set { search = value ?? ""; RefreshView(); } }
    public bool AutoRefresh { get => autoRefresh; set { autoRefresh = value; Notify(); } }
    public bool IsAdvancedMode
    {
        get => isAdvancedMode;
        set
        {
            if (isAdvancedMode == value) return;
            isAdvancedMode = value;
            Notify();
            Notify(nameof(IsSimpleMode));
            Notify(nameof(ModeLabel));
            Notify(nameof(ModeToggleText));
            if (preferencesPath is not null)
                SavePreferences();
        }
    }
    public bool IsSimpleMode => !isAdvancedMode;
    public string ModeLabel => isAdvancedMode ? "高级模式" : "简洁模式";
    public string ModeToggleText => isAdvancedMode ? "切换到简洁模式" : "切换到高级模式";
    public bool IsTimelineView
    {
        get => isTimelineView;
        set
        {
            if (isTimelineView == value) return;
            isTimelineView = value;
            Notify();
            Notify(nameof(IsCardView));
            Notify(nameof(ViewToggleText));
            if (preferencesPath is not null)
                SavePreferences();
        }
    }
    public bool IsCardView => !isTimelineView;
    public string ViewToggleText => isTimelineView ? "切换卡片视图" : "切换时间线视图";
    public bool IsEnginePanelExpanded
    {
        get => isEnginePanelExpanded;
        set
        {
            if (isEnginePanelExpanded == value) return;
            isEnginePanelExpanded = value;
            Notify();
            Notify(nameof(EngineToggleText));
        }
    }
    public string EngineToggleText => isEnginePanelExpanded ? "收起 ▲" : "展开 ▼";
    public string EngineSummaryLine
    {
        get
        {
            var alive = Engines.Count(e => e.EngineState == "alive");
            if (Engines.Count == 0 && EngineEvents.Count == 0) return "暂无活跃引擎快照";
            return $"运行中 {alive} / 共 {Engines.Count} 个引擎 · {EngineEvents.Count} 条启停记录";
        }
    }
    public bool HasEngines => Engines.Count > 0;
    public bool HasEngineEvents => EngineEvents.Count > 0;
    public string EngineEventsText => string.Join(Environment.NewLine, EngineEvents.Select(e => e.Display));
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
        $"{r.StartedLocal} [{r.ProviderLabel}] {r.ToolName} ({r.StatusBadge}) {r.DurationText} req={r.RequestId} {r.CardTarget}" +
        (string.IsNullOrWhiteSpace(r.ErrorSummary) ? "" : $" err={r.ErrorSummary}")));

    private void SavePreferences()
    {
        if (preferencesPath is null) return;
        GuiUserPreferences.Save(new GuiUserPreferences
        {
            ActivityAdvancedMode = isAdvancedMode,
            ActivityTimelineView = isTimelineView
        }, preferencesPath);
    }

    public void BindPreferences(string? path = null)
    {
        preferencesPath = string.IsNullOrWhiteSpace(path) ? GuiUserPreferences.DefaultPath : path;
        var prefs = GuiUserPreferences.Load(preferencesPath);
        isAdvancedMode = prefs.ActivityAdvancedMode;
        isTimelineView = prefs.ActivityTimelineView;
        Notify(nameof(IsAdvancedMode));
        Notify(nameof(IsSimpleMode));
        Notify(nameof(ModeLabel));
        Notify(nameof(ModeToggleText));
        Notify(nameof(IsTimelineView));
        Notify(nameof(IsCardView));
        Notify(nameof(ViewToggleText));
    }

    public void FilterByExecution(string? execId) => ExecutionFilter = execId ?? "";
    public void ClearExecutionFilter() => ExecutionFilter = "";

    public static string FormatProviderLabel(string? provider) => provider switch
    {
        "openai" => "ChatGPT",
        "gemini" => "Gemini",
        "claude" => "Claude",
        "local-dev" => "本地开发",
        "stdio" => "本地 stdio",
        null or "" => "unknown",
        _ => provider
    };

    public static string FormatAccessMode(string? accessMode) => accessMode?.ToLowerInvariant() switch
    {
        "restricted" => "Restricted（受限目录）",
        "full" => "Full（本地全盘）",
        _ => "未提供"
    };

    public static string FormatToolMode(string? toolMode) => toolMode?.ToLowerInvariant() switch
    {
        "files" => "14 文件工具",
        "terminal" => "21 文件+终端工具",
        _ => "未提供"
    };

    public static string ClassifyTool(string? toolName)
    {
        if (string.IsNullOrWhiteSpace(toolName)) return "系统";
        if (ReadOnlyTools.Contains(toolName)) return "只读";
        if (FileWriteTools.Contains(toolName)) return "改文件";
        if (TerminalTools.Contains(toolName)) return "终端";
        return "系统";
    }

    public static string ClassifyFailure(string? effectiveStatus, string? errorSummary)
    {
        if (effectiveStatus == "completed") return "成功";
        if (effectiveStatus is "running" or "waiting_input") return "运行中";
        if (effectiveStatus == "cancelled") return "已取消";
        if (effectiveStatus is "interrupted" or "aborted" or "terminated") return "进程中断";
        if (effectiveStatus == "rejected") return "工具策略拒绝";
        var err = errorSummary ?? "";
        if (err.Contains("disabled by the Local DC profile", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("TOOL_NOT_ALLOWED", StringComparison.OrdinalIgnoreCase))
            return "工具策略拒绝";
        if (err.Contains("allowed", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("outside", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("permission", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("access denied", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("unauthorized", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("sandbox", StringComparison.OrdinalIgnoreCase))
            return "权限拒绝";
        if (err.Contains("invalid", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("zod", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("schema", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("required", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("expected", StringComparison.OrdinalIgnoreCase) ||
            err.Contains("argument", StringComparison.OrdinalIgnoreCase))
            return "参数错误";
        return "执行失败";
    }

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
        enginesByKey.Clear();
        Engines.Clear();
        EngineEvents.Clear();
        trackedObsDirs.Clear();
        executionFilter = "";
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
        => TryReadDirectIncremental(new[] { observabilityDir });

    public bool TryReadDirectIncremental(IEnumerable<string> observabilityDirs)
    {
        var validDirs = new List<string>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (observabilityDirs is not null)
        {
            foreach (var d in observabilityDirs)
            {
                if (string.IsNullOrWhiteSpace(d) || !Directory.Exists(d) || IsReparsePoint(d))
                    continue;
                if (seen.Add(d)) validDirs.Add(d);
            }
        }
        if (validDirs.Count == 0)
            return false;

        // Only reset incremental offsets when switching to a completely disjoint workspace directory set.
        // Dynamically adding a newly created provider directory (e.g., Gemini starting after ChatGPT)
        // preserves existing file offsets so historical events are never re-read.
        if (trackedObsDirs.Count > 0 && !validDirs.Any(d => trackedObsDirs.Contains(d)))
        {
            fileOffsets.Clear();
            trackedObsDirs.Clear();
        }
        trackedObsDirs.Clear();
        foreach (var d in validDirs) trackedObsDirs.Add(d);

        // Discover per-PID/key event files (events.<key>.jsonl + archive events.<key>.1.jsonl) plus legacy events.jsonl across all verified dirs
        var pairs = new List<(string Current, string Archive)>();
        foreach (var observabilityDir in validDirs)
        {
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
        }

        var activePaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var (eventsFile, archiveFile) in pairs)
        {
            activePaths.Add(eventsFile);
            try
            {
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
            catch (IOException)
            {
                // Concurrent log rotation, rename, or deletion on one file must not disrupt other files or the WPF UI.
            }
            catch (UnauthorizedAccessException)
            {
                // Transient sharing/ACL lock on one file; retry on next tick without affecting other providers.
            }
        }

        // Prune offsets for deleted event files
        if (fileOffsets.Count > activePaths.Count)
        {
            foreach (var stale in fileOffsets.Keys.Where(k => !activePaths.Contains(k)).ToList())
                fileOffsets.Remove(stale);
        }

        // Reconcile all per-engine active snapshots (active.<key>.json + legacy active.json) across all verified dirs
        var snapshotFiles = new List<string>();
        foreach (var observabilityDir in validDirs)
        {
            try
            {
                snapshotFiles.AddRange(Directory.GetFiles(observabilityDir, "active.*.json"));
            }
            catch { }
            var legacyActive = Path.Combine(observabilityDir, "active.json");
            if (File.Exists(legacyActive)) snapshotFiles.Add(legacyActive);
        }

        foreach (var af in snapshotFiles)
        {
            if (IsReparsePoint(af)) continue;
            try
            {
                using var afs = new FileStream(af, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
                using var doc = JsonDocument.Parse(afs);
                var root = doc.RootElement;
                var pid = root.TryGetProperty("engine_pid", out var p) && p.ValueKind == JsonValueKind.Number && p.TryGetInt32(out var pidVal) ? pidVal : 0;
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


        var eventType = Str(ev, "event_type") ?? "";
        var ts = ParseTime(Str(ev, "timestamp"));
        var provider = Str(ev, "provider") ?? "unknown";
        var enginePid = ev.TryGetProperty("engine_pid", out var ep) && ep.ValueKind == JsonValueKind.Number && ep.TryGetInt32(out var epv) ? epv : 0;

        var scope = JsonSerializer.Serialize(new object?[] { Str(ev,"instance_id"), provider, Str(ev,"engine_key"), enginePid }) + "/";
        if (!string.IsNullOrWhiteSpace(eventId) && !TrackSeenEvent(scope + eventId)) return;
        if (eventType.StartsWith("engine.", StringComparison.Ordinal))
        {
            if (eventType is "engine.started" or "engine.stopping")
            {
                EngineEvents.Insert(0, new EngineLifecycleItem
                {
                    When = ts == default ? "时间未知" : ts.ToLocalTime().ToString("MM-dd HH:mm:ss"),
                    EnginePid = enginePid,
                    Provider = provider,
                    EventType = eventType
                });
                while (EngineEvents.Count > MaxEngineEvents)
                    EngineEvents.RemoveAt(EngineEvents.Count - 1);
                Notify(nameof(HasEngineEvents));
                Notify(nameof(EngineEventsText));
            }
            return;
        }

        eventsChanged = true;
        var reqId = Str(ev, "request_id");
        var execId = Str(ev, "execution_id");
        if (string.IsNullOrWhiteSpace(reqId) && string.IsNullOrWhiteSpace(execId)) return;
        var execKey = scope + "exec/" + execId;
        var key = !string.IsNullOrWhiteSpace(reqId) ? scope + "req/" + reqId :
            executionToRequest.GetValueOrDefault(execKey, execKey);
        ActivityRow? orphan = null;
        if (key != execKey && !string.IsNullOrWhiteSpace(execId) && byRequest.Remove(execKey, out orphan))
        {
            insertionOrder.Remove(execKey);
            executionToRequest.Remove(execKey);
        }
        var seq = ev.TryGetProperty("seq", out var s) && s.ValueKind == JsonValueKind.Number && s.TryGetInt64(out var seqVal) ? seqVal : 0;
        var status = Str(ev, "status") ?? "running";
        var tool = Str(ev, "tool_name") ?? "—";
        var rpcId = ExtractScalar(ev, "rpc_id");
        var sessionId = Str(ev, "session_id");
        var taskId = Str(ev, "task_id");
        var instanceId = Str(ev, "instance_id");
        var engineKey = Str(ev, "engine_key");
        var accessMode = Str(ev, "access_mode");
        var toolMode = Str(ev, "tool_mode");

        if (!byRequest.TryGetValue(key, out var row))
        {
            row = new ActivityRow
            {
                Key = key, IdentityScope = scope,
                RequestId = reqId ?? execId ?? "—",
                Provider = provider,
                ToolName = tool,
                Status = status,
                StartedUtc = ts,
                UpdatedUtc = ts,
                LastSeq = seq,
                EngineKey = engineKey,
                EnginePid = enginePid,
                AccessMode = accessMode,
                ToolMode = toolMode,
                ClientName = Str(ev, "client_name"),
                RpcId = rpcId,
                SessionId = sessionId,
                TaskId = taskId,
                InstanceId = instanceId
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
                        executionToRequest.Remove(removedRow.IdentityScope + "exec/" + linked);
                }
            }
        }

        if (orphan != null)
        {
            if (orphan.ExecutionSeq >= row.ExecutionSeq)
            {
                row.ExecutionSeq = orphan.ExecutionSeq;
                row.ExecutionStatus = orphan.ExecutionStatus;
                row.ExitCode = orphan.ExitCode;
                row.ExecutionKind = orphan.ExecutionKind;
            }
            row.Detached |= orphan.Detached;
            if (!row.HasError) row.ErrorSummary = orphan.ErrorSummary;
            foreach (var pair in orphan.SummaryFields) row.SummaryFields.TryAdd(pair.Key,pair.Value);
            foreach (var step in orphan.Steps.Take(MaxStepsPerRow-row.Steps.Count)) row.Steps.Add(step);
            if (orphan.UpdatedUtc > row.UpdatedUtc) row.UpdatedUtc = orphan.UpdatedUtc;
        }
        if (row.ToolName == "—") row.ToolName = tool;
        if (ts > row.UpdatedUtc) row.UpdatedUtc = ts;
        if (seq > row.LastSeq) row.LastSeq = seq;
        if (string.IsNullOrWhiteSpace(row.EngineKey) && !string.IsNullOrWhiteSpace(engineKey)) row.EngineKey = engineKey;
        if (string.IsNullOrWhiteSpace(row.AccessMode) && !string.IsNullOrWhiteSpace(accessMode)) row.AccessMode = accessMode;
        if (string.IsNullOrWhiteSpace(row.ToolMode) && !string.IsNullOrWhiteSpace(toolMode)) row.ToolMode = toolMode;
        if (string.IsNullOrWhiteSpace(row.RpcId) && !string.IsNullOrWhiteSpace(rpcId)) row.RpcId = rpcId;
        if (string.IsNullOrWhiteSpace(row.SessionId) && !string.IsNullOrWhiteSpace(sessionId)) row.SessionId = sessionId;
        if (string.IsNullOrWhiteSpace(row.TaskId) && !string.IsNullOrWhiteSpace(taskId)) row.TaskId = taskId;
        if (string.IsNullOrWhiteSpace(row.InstanceId) && !string.IsNullOrWhiteSpace(instanceId)) row.InstanceId = instanceId;
        if (string.IsNullOrWhiteSpace(row.ClientName))
        {
            var cn = Str(ev, "client_name");
            if (!string.IsNullOrWhiteSpace(cn)) row.ClientName = cn;
        }
        if (!string.IsNullOrWhiteSpace(execId))
        {
            row.ExecutionId = execId;
            if (row.LinkedExecutionIds.Count < MaxLinkedExecutionsPerRow)
                row.LinkedExecutionIds.Add(execId);
            if (key != execKey) TrackExecutionMapping(execKey, key);
        }
        var execKind = Str(ev, "execution_kind");
        if (!string.IsNullOrWhiteSpace(execKind)) row.ExecutionKind = execKind;

        if (ev.TryGetProperty("detached", out var det) && det.ValueKind == JsonValueKind.True)
            row.Detached = true;
        if (ev.TryGetProperty("exit_code", out var ec) && ec.ValueKind == JsonValueKind.Number && ec.TryGetInt32(out var ecVal))
            row.ExitCode = ecVal;
        if (ev.TryGetProperty("duration_ms", out var dur) && dur.ValueKind == JsonValueKind.Number && dur.TryGetInt64(out var durVal))
            row.DurationMs = durVal;

        if (ev.TryGetProperty("arg_summary", out var argSum) && argSum.ValueKind == JsonValueKind.Object)
        {
            foreach (var prop in argSum.EnumerateObject())
            {
                if (prop.Name is not ("target" or "source" or "destination" or "executable" or "shell" or "pid" or "file_count" or "search_type" or "pattern_len" or "has_file_pattern" or "timeout_ms" or "mode" or "offset" or "length" or "expected_replacements" or "is_url")) continue;
                if (prop.Value.ValueKind is JsonValueKind.Object or JsonValueKind.Array or JsonValueKind.Null) continue;
                var value = RedactText(prop.Value.ToString());
                if (!string.IsNullOrWhiteSpace(value)) row.SummaryFields.TryAdd(prop.Name,value);
            }
        }
        if (row.SummaryFields.Count > 0)
        {
            var fields = row.SummaryFields;
            row.ArgSummary = string.Join(", ", fields.Select(p => $"{p.Key}={p.Value}"));
            row.TargetSummary = fields.ContainsKey("source") || fields.ContainsKey("destination")
                ? fields.GetValueOrDefault("source","未记录") + " → " + fields.GetValueOrDefault("destination","未记录")
                : fields.GetValueOrDefault("target") ?? fields.GetValueOrDefault("executable") ??
                    (fields.TryGetValue("file_count",out var count) ? count + " 个文件" : "—");
        }

        var err = Str(ev, "error_summary");
        if (!string.IsNullOrWhiteSpace(err))
            row.ErrorSummary = RedactText(err);

        if (eventType.StartsWith("execution.", StringComparison.Ordinal))
        {
            if (seq >= row.ExecutionSeq) { row.ExecutionStatus = status; row.ExecutionSeq = seq; }
        }
        else
        {
            if (seq >= row.RequestSeq) { row.Status = status; row.RequestSeq = seq; }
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
        var pid = active.TryGetProperty("engine_pid", out var p) && p.ValueKind == JsonValueKind.Number && p.TryGetInt32(out var pidVal) ? pidVal : 0;
        var engineKey = Str(active, "engine_key") ?? Str(active, "engineKey");
        var mapKey = !string.IsNullOrWhiteSpace(engineKey) ? engineKey : (pid > 0 ? pid.ToString() : "");
        if (!string.IsNullOrWhiteSpace(mapKey))
        {
            var provider = Str(active, "provider") ?? "unknown";
            var birth = ParseTime(Str(active, "engine_birth_utc"));
            enginesByKey[mapKey] = new EngineStatusItem
            {
                EngineKey = mapKey,
                EnginePid = pid,
                Provider = provider,
                EngineState = engineState,
                AccessMode = Str(active, "access_mode"),
                ToolMode = Str(active, "tool_mode"),
                BirthLocal = birth == default ? "未提供" : birth.ToLocalTime().ToString("MM-dd HH:mm:ss")
            };
        }
        if (engineState == "dead" && pid > 0)
        {
            foreach (var row in byRequest.Values)
            {
                var sameEngine = !string.IsNullOrWhiteSpace(engineKey) && !string.IsNullOrWhiteSpace(row.EngineKey)
                    ? string.Equals(row.EngineKey, engineKey, StringComparison.OrdinalIgnoreCase)
                    : row.EnginePid == pid;
                if (sameEngine)
                {
                    if (row.IsActive) eventsChanged = true;
                    if (row.Status is "running" or "waiting_input") row.Status = "interrupted";
                    if (row.ExecutionStatus is "running" or "waiting_input") row.ExecutionStatus = "interrupted";
                }
            }
        }
    }

    private bool eventsChanged = true;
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

        if (eventsChanged || !Rows.SequenceEqual(filtered))
        {
            Rows.Clear();
            foreach (var r in filtered) Rows.Add(r);
            eventsChanged = false;
        }

        Engines.Clear();
        foreach (var eng in enginesByKey.Values.OrderByDescending(e => e.EngineState == "alive").ThenBy(e => e.EnginePid).ThenBy(e => e.EngineKey))
            Engines.Add(eng);

        if (selectedKey is not null)
            SelectedRow = Rows.FirstOrDefault(r => r.Key == selectedKey);

        Notify(nameof(Rows));
        Notify(nameof(Engines));
        Notify(nameof(HasEngines));
        Notify(nameof(EngineSummaryLine));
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
        if (HasExecutionFilter)
        {
            var linked = r.LinkedExecutionIds.Contains(executionFilter) ||
                         string.Equals(r.ExecutionId, executionFilter, StringComparison.Ordinal);
            if (!linked) return false;
        }
        var q = Search.Trim();
        if (q.Length > 0)
        {
            var hay = $"{r.ToolName} {r.OperationCategory} {r.TargetSummary} {r.ProviderLabel} {r.RequestId} {r.RpcId} {r.ExecutionId} {r.ArgSummary} {r.ErrorSummary}";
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
        if (ev.TryGetProperty("duration_ms", out var d) && d.ValueKind == JsonValueKind.Number && d.TryGetInt64(out var dm))
            parts.Add(dm < 1000 ? $"{dm} ms" : $"{dm / 1000.0:0.00} s");
        if (ev.TryGetProperty("exit_code", out var ec) && ec.ValueKind == JsonValueKind.Number && ec.TryGetInt32(out var code))
            parts.Add($"exit={code}");
        var err = Str(ev, "error_summary");
        if (!string.IsNullOrWhiteSpace(err))
            parts.Add(RedactText(err));
        return string.Join(" · ", parts);
    }

    private static string? ExtractScalar(JsonElement obj, string name)
    {
        if (!obj.TryGetProperty(name, out var v)) return null;
        return v.ValueKind switch
        {
            JsonValueKind.String => v.GetString(),
            JsonValueKind.Number => v.GetRawText(),
            _ => null
        };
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

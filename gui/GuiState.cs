using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Text.Json;

namespace LocalDC.Gui;

public sealed record ToolEntry(string Name, string Category, string Status);

public sealed class GuiState : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;
    public void Notify([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));

    public JsonElement Snapshot { get; private set; }
    private JsonElement? inspection;
    private string inspectedKey = "";
    private string? lastInspectionError;
    private bool busy;
    private bool probing;
    private string message = "正在读取实例…";
    private string filter = "";
    private string category = "全部";
    private string activityPath = "尚未读取";
    private string tunnelPath = "尚未读取";
    private List<ToolEntry> allTools = [];

    public static string? Value(JsonElement j, params string[] path)
    {
        foreach (var p in path)
            if (j.ValueKind != JsonValueKind.Object || !j.TryGetProperty(p, out j)) return null;
        return j.ValueKind is JsonValueKind.Null or JsonValueKind.Undefined ? null : j.ToString();
    }
    public string? Get(params string[] path) => Value(Snapshot, path);
    private string? Probe(params string[] path) => inspection.HasValue ? Value(inspection.Value, path) : null;
    private long inspectionGeneration;
    private string CurrentIdentity => $"{Get("instance","key")}:{Get("instance","transport")}:{Get("actual","state")}:{Get("actual","pid")}:{Get("actual","birth")}:{Get("actual","mode")}:{Get("fileAccess","actual","mode")}";
    public bool Fresh { get; private set; }

    private string CurrentKey => $"{CurrentIdentity}:{inspectionGeneration}";

    public void Apply(JsonElement data)
    {
        var previousIdentity = CurrentIdentity;
        Snapshot = data.Clone();
        Fresh = true;
        if (previousIdentity != CurrentIdentity)
        {
            inspectionGeneration++;
            ClearInspection();
        }
        else Notify("");
    }

    public void Invalidate()
    {
        if (!Fresh) return;
        Fresh = false;
        inspectionGeneration++;
        ClearInspection();
    }
    public bool Busy { get => busy; set { busy = value; Notify(""); } }
    public bool Probing { get => probing; set { probing = value; Notify(""); } }
    public string Message { get => message; set { message = value; Notify(); } }
    public bool CanOperate => Fresh && !Busy && Get("instance","key") is not null;
    public bool CanStart => Get("actual","state") == "stopped" && (Get("instance","transport") != "openai" || Get("installation","chatgpt","initialized") != "False");
    public bool CanStop => Get("actual","state") == "running";
    public bool CanManageHosted => Fresh && !Busy && Get("instance","transport") == "openai";
    public string ProxyStatus => Get("instance","transport") != "openai"
        ? "当前为 local-dev，本实例不使用托管代理配置。"
        : $"已保存代理目标：{Get("configuration","proxy") ?? "自动选择"}。运行中的实际代理无法从当前协议直接读取。";
    public string ChatGptTargetSummary =>
        $"当前目标：{(Get("configuration","target","mode") == "terminal" ? "完整终端模式 (21 项)" : "文件模式 (14 项)")}  ·  " +
        $"权限：{PermissionHeadline}\n" +
        $"当前授权根目录：{Get("fileAccess","target","allowedRoot") ?? "未配置"}";
    public string CredentialStatus => Get("instance","transport") != "openai"
        ? "当前实例不使用托管隧道凭据。"
        : $"当前 Tunnel ID：{Get("configuration","tunnelId") ?? "未配置"}\n" +
          $"Runtime Key：{(TransportValue("credentials","configured") == "True" ? "已配置（Windows DPAPI 加密保存，密钥不可查看）" : "未配置（可在下方输入并加密保存）")}";
    public bool FullAvailable => Get("instance","transport") == "openai";
    public string FullNotice => FullAvailable
        ? "Full 允许跨本机盘符访问，仍受 Windows ACL 限制。"
        : "本地开发实例禁止 Full。";
    public string InstanceLabel => $"实例：{Get("instance","id") ?? "未知"} · {Get("instance","transport") ?? "未知"}";
    public string ActualState => !Fresh ? "未知 / 状态过期" : Get("actual","state") switch
    {
        "running" => "运行中", "starting" => "启动中",
        "stopped" => "已停止", "unsafe" => "状态异常", _ => "未知"
    };
    public string ServiceSummary =>
        Get("actual","state") == "running"
            ? $"版本 {Get("actual","version") ?? "—"} · 已运行 {Uptime}"
            : Get("actual","state") == "starting" ? "正在等待服务就绪"
            : Get("actual","state") == "stopped" ? "等待启动"
            : Get("actual","state") == "unsafe" ? "实例状态异常，需要人工检查" : "状态尚未确认";
    public string ToolCountLabel => InspectionStatus == "catalog-only"
        ? "本地引擎工具清单" : "可用工具 · 实际 / 预期";
    public string ToolCountHeadline => InspectionStatus == "catalog-only"
        ? $"{ActualToolCount} 项"
        : ProbeFresh ? $"{ActualToolCount}/{ExpectedToolCount}"
        : $"—/{ExpectedToolCount}";
    public string ToolStatusShort => InspectionStatus switch
    {
        "ok" => $"{(Get("actual","mode") == "terminal" ? "完整终端模式" : "文件模式")} · {(Get("instance","transport") == "openai" ? "远程清单一致" : "清单一致")}",
        "catalog-only" => $"本地引擎清单 {ActualToolCount} 项 · 远程清单未验证",
        "mismatch" => "检测到工具差异，请查看工具管理",
        "failed" => "检测失败，请重新检测",
        "stale" => "结果过期，等待重新检测",
        _ => Get("actual","state") == "running" ? "正在等待实际工具发现" : "服务未运行，工具未检测"
    };
    public string PermissionHeadline => (Get("fileAccess","actual","mode") ??
        Get("fileAccess","target","mode")) switch
    {
        "restricted" => "Restricted",
        "full" => "Full",
        _ => "未知"
    };
    public bool HasSafetyNotice => Get("actual","state") == "unsafe" ||
        Get("fileAccess","restartRequired") == "True";
    public string SafetyNotice => Get("actual","state") == "unsafe"
        ? "实例进程归属异常：停止自动处理，请核验实际服务。"
        : Get("fileAccess","restartRequired") == "True"
        ? "目标文件权限尚未生效，必须重启后核验实际配置。"
        : "";
    public string PermissionSubtitle => Get("fileAccess","actual","mode") is null
        ? "目标配置 · 尚未生效" : "当前生效的文件访问权限";
    public string ConnectionSummary =>
        $"本地引擎：{(Get("actual","state") == "running" && Get("readiness","local") == "True" ? "正常" : "未就绪")}  ·  " +
        $"MCP：{(InspectionStatus == "ok" ? (Get("instance","transport") == "openai" ? "远程清单一致" : "正常") : InspectionStatus == "catalog-only" ? "本地清单已发现 / 远程未验证" : InspectionStatus == "mismatch" ? "工具不一致" : InspectionStatus == "failed" ? "检测失败" : "未验证")}\n" +
        $"远程客户端：{RemoteClientDescription}";
    public string ActualDetails =>
        $"版本：{Get("actual","version") ?? "—"}  工具模式：{Get("actual","mode") ?? "—"}\n" +
        $"进程 PID：{Get("actual","pid") ?? "—"}  启动：{StartedAt}  已运行：{Uptime}\n" +
        $"实际文件权限：{Get("fileAccess","actual","mode") ?? "未知 / 未运行"}\n" +
        $"实际授权根：{Get("fileAccess","actual","allowedRoot") ?? "—"}";
    private DateTime? BirthDate =>
        long.TryParse(Get("actual","birth"), out var ticks) && ticks > DateTime.MinValue.Ticks &&
        ticks < DateTime.MaxValue.Ticks ? new DateTime(ticks, DateTimeKind.Utc) : null;
    public string StartedAt => BirthDate?.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss") ?? "—";
    public string Uptime => BirthDate is { } date && date < DateTime.UtcNow
        ? (DateTime.UtcNow - date).ToString(@"d\.hh\:mm\:ss") : "—";
    public string TargetDetails =>
        $"版本：{Get("configuration","target","version") ?? "—"}  工具模式：{Get("configuration","target","mode") ?? "—"}\n" +
        $"回滚：{Get("configuration","rollback","version") ?? "—"} · {Get("configuration","rollback","mode") ?? "—"}\n" +
        $"目标文件权限：{Get("fileAccess","target","mode") ?? "—"}\n" +
        $"目标授权根：{Get("fileAccess","target","allowedRoot") ?? "—"}";
    public string RestartNotice => Get("fileAccess","restartRequired") == "True"
        ? "配置尚未生效，需要重启。" : CanStart ? "下次启动使用目标配置。" : "";
    public string ConnectionDetails =>
        $"本地就绪：{(Get("readiness","local") == "True" ? "是" : "否 / 未确认")} · " +
        $"远程调用：{RemoteClientDescription}";
    public string TaskDetails => $"最近任务：{Get("task","operation") ?? "—"} · {Get("task","state") ?? "—"}";
    public string ObservedTime => DateTimeOffset.TryParse(Get("observedUtc"), out var time)
        ? time.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss") : "—";

    private string? TransportValue(params string[] path)
    {
        if (Snapshot.ValueKind != JsonValueKind.Object ||
            !Snapshot.TryGetProperty("transports", out var t) ||
            t.ValueKind != JsonValueKind.Array || t.GetArrayLength() == 0) return null;
        return Value(t[0], path);
    }
    public string TransportDetails =>
        $"类型：{TransportValue("id") ?? "未知"} / {TransportValue("type") ?? "未知"}\n" +
        $"连接：{TransportValue("connection") ?? "未观察"}\n" +
        $"支持能力：{string.Join("、", TransportCapabilities)}";
    private IEnumerable<string> TransportCapabilities =>
        Snapshot.ValueKind == JsonValueKind.Object &&
        Snapshot.TryGetProperty("transports", out var transports) &&
        transports.ValueKind == JsonValueKind.Array && transports.GetArrayLength() > 0 &&
        transports[0].TryGetProperty("capabilities", out var caps) &&
        caps.ValueKind == JsonValueKind.Array
            ? caps.EnumerateArray().Select(x => x.GetString() ?? "").ToArray() : [];
    public string HealthDetails =>
        $"healthz：{Probe("http","healthz") ?? TransportValue("health","Health") ?? "未检测"}  " +
        $"readyz：{Probe("http","readyz") ?? TransportValue("health","Ready") ?? "未检测"}\n" +
        $"MCP HTTP：{Probe("http","mcp") ?? TransportValue("health","McpHttp") ?? "未检测"}  " +
        $"MCP 状态：{Probe("control","mcpState") ?? TransportValue("health","McpState") ?? "未知"}\n" +
        $"控制平面：{Probe("control","status") ?? TransportValue("health","ControlStatus") ?? "不适用"} / " +
        $"{Probe("control","state") ?? TransportValue("health","Control") ?? "不适用"}\n" +
        $"连续轮询失败：{Probe("control","pollFailures") ?? TransportValue("health","PollFailures") ?? "未观测"}";
    public string RemoteClientDescription =>
        ProbeFresh && Probe("layers","client") == "observed"
            ? "检测到当前实例工具调用记录（客户端身份未验证）"
            : "未验证（需官方客户端证据）";
    public string LayerDetails
    {
        get
        {
            var first = Get("actual","state") == "running" && Get("readiness","local") == "True" ? "正常"
                : Get("actual","state") == "unsafe" ? "异常" : "未就绪";
            var second = InspectionStatus == "ok"
                ? (Get("instance","transport") == "openai" ? "远程工具清单一致" : "正常")
                : InspectionStatus == "catalog-only" ? "本地引擎清单已发现（远程清单未验证）"
                : InspectionStatus == "mismatch" ? "工具不一致"
                : InspectionStatus == "failed" ? "检测失败" : "未验证";
            var third = Get("instance","transport") == "local-dev"
                ? "不适用（本地代理）"
                : ProbeFresh ? (Probe("layers","transport") == "ready" ? "控制平面正常" : "控制平面未就绪")
                : Get("actual","state") == "running" &&
                  TransportValue("health","ControlStatus") == "ok" &&
                  TransportValue("health","Control") == "polling" ? "控制平面正常（管理状态）"
                : "未验证";
            return $"L1 本地引擎：{first}\nL2 MCP 协议：{second}\n" +
                   $"L3 公网传输：{third}\nL4 远程客户端：{RemoteClientDescription}";
        }
    }
    public string LogDetails => $"运行日志：{tunnelPath}\n操作记录：{activityPath}";
    public void ApplyLogLocations(JsonElement data)
    {
        activityPath = Value(data, "activityPath") ?? "未知";
        tunnelPath = Value(data, "tunnelPath") ?? "未知";
        Notify("");
    }
    public string Endpoint => Probe("endpoint") ?? "未检测 / 当前无可复制的本地 MCP 地址";
    public bool HasEndpoint => Fresh && InspectionStatus is ("ok" or "mismatch") &&
                               Probe("endpoint")?.StartsWith("http://127.0.0.1:", StringComparison.Ordinal) == true;
    public string InspectionStatus =>
        !Fresh ? "stale" :
        inspectedKey.Length == 0 ? "unverified" :
        inspectedKey != CurrentKey ? "stale" :
        lastInspectionError is not null && inspection is null ? "failed" :
        Probe("status") switch
        {
            "ok" => "ok", "mismatch" => "mismatch", "catalog-only" => "catalog-only",
            "unavailable" => "failed", _ => "unverified"
        };
    public bool ProbeFresh => InspectionStatus is "ok" or "mismatch" or "catalog-only";
    public string ExpectedToolCount =>
        ProbeFresh ? Probe("counts","expected") ?? "—" : Get("readiness","expectedTools") ?? "—";
    public string ActualToolCount => ProbeFresh ? Probe("counts","actual") ?? "—" : "未检测";
    public string ToolDiff =>
        InspectionStatus == "catalog-only" ? "远程工具清单未提供，未进行差异比较"
        : ProbeFresh ? $"缺失 {ProbeArray("missing").Length} 项 · 额外 {ProbeArray("extra").Length} 项" : "未验证差异";
    public string ToolSummary => InspectionStatus switch
    {
        "ok" => Get("instance","transport") == "openai" ? "远程工具名称与数量一致" : "工具名称与数量一致",
        "catalog-only" => "本地引擎工具清单已发现；Tunnel 未提供完整远程清单",
        "mismatch" => "工具集合存在差异",
        "failed" => $"工具发现失败：{lastInspectionError ?? Probe("error") ?? "未知"}",
        "stale" => "检测结果已过期，请重新检测",
        _ => Probing ? "正在通过 MCP 查询工具…" : "尚未进行实际 MCP 工具发现"
    };
    public string ToolCheckedAt => ProbeFresh
        ? (DateTimeOffset.TryParse(Probe("checkedUtc"), out var t)
            ? t.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss") : "未知") : "未检测";
    public string ToolDescription => InspectionStatus == "catalog-only"
        ? $"本地引擎 {ActualToolCount} 项 · Tunnel 远程快照未提供"
        : $"预期 {ExpectedToolCount} · 实际 {ActualToolCount} · {ToolDiff}";
    private string[] ProbeArray(string name)
    {
        if (!inspection.HasValue || !inspection.Value.TryGetProperty(name, out var a) ||
            a.ValueKind != JsonValueKind.Array) return [];
        return a.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String)
            .Select(x => x.GetString() ?? "").ToArray();
    }
    public ObservableCollection<ToolEntry> Tools { get; } = new();
    public string ToolSearch { get => filter; set { filter = value ?? ""; UpdateTools(); } }
    public string ToolCategory { get => category; set { category = value ?? "全部"; UpdateTools(); } }
    private void UpdateTools()
    {
        Tools.Clear();
        foreach (var entry in allTools)
        {
            if (!string.IsNullOrWhiteSpace(filter) &&
                !entry.Name.Contains(filter.Trim(), StringComparison.OrdinalIgnoreCase)) continue;
            if (category != "全部" && category != entry.Category &&
                !(category == "异常" && entry.Status != "正常")) continue;
            Tools.Add(entry);
        }
        Notify(nameof(Tools));
    }
    public void ClearInspection()
    {
        inspection = null; inspectedKey = ""; lastInspectionError = null;
        allTools.Clear(); UpdateTools(); Notify("");
    }
    public bool ApplyInspection(JsonElement data, string originalKey)
    {
        if (!Fresh || CurrentKey != originalKey) return false;
        inspection = data.Clone(); inspectedKey = originalKey;
        lastInspectionError = Probe("error");
        var fileNames = ProbeArray("fileCatalog").ToHashSet(StringComparer.Ordinal);
        var actualNames = ProbeArray("actual");
        var missingNames = ProbeArray("missing");
        var extraNames = ProbeArray("extra").ToHashSet(StringComparer.Ordinal);
        allTools = actualNames.Select(x => new ToolEntry(x, fileNames.Contains(x) ? "文件工具" : "终端工具",
            extraNames.Contains(x) ? "额外" : "正常"))
            .Concat(missingNames.Select(x => new ToolEntry(x, fileNames.Contains(x) ? "文件工具" : "终端工具", "缺失")))
            .OrderBy(x => x.Category).ThenBy(x => x.Name, StringComparer.Ordinal).ToList();
        UpdateTools();
        Notify("");
        return true;
    }
    public string InspectionKey => CurrentKey;
    public void FailInspection(string error, string originalKey)
    {
        if (!Fresh || CurrentKey != originalKey) return;
        lastInspectionError = error;
        inspection = null; inspectedKey = originalKey;
        allTools.Clear(); UpdateTools(); Notify("");
    }
    public string DiagnosticsAdvice =>
        Get("actual","state") == "unsafe" ? "实例进程归属异常：停止自动处理，请通过 TUI 核对。" :
        Get("actual","state") == "stopped" ? "实例未运行：可在概览中确认启动后重新诊断。" :
        !Fresh ? "状态过期：重新读取管理状态后再诊断。" :
        InspectionStatus == "mismatch" ? "MCP 工具名称不一致：核查当前运行模式与工具清单。" :
        InspectionStatus == "failed" ? "MCP 发现失败：确认本地端口与服务就绪，再手动重试。" :
        InspectionStatus == "catalog-only" ? "已从同版本本地引擎取得真实工具清单；Tunnel 快照不完整，远程工具发现仍未验证。" :
        InspectionStatus == "ok" ? (Get("instance","transport") == "openai" ? "本地引擎与远程 MCP 工具清单一致；远程客户端身份仍需独立验证。" : "本地引擎与 MCP 发现通过；远程客户端仍需实际验证。") :
        "尚未完成 MCP 协议诊断。";

    // M1: Gemini unified dual-channel state bindings (read from Snapshot.gemini)
    public bool GeminiAvailable => Fresh && Get("gemini", "available") == "True" && (Get("gemini","state") == "running" || Get("gemini","dependenciesPresent") != "False");
    public string GeminiActualState => !Fresh ? "未知" : Get("gemini", "state") switch
    {
        "running" => "运行中",
        "starting" => "启动中",
        "stopped" => "已停止",
        "unsafe" => "状态异常",
        _ => "未就绪"
    };
    public bool GeminiCanOperate => Fresh && !Busy && GeminiAvailable;
    public bool GeminiCanStart => GeminiCanOperate && Get("gemini", "state") == "stopped";
    public bool GeminiCanStop => GeminiCanOperate && Get("gemini", "state") == "running";
    public bool CanStartAny => (CanOperate && CanStart) || GeminiCanStart || ClaudeCanStart;
    public bool CanStopAny => (CanOperate && CanStop) || GeminiCanStop || ClaudeCanStop;
    public string DualChannelHeaderSummary =>
        $"ChatGPT：{ActualState}  ·  Gemini：{GeminiActualState}  ·  Claude：{ClaudeActualState}";
    public string GeminiToolDescription =>
        Get("gemini", "state") == "running"
            ? $"运行中 · 已暴露 {Get("gemini", "toolCount") ?? "—"} 项工具（模式：{Get("gemini", "fileAccess", "actual", "toolMode") ?? "—"} / {GeminiPermissionHeadline}）"
            : $"未运行 · 目标模式：{Get("gemini", "fileAccess", "target", "toolMode") ?? "files"} / {GeminiPermissionHeadline}";
    public string GeminiServiceSummary =>
        Get("gemini", "state") == "running"
            ? $"PID {Get("gemini", "pid") ?? "—"} · 引擎 PID {Get("gemini", "enginePid") ?? "—"} · 模式 {Get("gemini", "fileAccess", "actual", "toolMode") ?? "—"}" +
              (Get("gemini", "host", "aclHardened") == "False" ? " · 警告：令牌 ACL 未收紧" : "")
            : Get("gemini", "state") == "unsafe"
                ? $"进程归属异常：{Get("gemini", "reason") ?? "请核查运行状态"}"
                : "等待启动（独立于 ChatGPT 通道）";
    public string GeminiToolHeadline =>
        Get("gemini", "state") == "running"
            ? $"{Get("gemini", "toolCount") ?? "—"} 项"
            : "未运行";
    public string GeminiPermissionHeadline =>
        (Get("gemini", "fileAccess", "actual", "accessMode") ??
         Get("gemini", "fileAccess", "target", "accessMode")) switch
        {
            "restricted" => "Restricted",
            "full" => "Full",
            _ => "未知"
        };
    public string GeminiRootSummary =>
        Get("gemini", "fileAccess", "actual", "root") ??
        Get("gemini", "fileAccess", "target", "root") ?? "—";
    public string GeminiTunnelSummary =>
        $"提供商：{Get("gemini", "connection", "tunnelProvider") ?? "未配置"}  ·  " +
        $"公网状态：{Get("gemini", "connection", "publicTunnel", "state") ?? "stopped"}  ·  " +
        $"已校验：{(Get("gemini", "connection", "publicTunnel", "verified") == "True" ? "是 (verified)" : "否")}\n" +
        $"Host 代理：{(Get("gemini", "host", "pid") is null ? "—" : Get("gemini", "host", "proxy") ?? "未启用")}  ·  " +
        $"Issuer：{Get("gemini", "connection", "targetIssuer") ?? "未配置"}";
    public string GeminiCredentialSummary =>
        $"Cloudflare Named Token：{(Get("gemini", "connection", "tunnelCredentialsConfigured", "cloudflare-named") == "True" ? "已配置 (DPAPI)" : "未配置")}  ·  " +
        $"ngrok Token：{(Get("gemini", "connection", "tunnelCredentialsConfigured", "ngrok") == "True" ? "已配置 (DPAPI)" : "未配置")}";
    public string GeminiOAuthSummary
    {
        get
        {
            if (Get("gemini", "connection", "mode") != "oauth")
                return "OAuth 网关未启动（可在「运行设置 → Gemini」确认开启 OAuth 后启动）";
            var registered = Get("gemini", "connection", "oauth", "clientRegistered") == "True" ? "已注册" : "未注册";
            var grants = Get("gemini", "connection", "oauth", "activeRefreshGrants") ?? "0";
            var armed = Get("gemini", "connection", "oauth", "preapprovalArmed") == "True";
            var expiresRaw = Get("gemini", "connection", "oauth", "preapprovalExpiresAt");
            var preapproval = armed
                ? (DateTimeOffset.TryParse(expiresRaw, out var exp)
                    ? $"已开启（有效至 {exp.ToLocalTime():HH:mm:ss}）"
                    : "已开启（5分钟内有效）")
                : "未开启";
            return $"OAuth 网关运行中 · 客户端：{registered} · 有效刷新授权：{grants} · 本地预授权：{preapproval}";
        }
    }
    public bool GeminiOAuthRunning => GeminiCanStop && Get("gemini", "connection", "mode") == "oauth";
    public bool GeminiRestartRequired => Get("gemini", "fileAccess", "restartRequired") == "True";

    // M2: Claude unified triple-channel state bindings (read from Snapshot.claude)
    public bool ClaudeAvailable => Fresh && Get("claude", "available") == "True" && (Get("claude","state") == "running" || Get("claude","dependenciesPresent") != "False");
    public string ClaudeActualState => !Fresh ? "未知" : Get("claude", "state") switch
    {
        "running" => "运行中",
        "starting" => "启动中",
        "stopped" => "已停止",
        "unsafe" => "状态异常",
        _ => "未就绪"
    };
    public bool ClaudeCanOperate => Fresh && !Busy && ClaudeAvailable;
    public bool ClaudeCanStart => ClaudeCanOperate && Get("claude", "state") == "stopped";
    public bool ClaudeCanStop => ClaudeCanOperate && Get("claude", "state") == "running";
    public string ClaudeServiceSummary =>
        Get("claude", "state") == "running"
            ? $"PID {Get("claude", "pid") ?? "—"} · 引擎 PID {Get("claude", "enginePid") ?? "—"} · 模式 {Get("claude", "fileAccess", "actual", "toolMode") ?? "—"}" +
              (Get("claude", "host", "aclHardened") == "False" ? " · 警告：令牌 ACL 未收紧" : "")
            : Get("claude", "state") == "unsafe"
                ? $"进程归属异常：{Get("claude", "reason") ?? "请核查运行状态"}"
                : "等待启动（独立于 ChatGPT / Gemini）";
    public string ClaudeToolHeadline =>
        Get("claude", "state") == "running" ? $"{Get("claude", "toolCount") ?? "—"} 项" : "未运行";
    public string ClaudePermissionHeadline =>
        (Get("claude", "fileAccess", "actual", "accessMode") ??
         Get("claude", "fileAccess", "target", "accessMode")) switch
        {
            "restricted" => "Restricted",
            "full" => "Full",
            _ => "未知"
        };
    public string ClaudeTunnelSummary =>
        $"提供商：{Get("claude", "connection", "tunnelProvider") ?? "未配置"}  ·  " +
        $"公网状态：{Get("claude", "connection", "publicTunnel", "state") ?? "stopped"}  ·  " +
        $"已校验：{(Get("claude", "connection", "publicTunnel", "verified") == "True" ? "是 (verified)" : "否")}\n" +
        $"Host 代理：{(Get("claude", "host", "pid") is null ? "—" : Get("claude", "host", "proxy") ?? "未启用")}  ·  " +
        $"Issuer：{Get("claude", "connection", "targetIssuer") ?? "未配置"}";
    public string ClaudeCredentialSummary =>
        $"Cloudflare Named Token：{(Get("claude", "connection", "tunnelCredentialsConfigured", "cloudflare-named") == "True" ? "已配置 (DPAPI)" : "未配置")}";
    public string ClaudeOAuthSummary
    {
        get
        {
            if (Get("claude", "connection", "mode") != "oauth")
                return "OAuth 网关未启动（启用 OAuth 后启动 Claude）";
            var registered = Get("claude", "connection", "oauth", "clientRegistered") == "True" ? "已注册" : "未注册";
            var dcr = Get("claude", "connection", "oauth", "dcrClientCount") ?? "0";
            var grants = Get("claude", "connection", "oauth", "activeRefreshGrants") ?? "0";
            var armed = Get("claude", "connection", "oauth", "preapprovalArmed") == "True" ? "已开启（5分钟内有效）" : "未开启";
            return $"OAuth 2.1 运行中 · 手动客户端：{registered} · DCR 客户端：{dcr} · 有效授权：{grants} · 预授权：{armed}";
        }
    }
    public bool ClaudeOAuthRunning => ClaudeCanStop && Get("claude", "connection", "mode") == "oauth";
}

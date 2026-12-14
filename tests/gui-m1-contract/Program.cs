using System.Diagnostics;
using System.Text.Json;
using LocalDC.Gui;

int passed = 0;

void Require(bool condition, string description)
{
    if (!condition) throw new Exception("FAIL " + description);
    passed++;
    Console.WriteLine("PASS " + description);
}

static JsonElement MakeDualSnapshot(
    string chatState = "stopped",
    int? chatPid = null,
    long? chatBirth = 639000000000000000L,
    string geminiState = "stopped",
    int? geminiPid = null,
    int? geminiTools = null,
    string geminiAccessActual = "restricted",
    string geminiAccessTarget = "restricted",
    string geminiToolMode = "files",
    bool geminiRestartRequired = false,
    string geminiConnMode = "local",
    bool oauthClientConfigured = false,
    int oauthActiveGrants = 0,
    string publicTunnelState = "stopped",
    bool publicTunnelVerified = false,
    bool cfTokenConfigured = false,
    string? geminiReason = null)
{
    var payload = new
    {
        instance = new { id = "hosted", key = "hosted-m1test0000000000000000", transport = "openai" },
        observedUtc = DateTimeOffset.UtcNow.ToString("o"),
        actual = new
        {
            state = chatState,
            version = chatState == "running" ? "p6" : (string?)null,
            mode = chatState == "running" ? "terminal" : (string?)null,
            pid = chatPid,
            birth = chatState == "running" ? chatBirth : null
        },
        configuration = new
        {
            schema = 1,
            instance = "hosted-m1test0000000000000000",
            target = new { version = "p6", mode = "terminal" },
            rollback = new { version = "p6", mode = "files" },
            roots = new { p6 = "C:\\Work" },
            accessModes = new { p6 = "full" },
            proxy = (string?)null,
            revision = "rev-chat-001"
        },
        fileAccess = new
        {
            actual = chatState == "running" ? new { mode = "full", allowedRoot = "C:\\Work" } : null,
            target = new { mode = "full", allowedRoot = "C:\\Work" },
            restartRequired = false
        },
        readiness = new { local = chatState == "running", expectedTools = 21, remoteInvocation = "unverified" },
        transports = new object[]
        {
            new
            {
                id = "openai",
                type = "tunnel",
                connection = chatState == "running" ? "polling" : "stopped",
                capabilities = new[] { "start", "stop", "health" },
                credentials = new { type = "windows-dpapi", configured = true },
                health = new { Health = chatState == "running" ? 200 : 0, Ready = chatState == "running" ? 200 : 0, ControlStatus = "ok", Control = "polling" }
            },
            new
            {
                id = "gemini",
                type = "transport",
                connection = publicTunnelState,
                capabilities = new[] { "start", "stop", "restart", "oauth", "tunnel" },
                credentials = new { type = "windows-dpapi", oauthConfigured = oauthClientConfigured }
            }
        },
        gemini = new
        {
            available = true,
            instance = "gemini-hosted",
            transport = "gemini",
            state = geminiState,
            pid = geminiPid,
            enginePid = geminiState == "running" ? (int?)(geminiPid + 1) : null,
            port = geminiState == "running" ? (int?)18767 : null,
            toolCount = geminiTools,
            fileAccess = new
            {
                actual = geminiState == "running" ? new { accessMode = geminiAccessActual, toolMode = geminiToolMode, root = "C:\\GeminiWork" } : null,
                target = new { accessMode = geminiAccessTarget, toolMode = geminiToolMode, root = "C:\\GeminiWork" },
                revision = "rev-gem-001",
                restartRequired = geminiRestartRequired
            },
            connection = new
            {
                targetIssuer = "https://gemini.example.org",
                mode = geminiConnMode,
                oauth = geminiConnMode == "oauth" ? new { clientRegistered = oauthClientConfigured, activeRefreshGrants = oauthActiveGrants } : null,
                publicTunnel = new { state = publicTunnelState, verified = publicTunnelVerified, provider = "cloudflare-named" },
                tunnelProvider = "cloudflare-named",
                tunnelCredentialsConfigured = new Dictionary<string, bool>
                {
                    ["ngrok"] = false,
                    ["cloudflare-named"] = cfTokenConfigured
                }
            },
            reason = geminiReason
        },
        task = new { operation = "start", state = "completed" }
    };
    using var doc = JsonDocument.Parse(JsonSerializer.Serialize(payload));
    return doc.RootElement.Clone();
}

// 1. Dual-channel state binding (both stopped, single running, both running, unsafe)
var vm = new GuiState();
vm.Apply(MakeDualSnapshot(chatState: "stopped", geminiState: "stopped"));
Require(vm.GeminiAvailable, "gemini adapter reported available");
Require(vm.CanStart && !vm.CanStop, "chatgpt stopped state binds CanStart");
Require(vm.GeminiCanStart && !vm.GeminiCanStop, "gemini stopped state binds GeminiCanStart");
Require(vm.DualChannelHeaderSummary == "ChatGPT：已停止  ·  Gemini：已停止", "header summary reflects both stopped");

// Both running concurrently with different permissions (ChatGPT Full/21, Gemini Restricted/14)
vm.Apply(MakeDualSnapshot(
    chatState: "running", chatPid: 1111,
    geminiState: "running", geminiPid: 2222, geminiTools: 14,
    geminiAccessActual: "restricted", geminiAccessTarget: "restricted",
    geminiConnMode: "oauth", oauthClientConfigured: true, oauthActiveGrants: 1,
    publicTunnelState: "running", publicTunnelVerified: true, cfTokenConfigured: true));
Require(vm.CanStop && vm.GeminiCanStop, "both channels can be running concurrently");
Require(vm.DualChannelHeaderSummary == "ChatGPT：运行中  ·  Gemini：运行中", "header summary reflects both running");
Require(vm.PermissionHeadline == "Full" && vm.GeminiPermissionHeadline == "Restricted", "independent permission headlines for ChatGPT Full vs Gemini Restricted");
Require(vm.GeminiToolHeadline == "14 项", "gemini tool count headline binds observed count");
Require(vm.GeminiOAuthRunning && vm.GeminiOAuthSummary.Contains("有效刷新授权：1"), "gemini OAuth active state and grant count bound");
Require(vm.CanStopAny && !vm.CanStartAny, "dual running state enables StopAll and disables StartAll");
Require(vm.GeminiTunnelSummary.Contains("是 (verified)") && vm.GeminiCredentialSummary.Contains("已配置 (DPAPI)"), "gemini tunnel verified and DPAPI credential status bound");

// 2. Independent stop transitions do NOT invalidate the sibling channel
var chatKeyBeforeGeminiStop = vm.InspectionKey;
using (var probeDoc = JsonDocument.Parse("""{"status":"ok","checkedUtc":"2026-12-03T12:00:00Z","counts":{"expected":21,"actual":21},"actual":["read_file"],"fileCatalog":["read_file"],"missing":[],"extra":[]}"""))
{
    Require(vm.ApplyInspection(probeDoc.RootElement, chatKeyBeforeGeminiStop), "chatgpt inspection applies while both running");
}
// Stop Gemini only -> ChatGPT identity and inspection must remain untouched
vm.Apply(MakeDualSnapshot(chatState: "running", chatPid: 1111, geminiState: "stopped"));
Require(vm.CanStop && !vm.GeminiCanStop && vm.GeminiCanStart, "stopping gemini keeps chatgpt running");
Require(vm.InspectionStatus == "ok", "stopping gemini does not invalidate chatgpt tool inspection");

// Start Gemini, stop ChatGPT -> Gemini stays running with OAuth active
vm.Apply(MakeDualSnapshot(
    chatState: "stopped",
    geminiState: "running", geminiPid: 3333, geminiTools: 21,
    geminiToolMode: "terminal", geminiConnMode: "oauth", oauthClientConfigured: true, oauthActiveGrants: 2));
Require(vm.CanStart && !vm.CanStop && vm.GeminiCanStop && vm.GeminiOAuthRunning, "stopping chatgpt keeps gemini running with OAuth");
Require(vm.GeminiToolHeadline == "21 项", "gemini terminal 21 tools displayed independently");

// 3. Config conflict / restartRequired / unsafe warning
vm.Apply(MakeDualSnapshot(
    chatState: "stopped",
    geminiState: "running", geminiPid: 3333, geminiTools: 14,
    geminiAccessActual: "restricted", geminiAccessTarget: "full",
    geminiRestartRequired: true));
Require(vm.GeminiRestartRequired, "gemini restartRequired flag exposed when target differs from actual");
Require(vm.GeminiPermissionHeadline == "Restricted", "running gemini displays actual restricted mode before restart");

vm.Apply(MakeDualSnapshot(chatState: "stopped", geminiState: "unsafe", geminiReason: "Gemini Host 命令行归属不匹配。"));
Require(vm.GeminiActualState == "状态异常" && !vm.GeminiCanStart && !vm.GeminiCanStop, "unsafe gemini blocks start/stop actions");
Require(vm.GeminiServiceSummary.Contains("命令行归属不匹配"), "unsafe gemini surfaces ownership reason");

// 4. Real ManagementClient revision conflict + window reopen state recovery (isolated temp workspace)
var repoRoot = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", ".."));
var scratch = Path.Combine(repoRoot, "test-runtime");
Directory.CreateDirectory(scratch);
var tempProject = Path.Combine(scratch, "gui-m1-contract-" + Guid.NewGuid().ToString("N")[..8]);
Directory.CreateDirectory(tempProject);

static void CopyTree(string src, string dst, Func<string, bool>? skip = null)
{
    Directory.CreateDirectory(dst);
    foreach (var file in Directory.GetFiles(src))
    {
        if (skip is not null && skip(file)) continue;
        File.Copy(file, Path.Combine(dst, Path.GetFileName(file)), true);
    }
    foreach (var dir in Directory.GetDirectories(src))
    {
        if (skip is not null && skip(dir)) continue;
        CopyTree(dir, Path.Combine(dst, Path.GetFileName(dir)), skip);
    }
}

try
{
    CopyTree(Path.Combine(repoRoot, "management"), Path.Combine(tempProject, "management"),
        p => Path.GetFileName(p) is "runtime" or "versions.json" or "instance.local.json");
    Directory.CreateDirectory(Path.Combine(tempProject, "transports", "openai"));
    File.Copy(Path.Combine(repoRoot, "transports", "openai", "manifest.json"),
        Path.Combine(tempProject, "transports", "openai", "manifest.json"), true);

    // Copy transports/gemini including its locked node_modules for ESM imports in admin.mjs
    var robo = Process.Start(new ProcessStartInfo("robocopy",
        $"\"{Path.Combine(repoRoot, "transports", "gemini")}\" \"{Path.Combine(tempProject, "transports", "gemini")}\" /E /MT:16 /NFL /NDL /NJH /NJS /NC /NS")
    { UseShellExecute = false, CreateNoWindow = true })!;
    robo.WaitForExit();
    if (robo.ExitCode >= 8) throw new Exception("robocopy transports/gemini failed: " + robo.ExitCode);

    Directory.CreateDirectory(Path.Combine(tempProject, "engine", "workspace"));
    File.Copy(Path.Combine(repoRoot, "engine", "stdio.mjs"), Path.Combine(tempProject, "engine", "stdio.mjs"), true);
    File.Copy(Path.Combine(repoRoot, "management", "versions.example.json"),
        Path.Combine(tempProject, "management", "versions.json"), true);
    File.WriteAllText(Path.Combine(tempProject, "management", "instance.local.json"),
        """{"schema":1,"id":"gui-m1","transport":"local-dev"}""");

    // Window Session 1: bind state, verify REVISION_CONFLICT on missing/stale revision, then update config
    var win1Client = new ManagementClient(tempProject);
    var win1State = new GuiState();
    var snap1 = await win1Client.RequestAsync("state");
    win1State.Apply(snap1);
    Require(win1State.GeminiAvailable && win1Client.InstanceKey is not null, "window 1 binds instance key and discovers gemini");

    var cfg = await win1Client.RequestAsync("gemini.config.get");
    var rev = GuiState.Value(cfg, "revision");
    var root = GuiState.Value(cfg, "target", "root");
    Require(!string.IsNullOrWhiteSpace(rev) && !string.IsNullOrWhiteSpace(root), "window 1 reads gemini config revision and root");

    bool conflictThrown = false;
    try
    {
        await win1Client.RequestAsync("gemini.config.set", new
        {
            confirmed = true,
            revision = "stale-rev-from-old-form",
            accessMode = "restricted",
            toolMode = "files",
            root,
            tools = "all"
        });
    }
    catch (InvalidOperationException ex) when (ex.Message.Contains("REVISION_CONFLICT"))
    {
        conflictThrown = true;
    }
    Require(conflictThrown, "ManagementClient surfaces REVISION_CONFLICT on stale gemini config revision");

    await win1Client.RequestAsync("gemini.config.set", new
    {
        confirmed = true,
        revision = rev,
        accessMode = "restricted",
        toolMode = "files",
        root,
        tools = "all"
    });

    var proxy1 = await win1Client.RequestAsync("gemini.proxy.get");
    Require(!proxy1.GetProperty("enabled").GetBoolean(), "proxy defaults off");
    await win1Client.RequestAsync("gemini.proxy.set", new {
        confirmed = true, revision = GuiState.Value(proxy1, "revision"), enabled = false, address = "localhost:32145"
    });

    // Window Session 2 (simulating closing and reopening GUI): fresh ManagementClient + GuiState
    var win2Client = new ManagementClient(tempProject);
    var win2State = new GuiState();
    var snap2 = await win2Client.RequestAsync("state");
    win2State.Apply(snap2);
    Require(win2Client.InstanceKey == win1Client.InstanceKey, "reopened window recovers identical instance identity");
    Require(win2State.GeminiAvailable && win2State.GeminiActualState == "已停止", "reopened window recovers live gemini status");
    var proxy2 = await win2Client.RequestAsync("gemini.proxy.get");
    Require(GuiState.Value(proxy2, "address") == "http://127.0.0.1:32145" && !proxy2.GetProperty("enabled").GetBoolean(),
        "GUI management client recovers disabled proxy address after reopen");
    var cfg2 = await win2Client.RequestAsync("gemini.config.get");
    Require(GuiState.Value(cfg2, "revision") != rev, "reopened window observes persisted gemini config revision");
}
finally
{
    try { Directory.Delete(tempProject, true); } catch { }
}

Console.WriteLine($"M1_GUI_CONTRACT_PASS {passed}");

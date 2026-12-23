using System.IO;
using System.Windows;
using System.Windows.Threading;
using System.Text.Json;
using Microsoft.Win32;

namespace LocalDC.Gui;

public partial class MainWindow : Window
{
    private readonly GuiState vm = new();
    private readonly ManagementClient client;
    private readonly McpDiagnostics diagnostics;
    private readonly SemaphoreSlim probeGate = new(1, 1);
    private string? lastStartedInspectionKey;
    private DateTimeOffset lastProbeAttempt = DateTimeOffset.MinValue;
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(3) };
    private readonly SemaphoreSlim gate = new(1, 1);
    private bool closing;
    private string? formRevision;
    // Replaced only by in-process integration tests; production uses the normal dialog.
    internal Func<string,bool>? ConfirmationForTests { get; set; }

    public MainWindow()
    {
        ThemeManager.Initialize();
        InitializeComponent();
        DataContext = vm;
        InitializeB4();
        InitializeB5();
        InitializeM2();
        ThemeSelector.SelectedValuePath = "Tag";
        ThemeSelector.SelectedValue = ThemeManager.Choice.ToString();
        var args = Environment.GetCommandLineArgs();
        var rootArg = Array.IndexOf(args, "--root");
        DirectoryInfo? dir;
        if (rootArg >= 0)
        {
            if (rootArg == args.Length - 1) throw new ArgumentException("--root 需要完整工作区路径");
            dir = new DirectoryInfo(Path.GetFullPath(args[rootArg + 1]));
        }
        else
        {
            dir = new DirectoryInfo(AppContext.BaseDirectory);
            while (dir is not null && !File.Exists(Path.Combine(dir.FullName, "management", "LDC-CLI.ps1")))
                dir = dir.Parent;
        }
        if (dir is null || !File.Exists(Path.Combine(dir.FullName, "management", "LDC-CLI.ps1")))
            throw new InvalidOperationException("找不到目标工作区管理接口。独立包请使用 --root <工作区路径>。");
        workspaceRoot = dir.FullName;
        client = new ManagementClient(dir.FullName);
        diagnostics = new McpDiagnostics(dir.FullName);

        Loaded += async (_, _) =>
        {
            await Refresh(true);
            LoadNetworkForm();
            await LoadGeminiFormsAsync();
            await LoadClaudeFormsAsync();
            // Start polling after the first verified state. Logs are optional and may be slow.
            timer.Start();
            try { vm.ApplyLogLocations(await client.RequestAsync("logs")); }
            catch { /* logs are a secondary diagnostic, not a startup dependency */ }
        };
        InitializeRecovery();
        Deactivated += (_, _) => { MaskGeminiOAuthSecret(); MaskClaudeOAuthSecret(); };
        SessionSwitchEventHandler sessionSwitch = (_, e) =>
        {
            if (e.Reason == SessionSwitchReason.SessionLock)
                Dispatcher.BeginInvoke(() => { MaskGeminiOAuthSecret(); MaskClaudeOAuthSecret(); });
        };
        SystemEvents.SessionSwitch += sessionSwitch;
        Pages.SelectionChanged += (_, e) =>
        {
            if (ReferenceEquals(e.Source, Pages) && Pages.SelectedIndex != 1)
            { MaskGeminiOAuthSecret(); MaskClaudeOAuthSecret(); }
        };
        StateChanged += async (_,_) =>
        {
            if (WindowState == WindowState.Minimized) { MaskGeminiOAuthSecret(); MaskClaudeOAuthSecret(); }
            timer.Interval = TimeSpan.FromSeconds(WindowState == WindowState.Minimized ? 30 : 3);
            if (WindowState != WindowState.Minimized && !closing && !vm.Busy) await Refresh(false);
        };
        timer.Tick += async (_, _) =>
        {
            if (closing || vm.Busy) return;
            await Refresh(false);
            if (WindowState == WindowState.Minimized) return;
            if (Pages.SelectedIndex == 3 && logCenter.Follow) await FetchLogsAsync();
            if (Pages.SelectedIndex == 4) await RefreshVersions(false);
        };
        Closed += (_, _) =>
        {
            closing = true;
            SystemEvents.SessionSwitch -= sessionSwitch;
            MaskGeminiOAuthSecret();
            MaskClaudeOAuthSecret();
            if (geminiSecretClipboardSeq != 0)
            {
                try { LocalSecretReader.ClearClipboardIfUnchanged(geminiSecretClipboardSeq); } catch { }
                geminiSecretClipboardSeq = 0;
            }
            if (claudeSecretClipboardSeq != 0)
            {
                try { LocalSecretReader.ClearClipboardIfUnchanged(claudeSecretClipboardSeq); } catch { }
                claudeSecretClipboardSeq = 0;
            }
            geminiClipboardClearTimer?.Stop();
            claudeClipboardClearTimer?.Stop();
            StopRecovery();
            timer.Stop();
            packageCheckCancel?.Cancel();
        };
    }

    private void ThemeSelector_Changed(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        if (ThemeSelector?.SelectedItem is System.Windows.Controls.ComboBoxItem item &&
            Enum.TryParse<ThemeChoice>(item.Tag?.ToString(), out var choice))
            ThemeManager.SetChoice(choice);
    }
    private static void ToggleDetails(System.Windows.Controls.Primitives.ToggleButton toggle,
        System.Windows.FrameworkElement panel)
    {
        var expanding = toggle.IsChecked == true;
        panel.Visibility = expanding ? Visibility.Visible : Visibility.Collapsed;
        if (expanding && System.Windows.SystemParameters.ClientAreaAnimation)
        {
            panel.BeginAnimation(OpacityProperty, new System.Windows.Media.Animation.DoubleAnimation(
                0, 1, TimeSpan.FromMilliseconds(130)));
        }
        else
        {
            panel.BeginAnimation(OpacityProperty, null);
            panel.Opacity = 1;
        }
        toggle.Content = expanding
            ? toggle.Name switch
            {
                "OverviewDetailsToggle" => "收起运行详情 ▲",
                "ConnectionDetailsToggle" => "收起高级诊断 ▲",
                "VersionDetailsToggle" => "收起版本详情 ▲",
                _ => "收起配置详情 ▲"
            }
            : toggle.Name switch
            {
                "OverviewDetailsToggle" => "详细运行信息 ▼",
                "ConnectionDetailsToggle" => "高级诊断 / 传输详情 ▼",
                "VersionDetailsToggle" => "版本技术详情 ▼",
                _ => "目标配置与回滚信息 ▼"
            };
    }
    private void OverviewDetails_Changed(object sender, RoutedEventArgs e)
    {
        if (OverviewDetailsPanel is not null) ToggleDetails(OverviewDetailsToggle, OverviewDetailsPanel);
    }
    private void ConnectionDetails_Changed(object sender, RoutedEventArgs e)
    {
        if (ConnectionDetailsPanel is not null) ToggleDetails(ConnectionDetailsToggle, ConnectionDetailsPanel);
    }
    private void SettingsDetails_Changed(object sender, RoutedEventArgs e)
    {
        if (SettingsDetailsPanel is not null) ToggleDetails(SettingsDetailsToggle, SettingsDetailsPanel);
    }

    private async Task Read()
    {
        var snapshot = await client.RequestAsync("state");
        if (!closing)
        {
            vm.Apply(snapshot);
            ShowEvidence();
            ScheduleInspection();
        }
    }
    private void LoadForm()
    {
        ToolMode.SelectedValue = vm.Get("configuration", "target", "mode");
        AccessMode.SelectedValue = vm.Get("fileAccess", "target", "mode");
        RootPath.Text = vm.Get("fileAccess", "target", "allowedRoot") ?? "";
        formRevision = vm.Get("configuration", "revision");
        LoadNetworkForm();
    }
    private async Task Refresh(bool load)
    {
        if (closing || !gate.Wait(0)) return;
        try
        {
            await Read();
            if (load || formRevision is null) LoadForm();
            if (geminiConfigRevision is null && vm.GeminiAvailable) await LoadGeminiFormsAsync();
            if (vm.Message == "正在读取实例…" || vm.Message.StartsWith("状态读取失败：", StringComparison.Ordinal)) vm.Message = "实例状态已更新。";
        }
        catch (Exception e) { vm.Invalidate(); vm.Message = "状态读取失败：" + e.Message; }
        finally { gate.Release(); }
    }
    private bool Confirm(string message) => ConfirmationForTests?.Invoke(message) ??
        MessageBox.Show(this, message, "确认操作", MessageBoxButton.YesNo, MessageBoxImage.Warning) == MessageBoxResult.Yes;

    private async Task Mutate(string op, object arguments, TimeSpan? timeout = null)
    {
        var task = await client.RequestAsync(op, arguments, timeout);
        var state = GuiState.Value(task, "state");
        if (state != "completed")
            throw new InvalidOperationException("操作未成功完成：" + (state ?? "未知"));
    }
    private async Task Run(Func<Task> action)
    {
        if (closing || vm.Busy) return;
        vm.Busy = true;
        await gate.WaitAsync();
        vm.Message = "正在执行，请勿重复操作…";
        bool failed = false;
        try
        {
            await action();
            vm.Message = "管理操作已完成；服务是否就绪请以实际状态为准。";
        }
        catch (Exception e)
        {
            failed = true;
            vm.Message = "管理操作失败：" + e.Message;
        }
        finally
        {
            try
            {
                await Read();
                if (failed) LoadForm(); // never keep an editable stale revision after partial success
            }
            catch (Exception e)
            {
                vm.Invalidate();
                vm.Message += " 状态读取失败：" + e.Message;
            }
            vm.Busy = false;
            gate.Release();
            ScheduleInspection();
        }
    }
    private async Task Service(string operation)
    {
        if (!vm.CanOperate) return;
        var approved = Confirm("确认对实例 " + (vm.Get("instance","id") ?? "未知") +
                               " 执行 " + operation + "？");
        if (!approved) return;
        await Run(() => Mutate(operation, new { confirmed = true }));
    }
    private async void Start_Click(object sender, RoutedEventArgs e) => await Service("start");
    private async void Stop_Click(object sender, RoutedEventArgs e) => await Service("stop");
    private async void Restart_Click(object sender, RoutedEventArgs e) => await Service("restart");
    private async void Refresh_Click(object sender, RoutedEventArgs e) => await Refresh(false);
    private async void Load_Click(object sender, RoutedEventArgs e)
    {
        await Refresh(true);
        if (vm.Fresh) LoadNetworkForm();
    }

    private void Browse_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog();
        if (Directory.Exists(RootPath.Text)) dialog.InitialDirectory = RootPath.Text;
        if (dialog.ShowDialog(this) == true) RootPath.Text = dialog.FolderName;
    }
    private async void Save_Click(object sender, RoutedEventArgs e) => await Save(false);
    private async void SaveStart_Click(object sender, RoutedEventArgs e) => await Save(true);

    private void ScheduleInspection()
    {
        if (closing || vm.Busy || !vm.Fresh || vm.Probing ||
            vm.Get("actual","state") != "running" ||
            vm.Get("instance","transport") is not ("local-dev" or "openai")) return;

        var retryInterval = vm.InspectionStatus is "ok" or "mismatch"
            ? TimeSpan.FromMinutes(2) : TimeSpan.FromSeconds(35);
        if (lastStartedInspectionKey == vm.InspectionKey &&
            DateTimeOffset.UtcNow - lastProbeAttempt < retryInterval) return;

        _ = Inspect(false);
    }

    private async Task Inspect(bool manual)
    {
        if (closing || vm.Busy || !vm.Fresh) return;
        if (!probeGate.Wait(0))
        {
            if (manual) vm.Message = "已有工具检测正在执行，请查看最近检测结果。";
            return;
        }
        var key = vm.InspectionKey;
        vm.Probing = true;
        try
        {
            var snapshot = vm.Snapshot.Clone();
            if (vm.Get("instance","transport") is not ("local-dev" or "openai"))
            {
                if (manual) vm.Message = "当前传输不支持 MCP 诊断。";
                return;
            }
            if (vm.Get("actual","state") != "running")
            {
                if (manual) vm.Message = "实例尚未运行，无法获取实际工具。";
                vm.ClearInspection();
                return;
            }
            lastStartedInspectionKey = key;
            lastProbeAttempt = DateTimeOffset.UtcNow;
            var result = await diagnostics.InspectAsync(snapshot);
            if (!closing && vm.ApplyInspection(result, key) && manual)
                vm.Message = vm.ToolSummary;
        }
        catch (Exception ex)
        {
            if (!closing)
            {
                vm.FailInspection(ex.Message, key);
                if (manual) vm.Message = "MCP 检测失败：" + ex.Message;
            }
        }
        finally
        {
            vm.Probing = false;
            probeGate.Release();
            ScheduleInspection();
        }
    }

    private async void Diagnose_Click(object sender, RoutedEventArgs e)
    {
        if (vm.Busy) return;
        await Refresh(false);
        await Inspect(true);
    }
    private async void DetectTools_Click(object sender, RoutedEventArgs e) => await Inspect(true);
    private void CopyEndpoint_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.HasEndpoint) return;
        try { Clipboard.SetText(vm.Endpoint); vm.Message = "已复制本地 MCP 接入地址。"; }
        catch { vm.Message = "无法访问 Windows 剪贴板，请手动复制上方地址。"; }
    }
    private void ToolSearch_Changed(object sender, System.Windows.Controls.TextChangedEventArgs e)
    {
        if (vm is not null && ToolSearch is not null) vm.ToolSearch = ToolSearch.Text;
    }
    private void ToolCategory_Changed(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        if (vm is not null && ToolCategory?.SelectedItem is System.Windows.Controls.ComboBoxItem item)
            vm.ToolCategory = item.Content?.ToString() ?? "全部";
    }

    private async Task Save(bool start)
    {
        if (!vm.CanOperate) return;
        var tool = ToolMode.SelectedValue as string;
        var access = AccessMode.SelectedValue as string;
        var root = RootPath.Text.Trim();
        if (tool is not ("files" or "terminal") || access is not ("restricted" or "full") || root.Length == 0)
        {
            vm.Message = "请选择完整配置。"; return;
        }
        if (!vm.FullAvailable && access == "full")
        {
            vm.Message = "当前本地开发实例禁止开启 Full。"; return;
        }
        if (!Directory.Exists(root))
        {
            vm.Message = "INVALID_ROOT：授权根必须是现有本地目录。"; return;
        }
        var changed = tool != vm.Get("configuration", "target", "mode") ||
                      access != vm.Get("fileAccess", "target", "mode") ||
                      root != vm.Get("fileAccess", "target", "allowedRoot");
        if (!changed && !start) { vm.Message = "当前配置没有变化。"; return; }
        var warning = "确认保存配置？" +
            (changed ? "如果实例正在运行，将先停止并保存。" : "") +
            (start ? "保存后启动实例。" : "完成后保持停止状态。") +
            (tool == "terminal" ? "\n完整终端模式使用当前 Windows 用户权限。" : "") +
            (access == "full" ? "\nFull 允许文件工具跨本机盘符访问，请确认此权限。" : "");
        if (!Confirm(warning)) return;

        await Run(async () =>
        {
            await Read();
            if (formRevision != vm.Get("configuration", "revision"))
                throw new InvalidOperationException("REVISION_CONFLICT：配置已被其他管理端修改，请重新读取");
            var version = vm.Get("configuration", "target", "version")
                ?? throw new InvalidOperationException("缺少当前目标版本");
            var actual = vm.Get("actual", "state");
            if (actual is "unsafe" or "starting")
                throw new InvalidOperationException("当前实际状态不允许修改，请先排查状态");
            if (changed && actual == "running")
            {
                await Mutate("stop", new { confirmed = true });
                await Read();
            }
            if (changed && vm.Get("actual", "state") != "stopped")
                throw new InvalidOperationException("实例尚未停止，拒绝配置修改");

            var revision = vm.Get("configuration", "revision");
            async Task Update(string operation, object arguments)
            {
                await Mutate(operation, arguments);
                await Read();
                revision = vm.Get("configuration", "revision");
            }
            if (root != vm.Get("fileAccess", "target", "allowedRoot"))
                await Update("root.set", new { confirmed = true, revision, version, path = root });
            if (access != vm.Get("fileAccess", "target", "mode"))
                await Update("access.set", new { confirmed = true, revision, version, mode = access });
            if (tool != vm.Get("configuration", "target", "mode"))
                await Update("select", new { confirmed = true, revision, version, mode = tool });
            if (start && vm.Get("actual", "state") == "stopped")
                await Mutate("start", new { confirmed = true });
            await Read();
            LoadForm();
        });
    }
}

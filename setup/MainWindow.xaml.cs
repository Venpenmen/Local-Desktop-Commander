using System.Diagnostics;
using System.IO;
using System.Windows;
using Microsoft.Win32;

namespace LocalDC.Setup;

public partial class MainWindow : Window
{
    private bool busy;

    public MainWindow()
    {
        InitializeComponent();
        ThemeSelector.SelectedValuePath = "Tag";
        ThemeSelector.SelectedValue = ThemeManager.Choice.ToString();
        SourceInitialized += (_, _) => ThemeManager.ApplyWindowChrome(this);

        var defaultTarget = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LocalDC-GUI");
        InstallTargetBox.Text = defaultTarget;
        RepairTargetBox.Text = defaultTarget;
        UpgradeTargetBox.Text = defaultTarget;
        UninstallTargetBox.Text = defaultTarget;

        if (MaintenanceBridge.HasEmbeddedPayload)
        {
            UseEmbeddedInstallCheck.IsChecked = true;
            UseEmbeddedUpgradeCheck.IsChecked = true;
        }
        else
        {
            UseEmbeddedInstallCheck.IsChecked = false;
            UseEmbeddedInstallCheck.IsEnabled = false;
            UseEmbeddedUpgradeCheck.IsChecked = false;
            UseEmbeddedUpgradeCheck.IsEnabled = false;
            TryAutoDetectZip();
        }
        UpdatePayloadPanels();
        Loaded += async (_, _) => await CheckNodeAsync();
    }

    private void PayloadMode_Changed(object sender, RoutedEventArgs e) => UpdatePayloadPanels();

    private void UpdatePayloadPanels()
    {
        if (ExternalInstallPanel is not null && UseEmbeddedInstallCheck is not null)
            ExternalInstallPanel.Visibility = UseEmbeddedInstallCheck.IsChecked == true ? Visibility.Collapsed : Visibility.Visible;
        if (ExternalUpgradePanel is not null && UseEmbeddedUpgradeCheck is not null)
            ExternalUpgradePanel.Visibility = UseEmbeddedUpgradeCheck.IsChecked == true ? Visibility.Collapsed : Visibility.Visible;
    }

    private void TryAutoDetectZip()
    {
        try
        {
            var baseDir = AppContext.BaseDirectory;
            var zips = Directory.GetFiles(baseDir, "LDC-v*.zip");
            if (zips.Length > 0)
            {
                Array.Sort(zips, StringComparer.OrdinalIgnoreCase);
                var latest = zips[^1];
                InstallZipBox.Text = latest;
                UpgradeZipBox.Text = latest;
            }
        }
        catch { }
    }

    private async Task CheckNodeAsync()
    {
        try
        {
            var psi = new ProcessStartInfo("node", "--version")
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true
            };
            using var proc = Process.Start(psi);
            if (proc is null) { NodeStatusText.Text = "未检测到 Node.js（需要 Node.js 20+）"; return; }
            var ver = (await proc.StandardOutput.ReadToEndAsync()).Trim();
            await proc.WaitForExitAsync();
            NodeStatusText.Text = proc.ExitCode == 0 && ver.StartsWith("v")
                ? $"已检测到 Node.js：{ver}（运行环境满足要求）"
                : "未检测到兼容的 Node.js 20+ 环境，请先安装 Node.js 20 或更高版本。";
        }
        catch
        {
            NodeStatusText.Text = "未检测到 Node.js 20+，请先安装 Node.js LTS 再执行安装。";
        }
    }

    private void AppendLog(string line)
    {
        Dispatcher.BeginInvoke(() =>
        {
            LogBox.AppendText(line + Environment.NewLine);
            LogBox.ScrollToEnd();
        });
    }

    private void SetBusy(bool value)
    {
        busy = value;
        FreshInstallBtn.IsEnabled = !value;
        RepairBtn.IsEnabled = !value;
        UpgradeBtn.IsEnabled = !value;
        UninstallBtn.IsEnabled = !value;
    }

    private static string? PickFolder(string initial)
    {
        var dialog = new OpenFolderDialog
        {
            Title = "选择 Local Desktop Commander 安装目录",
            InitialDirectory = Directory.Exists(initial) ? initial : Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)
        };
        return dialog.ShowDialog() == true ? dialog.FolderName : null;
    }

    private static string? PickZip()
    {
        var dialog = new OpenFileDialog
        {
            Title = "选择 Local Desktop Commander 发行包 ZIP",
            Filter = "ZIP 发行包 (*.zip)|*.zip|所有文件 (*.*)|*.*"
        };
        return dialog.ShowDialog() == true ? dialog.FileName : null;
    }

    private void ThemeSelector_Changed(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        if (ThemeSelector?.SelectedItem is System.Windows.Controls.ComboBoxItem item &&
            Enum.TryParse<ThemeChoice>(item.Tag?.ToString(), out var choice))
        {
            ThemeManager.SetChoice(choice);
            ThemeManager.ApplyWindowChrome(this);
        }
    }

    private void BrowseInstallTarget_Click(object sender, RoutedEventArgs e) { if (PickFolder(InstallTargetBox.Text) is { } p) InstallTargetBox.Text = p; }
    private void BrowseRepairTarget_Click(object sender, RoutedEventArgs e) { if (PickFolder(RepairTargetBox.Text) is { } p) RepairTargetBox.Text = p; }
    private void BrowseUpgradeTarget_Click(object sender, RoutedEventArgs e) { if (PickFolder(UpgradeTargetBox.Text) is { } p) UpgradeTargetBox.Text = p; }
    private void BrowseUninstallTarget_Click(object sender, RoutedEventArgs e) { if (PickFolder(UninstallTargetBox.Text) is { } p) UninstallTargetBox.Text = p; }
    private void BrowseInstallZip_Click(object sender, RoutedEventArgs e) { if (PickZip() is { } p) InstallZipBox.Text = p; }
    private void BrowseUpgradeZip_Click(object sender, RoutedEventArgs e) { if (PickZip() is { } p) UpgradeZipBox.Text = p; }

    private static string BuildProvidersLiteral(bool chat, bool gemini, bool claude)
    {
        var list = new List<string>();
        if (chat) list.Add("'chatgpt'");
        if (gemini) list.Add("'gemini'");
        if (claude) list.Add("'claude'");
        return "@(" + string.Join(",", list) + ")";
    }

    private async Task ExecuteMaintenanceAsync(string label, string? zipForScript, string? expectedZipSha256, string? targetForScript, bool preferZipScript, Func<string, string> buildBody)
    {
        if (busy) return;
        SetBusy(true);
        LogBox.Clear();
        AppendLog($"=== 开始：{label} ===");
        string? tempDir = null;
        try
        {
            string? maintPath = null;
            if (!string.IsNullOrWhiteSpace(zipForScript) && preferZipScript)
            {
                if (string.IsNullOrWhiteSpace(expectedZipSha256))
                {
                    AppendLog("[ERR] 执行包内维护脚本前必须提供 64 位可信 SHA-256。");
                    return;
                }
                AppendLog("正在校验发行包 SHA-256（校验通过前不会解压任何代码）...");
                maintPath = MaintenanceBridge.ExtractMaintenanceScriptFromZip(zipForScript, expectedZipSha256, out tempDir);
                AppendLog("发行包 SHA-256 校验通过。");
            }
            if (maintPath is null && !string.IsNullOrWhiteSpace(targetForScript))
            {
                var candidate = Path.Combine(targetForScript, "management", "LDC-Maintenance.ps1");
                if (File.Exists(candidate)) maintPath = candidate;
            }
            if (maintPath is null)
            {
                var localCandidate = Path.Combine(AppContext.BaseDirectory, "management", "LDC-Maintenance.ps1");
                if (File.Exists(localCandidate)) maintPath = localCandidate;
            }
            if (maintPath is null)
            {
                AppendLog("[ERR] 找不到 LDC-Maintenance.ps1，请确认所选 ZIP 是 v1.2.4+ 发行包或目标目录包含完整管理脚本。");
                return;
            }

            var body = "$ErrorActionPreference='Stop'\n. " + MaintenanceBridge.PsQuote(maintPath) + "\n" + buildBody(maintPath);
            var code = await MaintenanceBridge.RunScriptAsync(body, AppendLog);
            AppendLog(code == 0 ? $"=== 完成：{label}（成功）===" : $"=== 失败：{label}（退出码 {code}）===");
        }
        catch (Exception ex)
        {
            AppendLog("[ERR] " + ex.Message);
        }
        finally
        {
            if (tempDir is not null)
            {
                try { Directory.Delete(tempDir, true); } catch { }
            }
            SetBusy(false);
        }
    }

    private async void FreshInstall_Click(object sender, RoutedEventArgs e)
    {
        var target = InstallTargetBox.Text.Trim();
        var useEmbedded = UseEmbeddedInstallCheck.IsChecked == true && MaintenanceBridge.HasEmbeddedPayload;
        var zip = InstallZipBox.Text.Trim();
        var sha = InstallShaBox.Text.Trim();
        var prov = BuildProvidersLiteral(InstallChatGptCheck.IsChecked == true, InstallGeminiCheck.IsChecked == true, InstallClaudeCheck.IsChecked == true);
        var desk = DesktopShortcutCheck.IsChecked == true;
        var menu = StartMenuShortcutCheck.IsChecked == true;
        if (string.IsNullOrEmpty(target) || (!useEmbedded && (string.IsNullOrEmpty(zip) || !MaintenanceBridge.IsValidSha256(sha))))
        {
            MessageBox.Show(useEmbedded
                ? "请选择安装目录。"
                : "请选择安装目录、发行包 ZIP 并填写 64 位可信 SHA-256。", "提示", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }
        string? payloadTempDir = null;
        try
        {
            if (useEmbedded)
            {
                AppendLog("正在释放并自检内置 v1.2.5 发行包...");
                (zip, sha) = MaintenanceBridge.MaterializeEmbeddedPayload(out payloadTempDir);
            }
            await ExecuteMaintenanceAsync("全新安装 / 恢复安装", zip, sha, null, preferZipScript: true, _ =>
                $"Invoke-LdcFreshInstall -Target {MaintenanceBridge.PsQuote(target)} -PackageZip {MaintenanceBridge.PsQuote(zip)} -ExpectedSha256 {MaintenanceBridge.PsQuote(sha)} -Providers {prov}" +
                (desk ? " -CreateDesktopShortcut" : "") + (menu ? " -CreateStartMenuShortcut" : ""));
        }
        catch (Exception ex) { AppendLog("[ERR] " + ex.Message); }
        finally
        {
            if (payloadTempDir is not null) { try { Directory.Delete(payloadTempDir, true); } catch { } }
        }
    }

    private async void Repair_Click(object sender, RoutedEventArgs e)
    {
        var target = RepairTargetBox.Text.Trim();
        var prov = BuildProvidersLiteral(RepairChatGptCheck.IsChecked == true, RepairGeminiCheck.IsChecked == true, RepairClaudeCheck.IsChecked == true);
        var fixShortcut = RepairShortcutCheck.IsChecked == true;
        if (string.IsNullOrEmpty(target))
        {
            MessageBox.Show("请选择现有安装目录。", "提示", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }
        await ExecuteMaintenanceAsync("修复与增配", null, null, target, preferZipScript: false, _ =>
            $"Invoke-LdcRepairInstall -Target {MaintenanceBridge.PsQuote(target)} -Providers {prov}" +
            (fixShortcut ? " -CreateDesktopShortcut -CreateStartMenuShortcut" : ""));
    }

    private async void Upgrade_Click(object sender, RoutedEventArgs e)
    {
        var target = UpgradeTargetBox.Text.Trim();
        var useEmbedded = UseEmbeddedUpgradeCheck.IsChecked == true && MaintenanceBridge.HasEmbeddedPayload;
        var zip = UpgradeZipBox.Text.Trim();
        var sha = UpgradeShaBox.Text.Trim();
        if (string.IsNullOrEmpty(target) || (!useEmbedded && (string.IsNullOrEmpty(zip) || !MaintenanceBridge.IsValidSha256(sha))))
        {
            MessageBox.Show(useEmbedded
                ? "请填写现有安装目录。"
                : "请填写现有安装目录、新版 ZIP 路径及 64 位可信 SHA-256。", "提示", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }
        string? payloadTempDir = null;
        try
        {
            if (useEmbedded)
            {
                AppendLog("正在释放并自检内置 v1.2.5 发行包...");
                (zip, sha) = MaintenanceBridge.MaterializeEmbeddedPayload(out payloadTempDir);
            }
            await ExecuteMaintenanceAsync("离线事务升级", zip, sha, target, preferZipScript: true, _ =>
                $"Invoke-LdcOfflineUpgrade -Target {MaintenanceBridge.PsQuote(target)} -PackageZip {MaintenanceBridge.PsQuote(zip)} -ExpectedSha256 {MaintenanceBridge.PsQuote(sha)} -Accept");
        }
        catch (Exception ex) { AppendLog("[ERR] " + ex.Message); }
        finally
        {
            if (payloadTempDir is not null) { try { Directory.Delete(payloadTempDir, true); } catch { } }
        }
    }

    private async void Uninstall_Click(object sender, RoutedEventArgs e)
    {
        var target = UninstallTargetBox.Text.Trim();
        var full = FullCleanRadio.IsChecked == true;
        if (string.IsNullOrEmpty(target))
        {
            MessageBox.Show("请选择要卸载的安装目录。", "提示", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }
        var msg = full
            ? $"确定彻底删除以下目录及其所有配置和凭据？此操作不可恢复：\n{target}"
            : $"确定卸载以下安装目录的受管程序文件？（用户配置、凭据与未登记文件将被保留）\n{target}";
        if (MessageBox.Show(msg, "确认卸载", MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes)
            return;

        await ExecuteMaintenanceAsync("安全卸载", null, null, target, preferZipScript: false, _ =>
            $"Invoke-LdcSafeUninstall -Target {MaintenanceBridge.PsQuote(target)} -Accept" + (full ? " -FullClean" : ""));
    }
}

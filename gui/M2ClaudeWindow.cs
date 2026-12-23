using System.Text.Json;
using System.Windows;
using System.Windows.Threading;
using Microsoft.Win32;

namespace LocalDC.Gui;

public partial class MainWindow
{
    private static readonly TimeSpan ClaudeStartTimeout = TimeSpan.FromSeconds(150);
    private string? claudeConfigRevision;
    private string? claudeTunnelRevision;
    private string? claudeProxyRevision;
    private DispatcherTimer? claudeSecretMaskTimer;
    private DispatcherTimer? claudeClipboardClearTimer;
    private uint claudeSecretClipboardSeq;
    private bool claudeSecretRevealed;

    private async Task LoadClaudeFormsAsync()
    {
        if (closing || !vm.ClaudeAvailable) return;
        try
        {
            var cfg = await client.RequestAsync("claude.config.get");
            claudeConfigRevision = GuiState.Value(cfg, "revision");
            if (ClaudeAccessMode is not null) ClaudeAccessMode.SelectedValue = GuiState.Value(cfg, "target", "accessMode") ?? "restricted";
            if (ClaudeToolMode is not null) ClaudeToolMode.SelectedValue = GuiState.Value(cfg, "target", "toolMode") ?? "files";
            if (ClaudeRootPath is not null) ClaudeRootPath.Text = GuiState.Value(cfg, "target", "root") ?? "";

            var proxy = await client.RequestAsync("claude.proxy.get");
            claudeProxyRevision = GuiState.Value(proxy, "revision");
            if (ClaudeProxyEnabled is not null)
                ClaudeProxyEnabled.IsChecked = GuiState.Value(proxy, "mode") == "auto" ? null : proxy.GetProperty("enabled").GetBoolean();
            if (ClaudeProxyAddress is not null) ClaudeProxyAddress.Text = proxy.GetProperty("address").GetString() ?? "";

            var prov = await client.RequestAsync("claude.tunnel.provider.get");
            claudeTunnelRevision = GuiState.Value(prov, "revision");
            if (ClaudeTunnelIssuer is not null) ClaudeTunnelIssuer.Text = GuiState.Value(prov, "issuer") ?? "";
            if (ClaudeTunnelPort is not null) ClaudeTunnelPort.Text = GuiState.Value(prov, "localPort") ?? "18770";
        }
        catch (Exception ex)
        {
            vm.Message = "读取 Claude 配置失败：" + ex.Message;
        }
    }

    private void MaskClaudeOAuthSecret()
    {
        claudeSecretMaskTimer?.Stop();
        claudeSecretRevealed = false;
        if (ClaudeOAuthClientSecret is not null) ClaudeOAuthClientSecret.Text = SecretMask;
        if (ClaudeOAuthRevealBtn is not null) ClaudeOAuthRevealBtn.Content = "显示";
    }

    private void ResetClaudeOAuthCredentialView()
    {
        MaskClaudeOAuthSecret();
        if (ClaudeOAuthClientId is not null) ClaudeOAuthClientId.Text = "点击复制或显示后按需读取";
        claudeClipboardClearTimer?.Stop();
        if (claudeSecretClipboardSeq != 0)
        {
            try { LocalSecretReader.ClearClipboardIfUnchanged(claudeSecretClipboardSeq); } catch { }
            claudeSecretClipboardSeq = 0;
        }
    }

    private async void ClaudeStart_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanStart) return;
        var oauth = ClaudeEnableOAuth?.IsChecked == true;
        var tunnel = ClaudeEnableTunnel?.IsChecked == true;
        if (tunnel) oauth = true;
        var access = vm.Get("claude", "fileAccess", "target", "accessMode");
        var mode = vm.Get("claude", "fileAccess", "target", "toolMode");
        var elevated = access == "full" || mode == "terminal";
        var msg = $"确认启动 Claude 远程 MCP 通道？\n- OAuth 网关：{(oauth ? "开启" : "关闭")}\n- 公网隧道：{(tunnel ? "开启" : "关闭")}";
        if (elevated) msg += "\n\n注意：当前目标包含 Full 或完整终端模式（拥有当前 Windows 用户权限，非 OS 沙箱）。";
        if (!Confirm(msg)) return;
        await Run(() => client.RequestAsync("claude.start", new
        {
            confirmed = true, oauth, tunnel, riskAcknowledged = elevated, startupTimeoutSeconds = 60
        }, ClaudeStartTimeout));
    }

    private async void ClaudeStop_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanStop) return;
        if (!Confirm("确认停止 Claude 通道？不会影响 ChatGPT 或 Gemini。")) return;
        await Run(() => client.RequestAsync("claude.stop", new { confirmed = true }));
    }

    private async void ClaudeRestart_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanStop) return;
        var oauth = ClaudeEnableOAuth?.IsChecked == true;
        var tunnel = ClaudeEnableTunnel?.IsChecked == true;
        if (tunnel) oauth = true;
        if (!Confirm("确认重启 Claude 通道？不会影响 ChatGPT 或 Gemini。")) return;
        await Run(() => client.RequestAsync("claude.restart", new
        {
            confirmed = true, oauth, tunnel, startupTimeoutSeconds = 60
        }, ClaudeStartTimeout));
    }

    private async void ClaudeTunnelCheck_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanStop) return;
        await Run(async () =>
        {
            var res = await client.RequestAsync("claude.tunnel.check");
            vm.Message = res.TryGetProperty("verified", out var v) && v.GetBoolean()
                ? "Claude 公网隧道探测通过（OAuth 元数据与 /mcp 401 校验一致）。"
                : "Claude 公网隧道尚未通过校验，请检查 Cloudflare Route 与本地端口配置。";
        });
    }

    private void ClaudeBrowseRoot_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog { Title = "选择 Claude 独立授权根目录" };
        if (dialog.ShowDialog(this) == true && ClaudeRootPath is not null)
            ClaudeRootPath.Text = dialog.FolderName;
    }

    private async void ClaudeLoadConfig_Click(object sender, RoutedEventArgs e) => await LoadClaudeFormsAsync();

    private async void ClaudeSaveConfig_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanStart || claudeConfigRevision is null) return;
        var accessMode = ClaudeAccessMode?.SelectedValue?.ToString() ?? "restricted";
        var toolMode = ClaudeToolMode?.SelectedValue?.ToString() ?? "files";
        var root = ClaudeRootPath?.Text?.Trim() ?? "";
        if (string.IsNullOrWhiteSpace(root)) { vm.Message = "请先填写 Claude 独立授权根目录。"; return; }
        var elevated = accessMode == "full" || toolMode == "terminal";
        if (!Confirm(elevated
                ? "确认保存 Claude 权限配置？Full 或终端模式拥有当前 Windows 用户权限，非 OS 沙箱。"
                : "确认保存 Claude 权限与模式配置？")) return;
        await Run(async () =>
        {
            var saved = await client.RequestAsync("claude.config.set", new
            {
                confirmed = true, revision = claudeConfigRevision, root, accessMode, toolMode, tools = "all",
                terminal = toolMode == "terminal", riskAcknowledged = elevated
            });
            claudeConfigRevision = GuiState.Value(saved, "revision");
            vm.Message = "Claude 权限与模式已保存。";
        });
    }

    private async void ClaudeSaveTunnel_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanStart || claudeTunnelRevision is null) return;
        var issuer = ClaudeTunnelIssuer?.Text?.Trim() ?? "";
        if (!int.TryParse(ClaudeTunnelPort?.Text?.Trim(), out var port) || port < 1 || port > 65535)
        { vm.Message = "本地回环端口必须是 1–65535。"; return; }
        if (!Confirm("确认保存 Claude Cloudflare Named 隧道配置？")) return;
        await Run(async () =>
        {
            await client.RequestAsync("claude.tunnel.provider.set", new
            {
                confirmed = true, revision = claudeTunnelRevision,
                config = new { schema = 1, provider = "cloudflare-named", issuer, localPort = port }
            });
            await LoadClaudeFormsAsync();
            vm.Message = "Claude 隧道配置已保存。";
        });
    }

    private async void ClaudeSaveCredential_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanStart || ClaudeTunnelSecret is null) return;
        var secret = ClaudeTunnelSecret.Password;
        if (string.IsNullOrWhiteSpace(secret)) { vm.Message = "请先粘贴 Claude Cloudflare Named Tunnel Token。"; return; }
        if (!Confirm("确认以 Windows DPAPI 加密保存 Claude Tunnel Token？")) return;
        try
        {
            await Run(() => client.RequestAsync("claude.tunnel.credential.set", new { confirmed = true, provider = "cloudflare-named", secret }));
            vm.Message = "Claude Tunnel Token 已加密保存。";
        }
        finally { ClaudeTunnelSecret.Clear(); }
    }

    private async void ClaudeClearCredential_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanStart) return;
        if (!Confirm("确认清除 Claude Tunnel Token？")) return;
        await Run(() => client.RequestAsync("claude.tunnel.credential.clear", new { confirmed = true, provider = "cloudflare-named" }));
    }

    private async void ClaudeSaveProxy_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeCanOperate || claudeProxyRevision is null) return;
        var enabled = ClaudeProxyEnabled?.IsChecked == true;
        var mode = enabled ? "manual" : ClaudeProxyEnabled?.IsChecked == null ? "auto" : "direct";
        var input = mode == "auto" ? "" : (ClaudeProxyAddress?.Text?.Trim() ?? "");
        if (!B4Proxy.TryNormalize(input, out var address) || (address is null && (enabled || input.Length > 0)))
        { vm.Message = "请填写本机 HTTP 代理，例如 localhost:8080。"; return; }
        if (!Confirm("保存 Claude 代理设置？下次启动 Claude 时生效。")) return;
        await Run(async () =>
        {
            var saved = await client.RequestAsync("claude.proxy.set", new { confirmed = true, revision = claudeProxyRevision, enabled, address, mode });
            claudeProxyRevision = GuiState.Value(saved, "revision");
            vm.Message = "Claude 代理已保存，下次启动时生效。";
        });
    }

    private async void ClaudeOAuthArmDcr_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeOAuthRunning) return;
        if (!Confirm("确认开启一次性 5 分钟 Claude OAuth 2.1 + DCR 预授权窗口？\n开启后请在 Claude Desktop 完成连接器关联。")) return;
        await Run(() => client.RequestAsync("claude.oauth.arm", new { confirmed = true, allowDynamicClient = true }));
    }

    private async void ClaudeOAuthRevoke_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.ClaudeOAuthRunning) return;
        if (!Confirm("确认撤销全部已颁发的 Claude OAuth 授权？")) return;
        ResetClaudeOAuthCredentialView();
        await Run(() => client.RequestAsync("claude.oauth.revoke", new { confirmed = true }));
    }

    private void ClaudeOAuthCopyId_Click(object sender, RoutedEventArgs e)
    {
        var result = LocalSecretReader.ReadOAuthManual(workspaceRoot, "claude", "claude-hosted");
        if (!result.Ok || result.Credentials is null) { vm.Message = "未能读取 Claude 手动 Client ID（" + result.ErrorCode + "）。DCR 模式无需手动填写。"; return; }
        if (ClaudeOAuthClientId is not null) ClaudeOAuthClientId.Text = result.Credentials.Value.ClientId;
        Clipboard.SetText(result.Credentials.Value.ClientId);
        vm.Message = "已复制 Claude OAuth Client ID。";
    }

    private void ClaudeOAuthReveal_Click(object sender, RoutedEventArgs e)
    {
        if (claudeSecretRevealed) { MaskClaudeOAuthSecret(); return; }
        var result = LocalSecretReader.ReadOAuthManual(workspaceRoot, "claude", "claude-hosted");
        if (!result.Ok || result.Credentials is null) { vm.Message = "未能读取 Claude 手动 Client Secret（" + result.ErrorCode + "）。"; return; }
        if (ClaudeOAuthClientId is not null) ClaudeOAuthClientId.Text = result.Credentials.Value.ClientId;
        if (ClaudeOAuthClientSecret is not null) ClaudeOAuthClientSecret.Text = result.Credentials.Value.ClientSecret;
        if (ClaudeOAuthRevealBtn is not null) ClaudeOAuthRevealBtn.Content = "隐藏";
        claudeSecretRevealed = true;
        claudeSecretMaskTimer ??= new DispatcherTimer { Interval = TimeSpan.FromSeconds(15) };
        claudeSecretMaskTimer.Stop();
        claudeSecretMaskTimer.Tick -= ClaudeSecretMask_Tick;
        claudeSecretMaskTimer.Tick += ClaudeSecretMask_Tick;
        claudeSecretMaskTimer.Start();
    }

    private void ClaudeSecretMask_Tick(object? sender, EventArgs e) => MaskClaudeOAuthSecret();

    private void ClaudeOAuthCopySecret_Click(object sender, RoutedEventArgs e)
    {
        var result = LocalSecretReader.ReadOAuthManual(workspaceRoot, "claude", "claude-hosted");
        if (!result.Ok || result.Credentials is null) { vm.Message = "未能读取 Claude 手动 Client Secret（" + result.ErrorCode + "）。"; return; }
        if (LocalSecretReader.CopySensitiveText(result.Credentials.Value.ClientSecret, out var seq))
        {
            claudeSecretClipboardSeq = seq;
            claudeClipboardClearTimer ??= new DispatcherTimer { Interval = TimeSpan.FromSeconds(30) };
            claudeClipboardClearTimer.Stop();
            claudeClipboardClearTimer.Tick -= ClaudeClipboardClear_Tick;
            claudeClipboardClearTimer.Tick += ClaudeClipboardClear_Tick;
            claudeClipboardClearTimer.Start();
            vm.Message = "已安全复制 Claude Client Secret（30 秒后若未变更将自动清除）。";
        }
    }

    private void ClaudeClipboardClear_Tick(object? sender, EventArgs e)
    {
        claudeClipboardClearTimer?.Stop();
        if (claudeSecretClipboardSeq != 0)
        {
            try { LocalSecretReader.ClearClipboardIfUnchanged(claudeSecretClipboardSeq); } catch { }
            claudeSecretClipboardSeq = 0;
        }
    }
}

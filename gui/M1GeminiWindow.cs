using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

namespace LocalDC.Gui;

public partial class MainWindow
{
    // Includes management preflight, Host startup (60s) and live status readback.
    private static readonly TimeSpan GeminiStartTimeout = TimeSpan.FromSeconds(150);
    private string? geminiConfigRevision;
    private string? geminiTunnelRevision;
    private string? geminiProxyRevision;

    private void ShowGeminiProxy(JsonElement settings)
    {
        geminiProxyRevision = GuiState.Value(settings, "revision");
        GeminiProxyEnabled.IsChecked = GuiState.Value(settings,"mode") == "auto" ? null : settings.GetProperty("enabled").GetBoolean();
        GeminiProxyAddress.Text = settings.GetProperty("address").GetString() ?? "";
        GeminiProxyEditor.IsEnabled = geminiProxyRevision is not null;
    }

    private async void GeminiSaveProxy_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanOperate || geminiProxyRevision is null) return;
        var clear = sender == GeminiClearProxy;
        var enabled = !clear && GeminiProxyEnabled.IsChecked == true;
        var mode = enabled ? "manual" : !clear && GeminiProxyEnabled.IsChecked == null ? "auto" : "direct";
        var input = clear || mode == "auto" ? "" : GeminiProxyAddress.Text.Trim();
        if (!B4Proxy.TryNormalize(input, out var address) ||
            (address is null && (enabled || input.Length > 0)))
        {
            vm.Message = "请填写本机 HTTP 代理，例如 localhost:8080（端口 1–65535）。";
            return;
        }
        if (!Confirm((clear ? "清除 Gemini 代理地址并关闭代理？" : "保存 Gemini 代理设置？") +
                     "\n下次启动 Gemini 时生效，不会重启当前通道。")) return;
        await Run(async () =>
        {
            var saved = await client.RequestAsync("gemini.proxy.set", new
            {
                confirmed = true, revision = geminiProxyRevision, enabled, address, mode
            });
            ShowGeminiProxy(saved);
            vm.Message = "Gemini 代理已保存，下次启动 Gemini 时生效。";
        });
    }

    private async Task LoadGeminiFormsAsync()
    {
        if (closing || !vm.GeminiAvailable) return;
        try
        {
            var cfg = await client.RequestAsync("gemini.config.get");
            geminiConfigRevision = GuiState.Value(cfg, "revision");
            if (GeminiAccessMode is not null) GeminiAccessMode.SelectedValue = GuiState.Value(cfg, "target", "accessMode") ?? "restricted";
            if (GeminiToolMode is not null) GeminiToolMode.SelectedValue = GuiState.Value(cfg, "target", "toolMode") ?? "files";
            if (GeminiRootPath is not null) GeminiRootPath.Text = GuiState.Value(cfg, "target", "root") ?? "";

            ShowGeminiProxy(await client.RequestAsync("gemini.proxy.get"));
            var prov = await client.RequestAsync("gemini.tunnel.provider.get");
            geminiTunnelRevision = GuiState.Value(prov, "revision");
            if (GeminiTunnelProvider is not null) GeminiTunnelProvider.SelectedValue = GuiState.Value(prov, "provider") ?? "cloudflare-named";
            if (GeminiTunnelIssuer is not null) GeminiTunnelIssuer.Text = GuiState.Value(prov, "issuer") ?? "";
            if (GeminiTunnelPort is not null) GeminiTunnelPort.Text = GuiState.Value(prov, "localPort") ?? "18767";
        }
        catch (Exception ex)
        {
            vm.Message = "读取 Gemini 配置失败：" + ex.Message;
        }
    }

    private async void StartAll_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.CanStartAny) return;
        var needChat = vm.CanOperate && vm.CanStart;
        var needGemini = vm.GeminiCanStart;
        var oauth = GeminiEnableOAuth?.IsChecked == true;
        var tunnel = GeminiEnableTunnel?.IsChecked == true;
        if (tunnel) oauth = true;
        var access = vm.Get("gemini", "fileAccess", "target", "accessMode");
        var mode = vm.Get("gemini", "fileAccess", "target", "toolMode");
        var elevated = access == "full" || mode == "terminal";

        var targets = new List<string>();
        if (needChat) targets.Add("ChatGPT (OpenAI)");
        if (needGemini) targets.Add($"Gemini（OAuth={(oauth ? "开" : "关")}，公网隧道={(tunnel ? "开" : "关")}）");
        var prompt = "确认一键启动以下未运行通道？\n- " + string.Join("\n- ", targets);
        if (needGemini && elevated)
            prompt += "\n\n注意：Gemini 目标包含 Full 或完整终端模式（拥有当前 Windows 用户权限，非 OS 沙箱）。";
        if (!Confirm(prompt)) return;

        await Run(async () =>
        {
            if (needChat)
                await Mutate("start", new { confirmed = true });
            if (needGemini)
            {
                await client.RequestAsync("gemini.start", new
                {
                    confirmed = true,
                    oauth,
                    tunnel,
                    riskAcknowledged = elevated,
                    startupTimeoutSeconds = 60
                }, GeminiStartTimeout);
            }
        });
    }

    private async void StopAll_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.CanStopAny) return;
        var needChat = vm.CanOperate && vm.CanStop;
        var needGemini = vm.GeminiCanStop;
        var targets = new List<string>();
        if (needChat) targets.Add("ChatGPT (OpenAI)");
        if (needGemini) targets.Add("Gemini");
        if (!Confirm("确认停止以下正在运行的通道？\n- " + string.Join("\n- ", targets))) return;

        await Run(async () =>
        {
            if (needGemini)
                await client.RequestAsync("gemini.stop", new { confirmed = true });
            if (needChat)
                await Mutate("stop", new { confirmed = true });
        });
    }

    private void ConnectionScope_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (ConnectionScopeSelector?.SelectedItem is not ComboBoxItem item) return;
        var tag = item.Tag?.ToString() ?? "all";
        if (ChatGptConnectionSection is not null)
            ChatGptConnectionSection.Visibility = tag is "all" or "chatgpt" ? Visibility.Visible : Visibility.Collapsed;
        if (GeminiConnectionSection is not null)
            GeminiConnectionSection.Visibility = tag is "all" or "gemini" ? Visibility.Visible : Visibility.Collapsed;
    }

    private void SettingsScope_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (SettingsScopeSelector?.SelectedItem is not ComboBoxItem item) return;
        var tag = item.Tag?.ToString() ?? "all";
        if (ChatGptSettingsSection is not null)
            ChatGptSettingsSection.Visibility = tag is "all" or "chatgpt" ? Visibility.Visible : Visibility.Collapsed;
        if (GeminiSettingsSection is not null)
            GeminiSettingsSection.Visibility = tag is "all" or "gemini" ? Visibility.Visible : Visibility.Collapsed;
        if (SharedSettingsSection is not null)
            SharedSettingsSection.Visibility = tag is "all" or "shared" ? Visibility.Visible : Visibility.Collapsed;
    }

    private void ToolChannel_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (ToolChannelSelector?.SelectedItem is not ComboBoxItem item) return;
        var tag = item.Tag?.ToString() ?? "chatgpt";
        if (ChatGptToolsPanel is not null)
            ChatGptToolsPanel.Visibility = tag == "chatgpt" ? Visibility.Visible : Visibility.Collapsed;
        if (GeminiToolsPanel is not null)
            GeminiToolsPanel.Visibility = tag == "gemini" ? Visibility.Visible : Visibility.Collapsed;
    }

    private async void GeminiStart_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanStart) return;
        var oauth = GeminiEnableOAuth?.IsChecked == true;
        var tunnel = GeminiEnableTunnel?.IsChecked == true;
        if (tunnel) oauth = true;
        var access = vm.Get("gemini", "fileAccess", "target", "accessMode");
        var mode = vm.Get("gemini", "fileAccess", "target", "toolMode");
        var elevated = access == "full" || mode == "terminal";
        var prompt = $"确认启动 Gemini 通道？（OAuth={(oauth ? "开" : "关")}，公网隧道={(tunnel ? "开" : "关")}）";
        if (elevated) prompt += "\n\n注意：当前目标包含 Full 文件权限或完整终端模式，终端命令拥有当前 Windows 用户权限，不是 OS 沙箱。";
        if (!Confirm(prompt)) return;

        await Run(async () =>
        {
            await client.RequestAsync("gemini.start", new
            {
                confirmed = true,
                oauth,
                tunnel,
                riskAcknowledged = elevated,
                startupTimeoutSeconds = 60
            }, GeminiStartTimeout);
        });
    }

    private async void GeminiStop_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanStop) return;
        if (!Confirm("确认停止 Gemini 通道？（不会影响正在运行的 ChatGPT 通道）")) return;
        await Run(() => client.RequestAsync("gemini.stop", new { confirmed = true }));
    }

    private async void GeminiRestart_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanStop) return;
        var access = vm.Get("gemini", "fileAccess", "target", "accessMode");
        var mode = vm.Get("gemini", "fileAccess", "target", "toolMode");
        var elevated = access == "full" || mode == "terminal";
        if (!Confirm("确认重启 Gemini 通道？（不会影响正在运行的 ChatGPT 通道）")) return;
        await Run(() => client.RequestAsync("gemini.restart", new
        {
            confirmed = true,
            riskAcknowledged = elevated,
            startupTimeoutSeconds = 60
        }, GeminiStartTimeout));
    }

    private void GeminiBrowseRoot_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog { Title = "选择 Gemini 独立授权目录" };
        if (dialog.ShowDialog(this) == true && GeminiRootPath is not null)
            GeminiRootPath.Text = dialog.FolderName;
    }

    private async void GeminiLoadConfig_Click(object sender, RoutedEventArgs e)
    {
        await LoadGeminiFormsAsync();
        vm.Message = "已读取 Gemini 当前配置。";
    }

    private async void GeminiSaveConfig_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanOperate) return;
        var accessMode = GeminiAccessMode?.SelectedValue?.ToString() ?? "restricted";
        var toolMode = GeminiToolMode?.SelectedValue?.ToString() ?? "files";
        var root = GeminiRootPath?.Text?.Trim() ?? "";
        var elevated = accessMode == "full" || toolMode == "terminal";
        var prompt = $"保存 Gemini 目标配置：{accessMode} / {toolMode}\n授权目录：{root}";
        if (elevated) prompt += "\n\n风险提示：Full 允许跨本机盘符访问，终端模式具有当前 Windows 用户权限（非 OS 沙箱），且提权后需重新完成 Gemini OAuth 授权。";
        if (!Confirm(prompt)) return;

        await Run(async () =>
        {
            var latest = await client.RequestAsync("gemini.config.get");
            var rev = geminiConfigRevision ?? GuiState.Value(latest, "revision");
            await client.RequestAsync("gemini.config.set", new
            {
                confirmed = true,
                revision = rev,
                accessMode,
                toolMode,
                root,
                tools = "all",
                riskAcknowledged = elevated
            });
            await LoadGeminiFormsAsync();
        });
    }

    private async void GeminiSaveTunnel_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanOperate) return;
        var provider = GeminiTunnelProvider?.SelectedValue?.ToString() ?? "cloudflare-named";
        var issuerText = GeminiTunnelIssuer?.Text?.Trim();
        int? localPort = int.TryParse(GeminiTunnelPort?.Text?.Trim(), out var parsedPort) ? parsedPort : null;
        var resetAuth = GeminiResetAuth?.IsChecked == true;

        var cfg = new Dictionary<string, object?> { ["schema"] = 1, ["provider"] = provider };
        if (!string.IsNullOrWhiteSpace(issuerText)) cfg["issuer"] = issuerText;
        if (provider == "cloudflare-named" && localPort.HasValue) cfg["localPort"] = localPort.Value;

        var prompt = $"保存 Gemini 隧道配置：提供商={provider}，Issuer={issuerText ?? "自动发现"}";
        if (resetAuth) prompt += "\n已勾选「重置已有 OAuth 授权」，保存后需在 Gemini 网页重新关联。";
        if (!Confirm(prompt)) return;

        await Run(async () =>
        {
            var latest = await client.RequestAsync("gemini.tunnel.provider.get");
            var rev = geminiTunnelRevision ?? GuiState.Value(latest, "revision");
            await client.RequestAsync("gemini.tunnel.provider.set", new
            {
                confirmed = true,
                revision = rev,
                resetAuth,
                riskAcknowledged = resetAuth,
                config = cfg
            });
            await LoadGeminiFormsAsync();
        });
    }

    private async void GeminiSaveCredential_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanOperate || GeminiTunnelSecret is null) return;
        var provider = GeminiTunnelProvider?.SelectedValue?.ToString() ?? "cloudflare-named";
        var secret = GeminiTunnelSecret.Password;
        if (string.IsNullOrWhiteSpace(secret))
        {
            vm.Message = "请先输入隧道凭据 Token，再点击保存。";
            return;
        }
        if (!Confirm($"确认将 {provider} 的隧道凭据以 Windows DPAPI 加密保存至 Gemini 实例？（不会回显明文）")) return;

        await Run(async () =>
        {
            await client.RequestAsync("gemini.tunnel.credential.set", new
            {
                confirmed = true,
                provider,
                secret
            });
            GeminiTunnelSecret.Clear();
        });
    }

    private async void GeminiClearCredential_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanOperate) return;
        var provider = GeminiTunnelProvider?.SelectedValue?.ToString() ?? "cloudflare-named";
        if (!Confirm($"确认清除 {provider} 已保存的 Gemini 隧道 DPAPI 凭据？")) return;
        await Run(() => client.RequestAsync("gemini.tunnel.credential.clear", new { confirmed = true, provider }));
    }

    private async void GeminiTunnelCheck_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiCanStop) return;
        await Run(async () =>
        {
            var res = await client.RequestAsync("gemini.tunnel.check", timeout: TimeSpan.FromSeconds(45));
            var verified = GuiState.Value(res, "verified") == "True";
            vm.Message = verified
                ? "Gemini 公网隧道探测通过（OAuth 元数据与 /mcp 401 校验一致）。"
                : "Gemini 公网隧道尚未通过校验，请检查 Cloudflare Route 与本地端口配置。";
        });
    }

    private async void GeminiOAuthRegister_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiOAuthRunning || GeminiOAuthCallback is null) return;
        var callbackUrl = GeminiOAuthCallback.Text.Trim();
        if (string.IsNullOrWhiteSpace(callbackUrl))
        {
            vm.Message = "请输入 Gemini 官方页面提供的精确 Google OAuth 回调 URL。";
            return;
        }
        if (!Confirm("确认注册该 Google OAuth 回调地址至当前 Gemini 实例？")) return;
        await Run(() => client.RequestAsync("gemini.oauth.register", new { confirmed = true, callbackUrl }));
    }

    private async void GeminiOAuthArm_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiOAuthRunning) return;
        if (!Confirm("确认开启一次性 5 分钟 Gemini OAuth 预授权窗口？")) return;
        await Run(() => client.RequestAsync("gemini.oauth.arm", new { confirmed = true }));
    }

    private async void GeminiOAuthRevoke_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.GeminiOAuthRunning) return;
        if (!Confirm("确认撤销全部已颁发的 Gemini OAuth Access/Refresh 授权？")) return;
        await Run(() => client.RequestAsync("gemini.oauth.revoke", new { confirmed = true }));
    }
}

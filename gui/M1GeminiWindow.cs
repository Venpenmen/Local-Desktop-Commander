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
        var geminiOauth = GeminiEnableOAuth?.IsChecked == true;
        var geminiTunnel = GeminiEnableTunnel?.IsChecked == true;
        if (geminiTunnel) geminiOauth = true;
        var geminiInitialized = string.Equals(vm.Get("gemini", "initialized"), "true", StringComparison.OrdinalIgnoreCase);
        var geminiIssuerConfigured = !string.IsNullOrWhiteSpace(vm.Get("gemini", "tunnel", "issuer")) ||
                                     !string.IsNullOrWhiteSpace(GeminiTunnelIssuer?.Text);
        var needGemini = vm.GeminiCanStart && geminiInitialized && (!geminiOauth || geminiIssuerConfigured);
        var geminiAccess = vm.Get("gemini", "fileAccess", "target", "accessMode");
        var geminiMode = vm.Get("gemini", "fileAccess", "target", "toolMode");
        var geminiElevated = geminiAccess == "full" || geminiMode == "terminal";

        var claudeOauth = ClaudeEnableOAuth?.IsChecked == true;
        var claudeTunnel = ClaudeEnableTunnel?.IsChecked == true;
        if (claudeTunnel) claudeOauth = true;
        var claudeInitialized = string.Equals(vm.Get("claude", "initialized"), "true", StringComparison.OrdinalIgnoreCase);
        var claudeIssuerConfigured = !string.IsNullOrWhiteSpace(vm.Get("claude", "tunnel", "issuer")) ||
                                     !string.IsNullOrWhiteSpace(ClaudeTunnelIssuer?.Text);
        var needClaude = vm.ClaudeCanStart && claudeInitialized && (!claudeOauth || claudeIssuerConfigured);
        var claudeAccess = vm.Get("claude", "fileAccess", "target", "accessMode");
        var claudeMode = vm.Get("claude", "fileAccess", "target", "toolMode");
        var claudeElevated = claudeAccess == "full" || claudeMode == "terminal";

        var targets = new List<string>();
        var skipped = new List<string>();
        if (needChat) targets.Add("ChatGPT (OpenAI)");
        if (needGemini) targets.Add($"Gemini（OAuth={(geminiOauth ? "开" : "关")}，公网隧道={(geminiTunnel ? "开" : "关")}）");
        else if (vm.GeminiCanStart) skipped.Add("Gemini（尚未初始化或未配置公网 Issuer）");
        if (needClaude) targets.Add($"Claude（OAuth={(claudeOauth ? "开" : "关")}，公网隧道={(claudeTunnel ? "开" : "关")}）");
        else if (vm.ClaudeCanStart) skipped.Add("Claude（尚未初始化或未配置公网 Issuer）");

        if (targets.Count == 0)
        {
            vm.Message = skipped.Count > 0
                ? "没有已配置且可启动的通道。已跳过：" + string.Join("；", skipped)
                : "没有已配置且可启动的通道。";
            return;
        }

        var prompt = "确认一键启动以下未运行通道？\n- " + string.Join("\n- ", targets);
        if (skipped.Count > 0)
            prompt += "\n\n以下未配置通道将自动跳过：\n- " + string.Join("\n- ", skipped);
        if ((needGemini && geminiElevated) || (needClaude && claudeElevated))
            prompt += "\n\n注意：目标包含 Full 或完整终端模式（拥有当前 Windows 用户权限，非 OS 沙箱）。";
        if (!Confirm(prompt)) return;

        await Run(async () =>
        {
            var failures = new List<string>();
            if (needChat)
            {
                try { await Mutate("start", new { confirmed = true }); }
                catch (Exception ex) { failures.Add("ChatGPT: " + ex.Message); }
            }
            if (needGemini)
            {
                try
                {
                    await client.RequestAsync("gemini.start", new
                    {
                        confirmed = true,
                        oauth = geminiOauth,
                        tunnel = geminiTunnel,
                        riskAcknowledged = geminiElevated,
                        startupTimeoutSeconds = 60
                    }, GeminiStartTimeout);
                }
                catch (Exception ex) { failures.Add("Gemini: " + ex.Message); }
            }
            if (needClaude)
            {
                try
                {
                    await client.RequestAsync("claude.start", new
                    {
                        confirmed = true,
                        oauth = claudeOauth,
                        tunnel = claudeTunnel,
                        riskAcknowledged = claudeElevated,
                        startupTimeoutSeconds = 60
                    }, GeminiStartTimeout);
                }
                catch (Exception ex) { failures.Add("Claude: " + ex.Message); }
            }
            if (failures.Count > 0)
                throw new InvalidOperationException("部分通道启动失败：" + string.Join("；", failures));
        });
    }

    private async void StopAll_Click(object sender, RoutedEventArgs e)
    {
        if (!vm.CanStopAny) return;
        var needChat = vm.CanOperate && vm.CanStop;
        var needGemini = vm.GeminiCanStop;
        var needClaude = vm.ClaudeCanStop;
        var targets = new List<string>();
        if (needChat) targets.Add("ChatGPT (OpenAI)");
        if (needGemini) targets.Add("Gemini");
        if (needClaude) targets.Add("Claude");
        if (!Confirm("确认停止以下正在运行的通道？\n- " + string.Join("\n- ", targets))) return;

        await Run(async () =>
        {
            var failures = new List<string>();
            if (needClaude)
            {
                try { await client.RequestAsync("claude.stop", new { confirmed = true }); }
                catch (Exception ex) { failures.Add("Claude: " + ex.Message); }
            }
            if (needGemini)
            {
                try { await client.RequestAsync("gemini.stop", new { confirmed = true }); }
                catch (Exception ex) { failures.Add("Gemini: " + ex.Message); }
            }
            if (needChat)
            {
                try { await Mutate("stop", new { confirmed = true }); }
                catch (Exception ex) { failures.Add("ChatGPT: " + ex.Message); }
            }
            if (failures.Count > 0)
                throw new InvalidOperationException("部分通道未能停止，请核对实际状态：" + string.Join("；", failures));
        });
    }

    private void ConfigScope_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (ConfigScopeSelector?.SelectedItem is not ComboBoxItem item) return;
        var tag = item.Tag?.ToString() ?? "chatgpt";
        if (tag != "gemini") MaskGeminiOAuthSecret();
        if (tag != "claude") MaskClaudeOAuthSecret();
        if (ChatGptConfigPanel is not null)
            ChatGptConfigPanel.Visibility = tag == "chatgpt" ? Visibility.Visible : Visibility.Collapsed;
        if (GeminiConfigPanel is not null)
            GeminiConfigPanel.Visibility = tag == "gemini" ? Visibility.Visible : Visibility.Collapsed;
        if (ClaudeConfigPanel is not null)
            ClaudeConfigPanel.Visibility = tag == "claude" ? Visibility.Visible : Visibility.Collapsed;
        if (SharedConfigPanel is not null)
            SharedConfigPanel.Visibility = tag == "shared" ? Visibility.Visible : Visibility.Collapsed;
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

    private const string SecretMask = "••••••••••••••••••••••";
    private System.Windows.Threading.DispatcherTimer? geminiSecretMaskTimer;
    private System.Windows.Threading.DispatcherTimer? geminiClipboardClearTimer;
    private uint geminiSecretClipboardSeq;
    private bool geminiSecretRevealed;

    private void MaskGeminiOAuthSecret()
    {
        geminiSecretMaskTimer?.Stop();
        geminiSecretRevealed = false;
        if (GeminiOAuthClientSecret is not null) GeminiOAuthClientSecret.Text = SecretMask;
        if (GeminiOAuthRevealBtn is not null) GeminiOAuthRevealBtn.Content = "显示";
    }

    private void ResetGeminiOAuthCredentialView()
    {
        MaskGeminiOAuthSecret();
        if (GeminiOAuthClientId is not null) GeminiOAuthClientId.Text = "点击复制或显示后按需读取";
        ClearGeminiSecretClipboardNow();
    }

    private void ClearGeminiSecretClipboardNow()
    {
        geminiClipboardClearTimer?.Stop();
        if (geminiSecretClipboardSeq != 0)
        {
            try { LocalSecretReader.ClearClipboardIfUnchanged(geminiSecretClipboardSeq); } catch { }
            geminiSecretClipboardSeq = 0;
        }
    }

    private void ScheduleGeminiClipboardClear()
    {
        geminiClipboardClearTimer ??= new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(30) };
        geminiClipboardClearTimer.Stop();
        geminiClipboardClearTimer.Tick -= GeminiClipboardClear_Tick;
        geminiClipboardClearTimer.Tick += GeminiClipboardClear_Tick;
        geminiClipboardClearTimer.Start();
    }

    private void GeminiClipboardClear_Tick(object? sender, EventArgs e)
    {
        geminiClipboardClearTimer?.Stop();
        if (geminiSecretClipboardSeq != 0)
        {
            try
            {
                var cleared = LocalSecretReader.ClearClipboardIfUnchanged(geminiSecretClipboardSeq);
                if (cleared && GeminiOAuthSecretHint is not null)
                    GeminiOAuthSecretHint.Text = "已按 30 秒策略清除未变更的剪贴板凭据。";
            }
            catch { }
            geminiSecretClipboardSeq = 0;
        }
    }

    private void GeminiSecretMask_Tick(object? sender, EventArgs e) => MaskGeminiOAuthSecret();

    private void GeminiOAuthCopyId_Click(object sender, RoutedEventArgs e)
    {
        var result = LocalSecretReader.ReadOAuthManual(workspaceRoot, "gemini", "gemini-hosted");
        if (!result.Ok || result.Credentials is null)
        {
            vm.Message = "未能读取 OAuth Client ID（原因码：" + result.ErrorCode + "）。请确认已注册回调。";
            return;
        }
        if (GeminiOAuthClientId is not null) GeminiOAuthClientId.Text = result.Credentials.Value.ClientId;
        Clipboard.SetText(result.Credentials.Value.ClientId);
        vm.Message = "已复制 Gemini OAuth Client ID。";
    }

    private void GeminiOAuthReveal_Click(object sender, RoutedEventArgs e)
    {
        if (geminiSecretRevealed)
        {
            MaskGeminiOAuthSecret();
            return;
        }
        var result = LocalSecretReader.ReadOAuthManual(workspaceRoot, "gemini", "gemini-hosted");
        if (!result.Ok || result.Credentials is null)
        {
            vm.Message = "未能读取 OAuth Client Secret（原因码：" + result.ErrorCode + "）。请确认已注册回调。";
            return;
        }
        if (GeminiOAuthClientId is not null) GeminiOAuthClientId.Text = result.Credentials.Value.ClientId;
        if (GeminiOAuthClientSecret is not null) GeminiOAuthClientSecret.Text = result.Credentials.Value.ClientSecret;
        if (GeminiOAuthRevealBtn is not null) GeminiOAuthRevealBtn.Content = "隐藏";
        geminiSecretRevealed = true;
        geminiSecretMaskTimer ??= new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(15) };
        geminiSecretMaskTimer.Stop();
        geminiSecretMaskTimer.Tick -= GeminiSecretMask_Tick;
        geminiSecretMaskTimer.Tick += GeminiSecretMask_Tick;
        geminiSecretMaskTimer.Start();
        if (GeminiOAuthSecretHint is not null)
            GeminiOAuthSecretHint.Text = "Secret 已临时显示（15 秒后自动重新掩码；失焦/切页/最小化/锁屏立即隐藏）。";
    }

    private void GeminiOAuthCopySecret_Click(object sender, RoutedEventArgs e)
    {
        var result = LocalSecretReader.ReadOAuthManual(workspaceRoot, "gemini", "gemini-hosted");
        if (!result.Ok || result.Credentials is null)
        {
            vm.Message = "未能读取 OAuth Client Secret（原因码：" + result.ErrorCode + "）。请确认已注册回调。";
            return;
        }
        if (GeminiOAuthClientId is not null) GeminiOAuthClientId.Text = result.Credentials.Value.ClientId;
        if (LocalSecretReader.CopySensitiveText(result.Credentials.Value.ClientSecret, out var seq))
        {
            geminiSecretClipboardSeq = seq;
            ScheduleGeminiClipboardClear();
            vm.Message = "已安全复制 Client Secret（已排除剪贴板历史/云同步，30 秒后若未变更将自动清除）。";
            if (GeminiOAuthSecretHint is not null)
                GeminiOAuthSecretHint.Text = "Client Secret 已复制，未在界面显示明文；约 30 秒后若剪贴板未变更将自动清除。";
        }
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
        ResetGeminiOAuthCredentialView();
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
        ResetGeminiOAuthCredentialView();
        await Run(() => client.RequestAsync("gemini.oauth.revoke", new { confirmed = true }));
    }
}

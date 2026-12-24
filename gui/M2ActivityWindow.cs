using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using Microsoft.Win32;

namespace LocalDC.Gui;

public partial class MainWindow
{
    private readonly M2ActivityCenter activityCenter = new();
    private readonly SemaphoreSlim activityGate = new(1, 1);
    private readonly DispatcherTimer activityTimer = new() { Interval = TimeSpan.FromMilliseconds(800) };
    private List<string> verifiedObservabilityDirs = new();
    private DateTime lastDirDiscoveryUtc = DateTime.MinValue;
    private string? lastObservedGeminiState;
    private string? lastObservedClaudeState;

    private bool IsActivityTabSelected => ReferenceEquals(Pages?.SelectedItem, ActivityTab);

    private void InitializeM2()
    {
        activityCenter.BindPreferences();
        ActivityPanel.DataContext = activityCenter;
        Pages.SelectionChanged += async (sender, args) =>
        {
            if (args.Source != Pages) return;
            if (IsActivityTabSelected)
            {
                await FetchActivityAsync(forceApi: verifiedObservabilityDirs.Count == 0);
                activityTimer.Start();
            }
            else
            {
                activityTimer.Stop();
            }
        };
        activityTimer.Tick += async (_, _) =>
        {
            if (closing || WindowState == WindowState.Minimized || !IsActivityTabSelected || !activityCenter.AutoRefresh) return;
            var geminiState = vm.Get("gemini", "state");
            var claudeState = vm.Get("claude", "state");
            var stateChanged = !string.Equals(geminiState, lastObservedGeminiState, StringComparison.Ordinal) ||
                               !string.Equals(claudeState, lastObservedClaudeState, StringComparison.Ordinal);
            var discoveryDue = stateChanged || (DateTime.UtcNow - lastDirDiscoveryUtc).TotalSeconds >= 5;
            if (verifiedObservabilityDirs.Count > 0)
            {
                if (discoveryDue)
                    await SyncObservabilityDirsAsync(geminiState, claudeState);
                if (activityCenter.TryReadDirectIncremental(verifiedObservabilityDirs))
                    return;
            }
            await FetchActivityAsync(forceApi: true);
        };
        Closed += (_, _) => activityTimer.Stop();
    }

    private static List<string> ExtractObservabilityDirs(System.Text.Json.JsonElement result)
    {
        var dirs = new List<string>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (result.TryGetProperty("observabilityDirs", out var dirsProp) && dirsProp.ValueKind == System.Text.Json.JsonValueKind.Array)
        {
            foreach (var item in dirsProp.EnumerateArray())
            {
                var s = item.GetString();
                if (!string.IsNullOrWhiteSpace(s) && seen.Add(s)) dirs.Add(s);
            }
        }
        if (dirs.Count == 0 && result.TryGetProperty("observabilityDir", out var dirProp) && dirProp.ValueKind == System.Text.Json.JsonValueKind.String)
        {
            var s = dirProp.GetString();
            if (!string.IsNullOrWhiteSpace(s) && seen.Add(s)) dirs.Add(s);
        }
        return dirs;
    }

    private async Task SyncObservabilityDirsAsync(string? geminiState, string? claudeState)
    {
        if (closing || !vm.Fresh || vm.Busy || !activityGate.Wait(0)) return;
        try
        {
            lastObservedGeminiState = geminiState;
            lastObservedClaudeState = claudeState;
            lastDirDiscoveryUtc = DateTime.UtcNow;
            var result = await client.RequestAsync("trace.query", new { dirsOnly = true }, timeout: TimeSpan.FromSeconds(10));
            if (closing) return;
            var discovered = ExtractObservabilityDirs(result);
            if (discovered.Count > 0)
                verifiedObservabilityDirs = discovered;
        }
        catch (Exception)
        {
            // Keep existing verified directories; incremental reading continues uninterrupted.
        }
        finally
        {
            activityGate.Release();
        }
    }

    private async Task FetchActivityAsync(bool forceApi)
    {
        if (closing || !vm.Fresh || vm.Busy || !activityGate.Wait(0)) return;
        try
        {
            if (!forceApi && verifiedObservabilityDirs.Count > 0 &&
                activityCenter.TryReadDirectIncremental(verifiedObservabilityDirs))
            {
                return;
            }
            var result = await client.RequestAsync("trace.query", new { limit = 200 }, timeout: TimeSpan.FromSeconds(18));
            if (closing) return;
            lastObservedGeminiState = vm.Get("gemini", "state");
            lastObservedClaudeState = vm.Get("claude", "state");
            lastDirDiscoveryUtc = DateTime.UtcNow;
            var dirs = ExtractObservabilityDirs(result);
            if (dirs.Count > 0) verifiedObservabilityDirs = dirs;
            activityCenter.ApplyApiResponse(result);
        }
        catch (Exception)
        {
            activityCenter.StatusText = "调用观测读取失败。请确认实例处于有效状态或点击刷新重试。";
        }
        finally
        {
            activityGate.Release();
        }
    }

    private void ActivityFilter_Changed(object sender, SelectionChangedEventArgs e)
    {
        if (ActivityProviderFilter?.SelectedItem is ComboBoxItem prov)
            activityCenter.ProviderFilter = prov.Content?.ToString() ?? "全部";
        if (ActivityStatusFilter?.SelectedItem is ComboBoxItem st)
            activityCenter.StatusFilter = st.Content?.ToString() ?? "全部";
    }

    private void ActivitySearch_Changed(object sender, TextChangedEventArgs e)
    {
        if (ActivitySearch is not null) activityCenter.Search = ActivitySearch.Text;
    }

    private async void ActivityRefresh_Click(object sender, RoutedEventArgs e) => await FetchActivityAsync(forceApi: true);

    private void ActivityModeToggle_Click(object sender, RoutedEventArgs e)
    {
        activityCenter.IsAdvancedMode = !activityCenter.IsAdvancedMode;
    }

    private void ActivityViewToggle_Click(object sender, RoutedEventArgs e)
    {
        activityCenter.IsTimelineView = !activityCenter.IsTimelineView;
    }

    private void ActivityEngineToggle_Click(object sender, RoutedEventArgs e)
    {
        activityCenter.IsEnginePanelExpanded = !activityCenter.IsEnginePanelExpanded;
    }

    private void ActivityFilterByExecutionTag_Click(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement fe && fe.Tag is string execId && !string.IsNullOrWhiteSpace(execId))
            activityCenter.FilterByExecution(execId);
    }

    private void ActivityClearExecutionFilter_Click(object sender, RoutedEventArgs e)
    {
        activityCenter.ClearExecutionFilter();
    }

    private void ActivityCopy_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            Clipboard.SetText(activityCenter.ExportText);
            activityCenter.StatusText = $"已复制 {activityCenter.Rows.Count} 条脱敏调用记录。";
        }
        catch { activityCenter.StatusText = "剪贴板不可用，请使用脱敏导出。"; }
    }

    private void ActivityExport_Click(object sender, RoutedEventArgs e)
    {
        if (activityCenter.Rows.Count == 0) { activityCenter.StatusText = "没有可导出的调用记录。"; return; }
        var picker = new SaveFileDialog
        {
            Title = "导出脱敏调用记录",
            FileName = "LocalDC-activity-redacted.txt",
            Filter = "文本文件 (*.txt)|*.txt",
            AddExtension = true,
            OverwritePrompt = true
        };
        if (picker.ShowDialog(this) != true) return;
        try
        {
            File.WriteAllText(picker.FileName, activityCenter.ExportText, new UTF8Encoding(false));
            activityCenter.StatusText = $"已导出 {activityCenter.Rows.Count} 条脱敏调用记录。";
        }
        catch { activityCenter.StatusText = "调用记录导出失败，请检查目标文件权限。"; }
    }
}

using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using Microsoft.Win32;

namespace LocalDC.Setup;

public enum ThemeChoice { System, Light, Dark }

public static class ThemeManager
{
    private const int DwmwaUseImmersiveDarkMode = 20;
    private sealed record Preferences(string Theme);
    private static readonly string SettingsPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "LocalDC", "gui-preferences.json");
    private static bool subscribed;

    public static ThemeChoice Choice { get; private set; } = ThemeChoice.System;
    public static bool IsDark { get; private set; }

    private static readonly Dictionary<string, (string Light, string Dark)> Palette = new()
    {
        ["PageBackground"] = ("#F2F5F9", "#171D26"),
        ["Surface"] = ("#FFFFFF", "#242D39"),
        ["SurfaceAlt"] = ("#F7F9FC", "#2D3746"),
        ["TextPrimary"] = ("#243248", "#EDF2F8"),
        ["TextSecondary"] = ("#627187", "#ACBACB"),
        ["Border"] = ("#CFD8E3", "#3A4758"),
        ["AccentFill"] = ("#2863B2", "#3F78C7"),
        ["AccentText"] = ("#FFFFFF", "#FFFFFF"),
        ["MutedFill"] = ("#E8EEF6", "#303C4B"),
        ["Danger"] = ("#BF4646", "#F39B9B"),
        ["LogBackground"] = ("#F7F9FC", "#12171F"),
        ["LogForeground"] = ("#243248", "#D8E1EC"),
        ["InputBackground"] = ("#FFFFFF", "#1B222C"),
        ["TabHover"] = ("#E9EFF7", "#323F50"),
    };

    public static void Initialize()
    {
        Choice = ThemeChoice.System;
        try
        {
            if (File.Exists(SettingsPath))
            {
                var saved = JsonSerializer.Deserialize<Preferences>(File.ReadAllText(SettingsPath));
                if (Enum.TryParse<ThemeChoice>(saved?.Theme, true, out var mode) && Enum.IsDefined(mode))
                    Choice = mode;
            }
        }
        catch { Choice = ThemeChoice.System; }

        if (!subscribed)
        {
            SystemEvents.UserPreferenceChanged += (_, _) =>
                Application.Current?.Dispatcher.BeginInvoke(new Action(() =>
                {
                    if (Choice == ThemeChoice.System) Apply();
                }));
            subscribed = true;
        }
        Apply();
    }

    public static void SetChoice(ThemeChoice choice)
    {
        if (!Enum.IsDefined(choice)) return;
        Choice = choice;
        Apply();
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(SettingsPath)!);
            var temp = SettingsPath + ".tmp";
            File.WriteAllText(temp, JsonSerializer.Serialize(new Preferences(choice.ToString())));
            File.Move(temp, SettingsPath, true);
        }
        catch { }
    }

    private static bool SystemDark()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(
                @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
            var value = key?.GetValue("AppsUseLightTheme");
            return value is int n && n == 0;
        }
        catch { return false; }
    }

    public static void Apply()
    {
        IsDark = Choice == ThemeChoice.Dark || (Choice == ThemeChoice.System && SystemDark());
        if (Application.Current is not { } app) return;
        foreach (var pair in Palette)
        {
            var color = (Color)ColorConverter.ConvertFromString(IsDark ? pair.Value.Dark : pair.Value.Light);
            app.Resources[pair.Key] = new SolidColorBrush(color);
        }
        foreach (Window win in app.Windows)
            ApplyWindowChrome(win);
    }

    public static void ApplyWindowChrome(Window window)
    {
        try
        {
            var hwnd = new WindowInteropHelper(window).Handle;
            if (hwnd == IntPtr.Zero) return;
            var dark = IsDark ? 1 : 0;
            _ = DwmSetWindowAttribute(hwnd, DwmwaUseImmersiveDarkMode, ref dark, sizeof(int));
        }
        catch { }
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
}

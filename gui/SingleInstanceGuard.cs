using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

namespace LocalDC.Gui;

/// <summary>
/// Per-instance single-instance guard, foreground window activation, and lightweight startup preflight.
/// </summary>
internal sealed class SingleInstanceGuard : IDisposable
{
    private const int SwRestore = 9;
    private readonly Mutex mutex;
    private bool ownsMutex;

    private SingleInstanceGuard(Mutex mutex, bool ownsMutex)
    {
        this.mutex = mutex;
        this.ownsMutex = ownsMutex;
    }

    public static string? ResolveWorkspaceRoot(string[] args)
    {
        var rootArg = Array.IndexOf(args, "--root");
        DirectoryInfo? dir;
        if (rootArg >= 0)
        {
            if (rootArg == args.Length - 1) return null;
            dir = new DirectoryInfo(Path.GetFullPath(args[rootArg + 1]));
        }
        else
        {
            dir = new DirectoryInfo(AppContext.BaseDirectory);
            while (dir is not null && !File.Exists(Path.Combine(dir.FullName, "management", "LDC-CLI.ps1")))
                dir = dir.Parent;
        }
        return dir?.FullName;
    }

    public static string? CheckPreflight(string? workspaceRoot)
    {
        if (string.IsNullOrWhiteSpace(workspaceRoot) ||
            !File.Exists(Path.Combine(workspaceRoot, "management", "LDC-CLI.ps1")))
        {
            return "找不到目标工作区管理接口（management\\LDC-CLI.ps1）。\n\n如果直接运行独立包，请使用 --root <安装目录> 参数启动，或通过 LocalDC-Setup.exe 修复快捷方式。";
        }

        if (File.Exists(Path.Combine(workspaceRoot, ".ldc-maintenance.json")))
        {
            return "检测到上次更新或维护操作未正常完成（.ldc-maintenance.json）。\n\n请先使用同一版本安装包运行 Update-LDC-GUI.cmd 或 LocalDC-Setup.exe 完成恢复，再重新启动 Local Desktop Commander。";
        }

        return null;
    }

    public static bool TryAcquire(string workspaceRoot, out SingleInstanceGuard? guard)
    {
        var canonical = Path.GetFullPath(workspaceRoot).TrimEnd('\\', '/').ToUpperInvariant();
        var hashBytes = SHA256.HashData(Encoding.UTF8.GetBytes(canonical));
        var hashHex = Convert.ToHexString(hashBytes);
        var mutexName = $"Local\\LDC-GUI-{hashHex}";

        var mutex = new Mutex(false, mutexName);
        bool acquired;
        try
        {
            acquired = mutex.WaitOne(0, false);
        }
        catch (AbandonedMutexException)
        {
            acquired = true;
        }

        if (acquired)
        {
            guard = new SingleInstanceGuard(mutex, true);
            return true;
        }

        mutex.Dispose();
        ActivateExistingWindow();
        guard = null;
        return false;
    }

    private static void ActivateExistingWindow()
    {
        try
        {
            var currentPid = Environment.ProcessId;
            var currentPath = Environment.ProcessPath;
            foreach (var proc in Process.GetProcessesByName("LocalDC.Gui"))
            {
                using (proc)
                {
                    if (proc.Id == currentPid) continue;
                    var hwnd = proc.MainWindowHandle;
                    if (hwnd == IntPtr.Zero) continue;

                    var sameBinary = false;
                    try
                    {
                        var otherPath = proc.MainModule?.FileName;
                        if (!string.IsNullOrEmpty(currentPath) && !string.IsNullOrEmpty(otherPath))
                            sameBinary = string.Equals(Path.GetFullPath(otherPath), Path.GetFullPath(currentPath), StringComparison.OrdinalIgnoreCase);
                    }
                    catch
                    {
                        // Access denied or exited; fall back to title prefix match.
                    }

                    if (!sameBinary && !proc.MainWindowTitle.StartsWith("Local Desktop Commander", StringComparison.OrdinalIgnoreCase))
                        continue;

                    ShowWindow(hwnd, SwRestore);
                    SetForegroundWindow(hwnd);
                    break;
                }
            }
        }
        catch
        {
            // Best-effort foreground activation; never block exit.
        }
    }

    public void Dispose()
    {
        if (ownsMutex)
        {
            try { mutex.ReleaseMutex(); } catch { }
            ownsMutex = false;
        }
        mutex.Dispose();
    }

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);
}

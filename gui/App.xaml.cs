using System.Windows;

namespace LocalDC.Gui;

public partial class App : Application
{
    private SingleInstanceGuard? singleInstanceGuard;

    protected override void OnStartup(StartupEventArgs e)
    {
        ThemeManager.Initialize();

        var args = Environment.GetCommandLineArgs();
        var allowMultiple = Array.IndexOf(args, "--allow-multiple") >= 0;
        if (!allowMultiple)
        {
            var workspaceRoot = SingleInstanceGuard.ResolveWorkspaceRoot(args);
            var preflightError = SingleInstanceGuard.CheckPreflight(workspaceRoot);
            if (preflightError is not null)
            {
                MessageBox.Show(preflightError, "Local Desktop Commander 启动检查", MessageBoxButton.OK, MessageBoxImage.Warning);
                Shutdown(workspaceRoot is not null && System.IO.File.Exists(System.IO.Path.Combine(workspaceRoot, ".ldc-maintenance.json")) ? 2 : 1);
                return;
            }

            if (workspaceRoot is not null && !SingleInstanceGuard.TryAcquire(workspaceRoot, out singleInstanceGuard))
            {
                Shutdown(0);
                return;
            }
        }

        base.OnStartup(e);
    }

    protected override void OnExit(ExitEventArgs e)
    {
        singleInstanceGuard?.Dispose();
        singleInstanceGuard = null;
        base.OnExit(e);
    }
}


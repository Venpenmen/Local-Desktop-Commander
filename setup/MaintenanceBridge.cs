using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Text;

namespace LocalDC.Setup;

internal static class MaintenanceBridge
{
    public static async Task<int> RunScriptAsync(string scriptBody, Action<string> onOutput, CancellationToken ct = default)
    {
        var tempScript = Path.Combine(Path.GetTempPath(), $"ldc-setup-{Guid.NewGuid():N}.ps1");
        await File.WriteAllTextAsync(tempScript, scriptBody, new UTF8Encoding(true), ct);
        try
        {
            var psExe = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
            var psi = new ProcessStartInfo(psExe)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };
            foreach (var arg in new[] { "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", tempScript })
                psi.ArgumentList.Add(arg);

            using var proc = Process.Start(psi) ?? throw new IOException("无法启动 PowerShell 维护子进程");
            proc.OutputDataReceived += (_, e) => { if (e.Data is not null) onOutput(e.Data); };
            proc.ErrorDataReceived += (_, e) => { if (e.Data is not null) onOutput("[ERR] " + e.Data); };
            proc.BeginOutputReadLine();
            proc.BeginErrorReadLine();
            await proc.WaitForExitAsync(ct);
            return proc.ExitCode;
        }
        finally
        {
            try { File.Delete(tempScript); } catch { }
        }
    }

    public static string? ExtractMaintenanceScriptFromZip(string zipPath, out string? tempDir)
    {
        tempDir = null;
        if (!File.Exists(zipPath)) return null;
        using var zip = ZipFile.OpenRead(zipPath);
        var maintEntry = zip.GetEntry("management/LDC-Maintenance.ps1") ?? zip.GetEntry("management\\LDC-Maintenance.ps1");
        if (maintEntry is null) return null;

        tempDir = Path.Combine(Path.GetTempPath(), $"ldc-maint-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        foreach (var rel in new[] { "management/LDC-Maintenance.ps1", "management/LDC-Installation.ps1", "management/LDC-Verify.ps1", "management/release-signature.mjs" })
        {
            var entry = zip.GetEntry(rel) ?? zip.GetEntry(rel.Replace('/', '\\'));
            if (entry is null) continue;
            var dst = Path.Combine(tempDir, rel.Replace('/', Path.DirectorySeparatorChar));
            Directory.CreateDirectory(Path.GetDirectoryName(dst)!);
            entry.ExtractToFile(dst, true);
        }
        return Path.Combine(tempDir, "management", "LDC-Maintenance.ps1");
    }

    public static string PsQuote(string value) => "'" + value.Replace("'", "''") + "'";
}

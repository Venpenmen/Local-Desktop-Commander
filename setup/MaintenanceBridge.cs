using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;

namespace LocalDC.Setup;

internal static class MaintenanceBridge
{
    private const string EmbeddedZipResource = "LocalDC.Setup.payload.zip";
    private const string EmbeddedShaResource = "LocalDC.Setup.payload.sha256";

    public static string? EmbeddedPayloadSha256 { get; } = ReadEmbeddedSha256();
    public static bool HasEmbeddedPayload =>
        IsValidSha256(EmbeddedPayloadSha256) &&
        Assembly.GetExecutingAssembly().GetManifestResourceInfo(EmbeddedZipResource) is not null;

    private static string? ReadEmbeddedSha256()
    {
        try
        {
            using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(EmbeddedShaResource);
            if (stream is null) return null;
            using var reader = new StreamReader(stream, Encoding.UTF8);
            var text = reader.ReadToEnd().Trim();
            return IsValidSha256(text) ? text.ToLowerInvariant() : null;
        }
        catch { return null; }
    }

    /// <summary>
    /// Extracts the embedded release ZIP into a temp folder while streaming and verifying its pinned SHA-256.
    /// </summary>
    public static (string ZipPath, string Sha256) MaterializeEmbeddedPayload(out string tempDir)
    {
        tempDir = string.Empty;
        var expected = EmbeddedPayloadSha256;
        if (!IsValidSha256(expected))
            throw new InvalidOperationException("当前安装器未内置发行包 SHA-256。");

        var resStream = Assembly.GetExecutingAssembly().GetManifestResourceStream(EmbeddedZipResource)
            ?? throw new InvalidOperationException("当前安装器未内置发行包载荷。");

        tempDir = Path.Combine(Path.GetTempPath(), $"ldc-payload-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        var zipPath = Path.Combine(tempDir, "LDC-embedded.zip");

        using (resStream)
        using (var outStream = new FileStream(zipPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        using (var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA256))
        {
            var buffer = new byte[1024 * 128];
            int read;
            while ((read = resStream.Read(buffer, 0, buffer.Length)) > 0)
            {
                sha.AppendData(buffer, 0, read);
                outStream.Write(buffer, 0, read);
            }
            var actual = Convert.ToHexString(sha.GetHashAndReset());
            if (!string.Equals(actual, expected, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("PACKAGE_SHA_MISMATCH：内置发行包自检失败，已拒绝执行。");
        }
        return (zipPath, expected!);
    }

    public static bool IsValidSha256(string? value)
    {
        if (string.IsNullOrWhiteSpace(value) || value.Length != 64) return false;
        foreach (var ch in value)
        {
            var hex = (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F');
            if (!hex) return false;
        }
        return true;
    }

    public static void VerifyZipSha256(string zipPath, string expectedSha256)
    {
        if (!File.Exists(zipPath)) throw new FileNotFoundException("发行包 ZIP 不存在。", zipPath);
        if (!IsValidSha256(expectedSha256))
            throw new InvalidDataException("期望的 SHA-256 必须是 64 位十六进制字符串。");

        using var stream = File.OpenRead(zipPath);
        var actualHex = Convert.ToHexString(SHA256.HashData(stream));
        if (!string.Equals(actualHex, expectedSha256.Trim(), StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("PACKAGE_SHA_MISMATCH：发行包 SHA-256 校验失败，拒绝解压或执行包内任何代码。");
    }

    public static async Task<int> RunScriptAsync(string scriptBody, Action<string> onOutput, CancellationToken ct = default)
    {
        var tempScript = Path.Combine(Path.GetTempPath(), $"ldc-setup-{Guid.NewGuid():N}.ps1");
        using (var fs = new FileStream(tempScript, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        using (var writer = new StreamWriter(fs, new UTF8Encoding(true)))
        {
            await writer.WriteAsync(scriptBody.AsMemory(), ct);
        }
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

    /// <summary>
    /// Verifies the package SHA-256 and extracts maintenance code from the SAME open FileStream
    /// (zero TOCTOU between verification and extraction).
    /// </summary>
    public static string? ExtractMaintenanceScriptFromZip(string zipPath, string expectedSha256, out string? tempDir)
    {
        tempDir = null;
        if (!File.Exists(zipPath)) throw new FileNotFoundException("发行包 ZIP 不存在。", zipPath);
        if (!IsValidSha256(expectedSha256))
            throw new InvalidDataException("期望的 SHA-256 必须是 64 位十六进制字符串。");

        using var stream = new FileStream(zipPath, FileMode.Open, FileAccess.Read, FileShare.Read);
        var actualHex = Convert.ToHexString(SHA256.HashData(stream));
        if (!string.Equals(actualHex, expectedSha256.Trim(), StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("PACKAGE_SHA_MISMATCH：发行包 SHA-256 校验失败，拒绝解压或执行包内任何代码。");

        stream.Position = 0;
        using var zip = new ZipArchive(stream, ZipArchiveMode.Read, leaveOpen: false);
        var maintEntry = zip.GetEntry("management/LDC-Maintenance.ps1") ?? zip.GetEntry("management\\LDC-Maintenance.ps1");
        if (maintEntry is null) return null;

        tempDir = Path.Combine(Path.GetTempPath(), $"ldc-maint-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        var tempRootPrefix = Path.GetFullPath(tempDir).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
        foreach (var rel in new[] { "management/LDC-Maintenance.ps1", "management/LDC-Installation.ps1", "management/LDC-Verify.ps1", "management/release-signature.mjs" })
        {
            var entry = zip.GetEntry(rel) ?? zip.GetEntry(rel.Replace('/', '\\'));
            if (entry is null) continue;
            var normalized = entry.FullName.Replace('\\', '/');
            if (normalized.Contains("..") || Path.IsPathRooted(normalized))
                throw new InvalidDataException($"UNSAFE_ZIP_PATH: {entry.FullName}");
            var dst = Path.GetFullPath(Path.Combine(tempDir, rel.Replace('/', Path.DirectorySeparatorChar)));
            if (!dst.StartsWith(tempRootPrefix, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException($"PATH_ESCAPE: {entry.FullName}");
            Directory.CreateDirectory(Path.GetDirectoryName(dst)!);
            entry.ExtractToFile(dst, false);
        }
        return Path.Combine(tempDir, "management", "LDC-Maintenance.ps1");
    }

    public static string PsQuote(string value) => "'" + value.Replace("'", "''") + "'";
}

using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows;

namespace LocalDC.Gui;

/// <summary>
/// 受控的本机 DPAPI 凭据读取与安全剪贴板工具。
/// 直接通过 Win32 CryptUnprotectData 与 Node.js secret-store.mjs 互操作，
/// 避免明文凭据经过 PowerShell stdout / 通用 JSON 管理协议 / ViewModel 缓存。
/// </summary>
public static class LocalSecretReader
{
    private const uint CryptProtectUiForbidden = 0x1;
    private const int MaxDpapiBytes = 512 * 1024;
    private const string ExcludeMonitorFormat = "ExcludeClipboardContentFromMonitorProcessing";
    private const string CanIncludeHistoryFormat = "CanIncludeInClipboardHistory";
    private const string CanUploadCloudFormat = "CanUploadToCloudClipboard";

    public readonly record struct OAuthManualCredentials(string ClientId, string ClientSecret);

    public readonly record struct ReadResult(bool Ok, OAuthManualCredentials? Credentials, string ErrorCode);

    public static ReadResult ReadOAuthManual(string installRoot, string provider = "gemini", string instanceId = "gemini-hosted")
    {
        if (string.IsNullOrWhiteSpace(installRoot))
            return new(false, null, "INVALID_ROOT");
        if (provider is not ("gemini" or "claude"))
            return new(false, null, "INVALID_PROVIDER");
        if (string.IsNullOrWhiteSpace(instanceId) || instanceId.Contains("..") ||
            instanceId.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0)
            return new(false, null, "INVALID_INSTANCE");

        try
        {
            var fullRoot = Path.GetFullPath(installRoot);
            var runtimeDir = Path.GetFullPath(Path.Combine(fullRoot, "management", "runtime", provider, instanceId));
            var credDir = Path.GetFullPath(Path.Combine(runtimeDir, "credentials"));
            var filePath = Path.GetFullPath(Path.Combine(credDir, "oauth-state.dpapi"));

            var expectedPrefix = credDir.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                                 + Path.DirectorySeparatorChar;
            if (!filePath.StartsWith(expectedPrefix, StringComparison.OrdinalIgnoreCase))
                return new(false, null, "UNSAFE_PATH");

            if (!Directory.Exists(credDir) || !File.Exists(filePath))
                return new(false, null, "OAUTH_STATE_MISSING");

            if (HasReparsePointChain(fullRoot, filePath))
                return new(false, null, "UNSAFE_REPARSE_POINT");

            var info = new FileInfo(filePath);
            if (info.Length <= 0 || info.Length > MaxDpapiBytes)
                return new(false, null, "INVALID_CREDENTIAL_SIZE");

            var b64 = File.ReadAllText(filePath, Encoding.UTF8).Trim();
            var sealedBytes = Convert.FromBase64String(b64);
            var plainBytes = UnprotectCurrentUser(sealedBytes);
            try
            {
                using var doc = JsonDocument.Parse(plainBytes);
                if (!doc.RootElement.TryGetProperty("manual", out var manual) ||
                    manual.ValueKind != JsonValueKind.Object)
                    return new(false, null, "CLIENT_NOT_REGISTERED");

                var clientId = manual.TryGetProperty("client_id", out var idEl) && idEl.ValueKind == JsonValueKind.String
                    ? idEl.GetString()
                    : null;
                var clientSecret = manual.TryGetProperty("client_secret", out var secEl) && secEl.ValueKind == JsonValueKind.String
                    ? secEl.GetString()
                    : null;

                if (string.IsNullOrEmpty(clientId) || string.IsNullOrEmpty(clientSecret))
                    return new(false, null, "CLIENT_INCOMPLETE");

                return new(true, new OAuthManualCredentials(clientId, clientSecret), "OK");
            }
            finally
            {
                Array.Clear(plainBytes, 0, plainBytes.Length);
            }
        }
        catch (FormatException)
        {
            return new(false, null, "DPAPI_FORMAT_INVALID");
        }
        catch (JsonException)
        {
            return new(false, null, "OAUTH_STATE_INVALID");
        }
        catch (System.ComponentModel.Win32Exception)
        {
            return new(false, null, "DPAPI_UNPROTECT_FAILED");
        }
        catch (UnauthorizedAccessException)
        {
            return new(false, null, "ACCESS_DENIED");
        }
        catch
        {
            return new(false, null, "CREDENTIAL_READ_FAILED");
        }
    }

    public static bool CopySensitiveText(string value, out uint sequenceNumber)
    {
        sequenceNumber = 0;
        if (string.IsNullOrEmpty(value)) return false;
        var data = new DataObject();
        data.SetData(DataFormats.UnicodeText, value);
        data.SetData(ExcludeMonitorFormat, new MemoryStream(BitConverter.GetBytes(1)));
        data.SetData(CanIncludeHistoryFormat, new MemoryStream(BitConverter.GetBytes(0)));
        data.SetData(CanUploadCloudFormat, new MemoryStream(BitConverter.GetBytes(0)));
        for (var attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                Clipboard.SetDataObject(data, copy: true);
                sequenceNumber = GetClipboardSequenceNumber();
                return true;
            }
            catch (COMException) when (attempt < 2)
            {
                Thread.Sleep(25);
            }
        }
        return false;
    }

    public static bool ClearClipboardIfUnchanged(uint expectedSequenceNumber)
    {
        if (expectedSequenceNumber == 0) return false;
        if (GetClipboardSequenceNumber() != expectedSequenceNumber) return false;
        for (var attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                if (GetClipboardSequenceNumber() != expectedSequenceNumber) return false;
                Clipboard.Clear();
                return true;
            }
            catch (COMException) when (attempt < 2)
            {
                Thread.Sleep(25);
            }
        }
        return false;
    }

    private static bool HasReparsePointChain(string rootPath, string leafPath)
    {
        var rootFull = Path.GetFullPath(rootPath).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var cursor = Path.GetFullPath(leafPath);
        while (!string.IsNullOrEmpty(cursor))
        {
            var attr = File.GetAttributes(cursor);
            if ((attr & FileAttributes.ReparsePoint) != 0)
                return true;
            if (string.Equals(cursor.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar),
                    rootFull, StringComparison.OrdinalIgnoreCase))
                break;
            var parent = Path.GetDirectoryName(cursor);
            if (string.IsNullOrEmpty(parent) || string.Equals(parent, cursor, StringComparison.OrdinalIgnoreCase))
                break;
            cursor = parent;
        }
        return false;
    }

    private static byte[] UnprotectCurrentUser(byte[] protectedBytes)
    {
        var inBlob = new DataBlob
        {
            cbData = protectedBytes.Length,
            pbData = Marshal.AllocHGlobal(protectedBytes.Length)
        };
        var outBlob = new DataBlob();
        try
        {
            Marshal.Copy(protectedBytes, 0, inBlob.pbData, protectedBytes.Length);
            if (!CryptUnprotectData(ref inBlob, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero,
                    CryptProtectUiForbidden, ref outBlob))
            {
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            }
            var plain = new byte[outBlob.cbData];
            if (outBlob.cbData > 0)
                Marshal.Copy(outBlob.pbData, plain, 0, outBlob.cbData);
            return plain;
        }
        finally
        {
            if (inBlob.pbData != IntPtr.Zero)
            {
                var zeros = new byte[protectedBytes.Length];
                Marshal.Copy(zeros, 0, inBlob.pbData, zeros.Length);
                Marshal.FreeHGlobal(inBlob.pbData);
            }
            if (outBlob.pbData != IntPtr.Zero)
            {
                if (outBlob.cbData > 0)
                {
                    var outZeros = new byte[outBlob.cbData];
                    Marshal.Copy(outZeros, 0, outBlob.pbData, outZeros.Length);
                }
                LocalFree(outBlob.pbData);
            }
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DataBlob
    {
        public int cbData;
        public IntPtr pbData;
    }

    [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CryptUnprotectData(
        ref DataBlob pDataIn,
        IntPtr ppszDataDescr,
        IntPtr pOptionalEntropy,
        IntPtr pvReserved,
        IntPtr pPromptStruct,
        uint dwFlags,
        ref DataBlob pDataOut);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr LocalFree(IntPtr hMem);

    [DllImport("user32.dll")]
    private static extern uint GetClipboardSequenceNumber();
}

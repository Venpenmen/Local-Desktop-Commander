using System.Collections.ObjectModel;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Authentication;
using System.ComponentModel;
using System.Globalization;
using System.Runtime.CompilerServices;
using System.Text.Json;

namespace LocalDC.Gui;

public sealed record RegisteredVersion(string Id, string Label, string Status, int FilesTools, int TerminalTools)
{
    public string Display => $"{Label} · {Id}";
    public string Tools => $"文件 {FilesTools} / 终端 {TerminalTools}";
}

/// <summary>Only describes entries returned by the shared management v1 API. Never edits the registry.</summary>
public sealed class B5Versions : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;
    private readonly ObservableCollection<RegisteredVersion> entries = [];
    private string status = "尚未读取已注册版本";
    private string? lastError;
    public ReadOnlyObservableCollection<RegisteredVersion> Entries { get; }
    public B5Versions() => Entries = new(entries);
    public string Status { get => status; private set { status = value; Notify(); } }
    public string? LastError => lastError;
    public bool Fresh { get; private set; }
    public string? Revision { get; private set; }
    public string? TargetId { get; private set; }
    public string? TargetMode { get; private set; }
    public string? ActualId { get; private set; }
    public string? ActualMode { get; private set; }
    public string? RollbackId { get; private set; }
    public string? RollbackMode { get; private set; }
    public string? InstanceKey { get; private set; }
    public string? ActualState { get; private set; }
    public string ActualHeadline => Fresh
        ? $"{ActualId ?? "—"} · {ActualMode ?? "未知"} ({ActualState ?? "未知"})"
        : "状态尚未验证";
    public string TargetHeadline => Fresh
        ? $"{TargetId ?? "—"} · {TargetMode ?? "未知"}" : "未知";
    public string RollbackHeadline => Fresh
        ? $"{RollbackId ?? "—"} · {RollbackMode ?? "未知"}" : "未知";
    public bool HasDistinctRollback => Fresh &&
        RollbackId is not null && entries.Any(x=>x.Id==RollbackId) &&
        (TargetId != RollbackId || TargetMode != RollbackMode);
    public string RollbackNotice => !Fresh ? "版本状态尚未刷新" :
        RollbackId is null || !entries.Any(x=>x.Id==RollbackId) ? "没有已注册且可用的回滚目标" :
        !HasDistinctRollback ? "回滚目标与当前配置相同，暂无可执行的回滚" :
        RollbackId == TargetId ? "当前回滚候选仅切换工具模式，并非跨版本回滚" :
        IsManagedRollback ? "回滚候选是受管理版本；请选中它，先执行完整性校验，再使用受控升级路径恢复。" :
        "已注册另一版本作为回滚目标；实际切换仍需确认和健康检查";
    public bool IsManagedRollback => RollbackId is not null &&
        entries.Any(x => x.Id == RollbackId && NeedsManagedActivation(x));
    public string InstallationNotice => "已接入公共版本生命周期接口。安装仅接受可信外部 SHA-256 与受控包清单；安全安装不自动启用。完整性与删除需经公共管理核心核验。";
    public static string UpgradeFailureAdvice(string? detail) =>
        (string.IsNullOrWhiteSpace(detail) ? "受控升级未完成。" : detail) +
        " 请查看实际状态及管理事件日志确认是否恢复，勿在状态不明时再次升级。";
    public static bool NeedsManagedActivation(RegisteredVersion item) =>
        item.Status == "installed-verified";
    public bool CanChoose(string? version) =>
        Fresh && version is not null && entries.Any(x=>x.Id==version);
    public void Apply(JsonElement versions, JsonElement snapshot)
    {
        if(versions.ValueKind!=JsonValueKind.Array) throw new InvalidDataException("versions 返回类型错误");
        var list = new List<RegisteredVersion>();
        var keys = new HashSet<string>(StringComparer.Ordinal);
        foreach(var x in versions.EnumerateArray())
        {
            var id = GuiState.Value(x,"Id") ?? GuiState.Value(x,"id");
            var label=GuiState.Value(x,"Label") ?? GuiState.Value(x,"label");
            var status=GuiState.Value(x,"Status") ?? GuiState.Value(x,"status");
            var f=GuiState.Value(x,"FilesTools") ?? GuiState.Value(x,"filesTools");
            var t=GuiState.Value(x,"TerminalTools") ?? GuiState.Value(x,"terminalTools");
            if(id is null || !System.Text.RegularExpressions.Regex.IsMatch(id, "^[a-z0-9-]{1,40}$") ||
               !keys.Add(id) || !int.TryParse(f,out var files) || !int.TryParse(t,out var terminal) ||
               files<1 || terminal<files || terminal>256)
                throw new InvalidDataException("版本注册表包含无效或重复条目");
            list.Add(new(id,(label ?? id)[..Math.Min((label ?? id).Length,80)],
                (status ?? "状态未说明")[..Math.Min((status ?? "状态未说明").Length,80)],files,terminal));
        }
        if(list.Count==0 || list.Count>32) throw new InvalidDataException("版本注册表为空或超出上限");
        string? ver(string section,string field)=>GuiState.Value(snapshot,"configuration",section,field);
        var target=ver("target","version");
        var rollback=ver("rollback","version");
        var actual=GuiState.Value(snapshot,"actual","version");
        if(target is null || !list.Any(x=>x.Id==target))
            throw new InvalidDataException("目标版本不在已注册清单");
        entries.Clear();
        foreach(var x in list.OrderBy(x=>x.Id,StringComparer.Ordinal)) entries.Add(x);
        TargetId=target;TargetMode=ver("target","mode");
        RollbackId=rollback;RollbackMode=ver("rollback","mode");
        ActualId=actual;ActualMode=GuiState.Value(snapshot,"actual","mode");
        ActualState=GuiState.Value(snapshot,"actual","state");
        Revision=GuiState.Value(snapshot,"configuration","revision");
        InstanceKey=GuiState.Value(snapshot,"instance","key");
        Fresh=true;lastError=null;
        Status=$"已从共享管理核心读取 {entries.Count} 个注册版本 · {DateTime.Now:HH:mm:ss}。安装文件完整性尚未由该 API 校验。";
        Notify("");
    }
    public void Invalidate(string message)
    {
        Fresh=false;lastError=message;
        Status="版本信息不可用，请重试读取；详情：" + (message.Length>120?message[..120]:message);
        Notify("");
    }
    public void Notify([CallerMemberName]string? name=null) =>
        PropertyChanged?.Invoke(this,new PropertyChangedEventArgs(name));
}

public sealed record PublishedRelease(string Tag, string Name, string Url, string Notes, bool Prerelease, DateTimeOffset PublishedAt)
{
    public string Category => Prerelease ? "预发布版本" : "正式版";
}
public sealed class B5ReleaseCheckException : Exception
{
    public int Attempts { get; }
    public bool TimedOut { get; }
    public B5ReleaseCheckException(string message, int attempts, bool timedOut, Exception? inner = null)
        : base(message, inner)
    {
        Attempts = attempts;
        TimedOut = timedOut;
    }
}

public static class B5ReleaseFeed
{
    private static readonly Uri Endpoint = new("https://api.github.com/repos/Venpenmen/Local-Desktop-Commander/releases?per_page=8");
    private static readonly TimeSpan TotalTimeout = TimeSpan.FromSeconds(18);
    private static readonly TimeSpan MinRetryRemaining = TimeSpan.FromSeconds(5);

    public static Task<IReadOnlyList<PublishedRelease>> CheckAsync(CancellationToken cancel)
        => CheckFromUriAsync(Endpoint, cancel, TotalTimeout);

    public static async Task<IReadOnlyList<PublishedRelease>> CheckFromUriAsync(Uri endpoint, CancellationToken cancel, TimeSpan totalTimeout)
    {
        using var totalCts = CancellationTokenSource.CreateLinkedTokenSource(cancel);
        totalCts.CancelAfter(totalTimeout);
        var sw = System.Diagnostics.Stopwatch.StartNew();

        using var handler = new SocketsHttpHandler
        {
            UseProxy = true,
            Proxy = WebRequest.DefaultWebProxy,
            AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate,
            ConnectTimeout = TimeSpan.FromSeconds(8)
        };
        using var client = new HttpClient(handler) { Timeout = Timeout.InfiniteTimeSpan };

        HttpResponseMessage? res = null;
        var attempts = 0;
        var readingBody = false;

        try
        {
            for (var attempt = 0; attempt < 2; attempt++)
            {
                attempts = attempt + 1;
                try
                {
                    using var req = new HttpRequestMessage(HttpMethod.Get, endpoint);
                    req.Headers.UserAgent.ParseAdd("LocalDC-GUI/1.2.5 (release-check)");
                    req.Headers.Accept.ParseAdd("application/vnd.github+json");
                    res = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, totalCts.Token);
                    if (!res.IsSuccessStatusCode && attempt == 0 &&
                        IsTransientStatusCode(res.StatusCode) &&
                        (totalTimeout - sw.Elapsed) >= MinRetryRemaining)
                    {
                        res.Dispose();
                        res = null;
                        await Task.Delay(600, totalCts.Token);
                        continue;
                    }
                    break;
                }
                catch (Exception ex) when (attempt == 0 &&
                    !cancel.IsCancellationRequested &&
                    !totalCts.IsCancellationRequested &&
                    IsTransientError(ex) &&
                    (totalTimeout - sw.Elapsed) >= MinRetryRemaining)
                {
                    await Task.Delay(600, totalCts.Token);
                }
            }

            if (res is null) throw new B5ReleaseCheckException(DescribeError(new HttpRequestException("无法连接 GitHub API。"), attempts), attempts, false);
            using var response = res;
            response.EnsureSuccessStatusCode();
            if (response.Content.Headers.ContentLength > 1024 * 1024) throw new InvalidDataException("发行元数据过大");

            readingBody = true;
            using var stream = await response.Content.ReadAsStreamAsync(totalCts.Token);
            using var memory = new MemoryStream();
            var chunk = new byte[8192];
            int read;
            while ((read = await stream.ReadAsync(chunk, totalCts.Token)) != 0)
            {
                if (memory.Length + read > 1024 * 1024) throw new InvalidDataException("发行元数据超过限制");
                memory.Write(chunk, 0, read);
            }
            memory.Position = 0;
            using var doc = await JsonDocument.ParseAsync(memory, cancellationToken: totalCts.Token);
            if (doc.RootElement.ValueKind != JsonValueKind.Array) throw new InvalidDataException("发行列表格式错误");
            var results = new List<PublishedRelease>();
            foreach (var item in doc.RootElement.EnumerateArray().Take(8))
            {
                var tag = GuiState.Value(item, "tag_name");
                var url = GuiState.Value(item, "html_url");
                if (string.IsNullOrEmpty(tag) || tag.Length > 48 ||
                   !Uri.TryCreate(url, UriKind.Absolute, out var parsed) ||
                   parsed.Scheme != "https" || parsed.Host != "github.com" ||
                   !parsed.AbsolutePath.StartsWith("/Venpenmen/Local-Desktop-Commander/releases/", StringComparison.OrdinalIgnoreCase))
                    continue;
                var prerelease = GuiState.Value(item, "prerelease") == "True";
                var published = DateTimeOffset.TryParse(GuiState.Value(item, "published_at"), out var time) ? time : DateTimeOffset.MinValue;
                var notes = GuiState.Value(item, "body") ?? "";
                if (notes.Length > 1200) notes = notes[..1200] + "…";
                results.Add(new(tag, (GuiState.Value(item, "name") ?? tag)[..Math.Min((GuiState.Value(item, "name") ?? tag).Length, 100)],
                    parsed.AbsoluteUri, notes, prerelease, published));
            }
            return results;
        }
        catch (OperationCanceledException) when (cancel.IsCancellationRequested)
        {
            throw;
        }
        catch (OperationCanceledException ex) when (totalCts.IsCancellationRequested)
        {
            var proxyHint = GetProxyHint();
            var stage = readingBody
                ? $"GitHub 返回响应后未能在规定时间内完成正文读取（总预算 {(int)totalTimeout.TotalSeconds} 秒，已尝试 {attempts} 次）。"
                : $"连接或等待 GitHub 响应超时（总预算 {(int)totalTimeout.TotalSeconds} 秒，已尝试 {attempts} 次）。";
            throw new B5ReleaseCheckException(stage + proxyHint, attempts, true, ex);
        }
        catch (B5ReleaseCheckException)
        {
            throw;
        }
        catch (Exception ex)
        {
            throw new B5ReleaseCheckException(DescribeError(ex, attempts), attempts, false, ex);
        }
    }

    private static bool IsTransientStatusCode(HttpStatusCode code) =>
        code is HttpStatusCode.InternalServerError or HttpStatusCode.BadGateway or
                HttpStatusCode.ServiceUnavailable or HttpStatusCode.GatewayTimeout;

    private static bool IsTransientError(Exception ex)
    {
        if (ex is HttpRequestException hre && hre.StatusCode is { } sc)
            return IsTransientStatusCode(sc);

        Exception? cur = ex;
        while (cur is not null)
        {
            if (cur is AuthenticationException or InvalidDataException)
                return false;
            if (cur is SocketException se)
                return se.SocketErrorCode is SocketError.ConnectionReset or SocketError.ConnectionAborted or
                       SocketError.TimedOut or SocketError.HostNotFound or SocketError.TryAgain or
                       SocketError.NetworkUnreachable;
            cur = cur.InnerException;
        }
        return false;
    }

    public static string DescribeError(Exception ex, int attempts = 1)
    {
        if (ex is B5ReleaseCheckException b5e)
            return b5e.Message;

        var proxyHint = GetProxyHint();
        var attemptSuffix = attempts > 1 ? $"（已尝试 {attempts} 次）" : "";
        if (ex is OperationCanceledException)
            return $"查询已取消或超出等待时间{attemptSuffix}。{proxyHint}";

        if (ex is InvalidDataException)
            return $"GitHub 返回的发行数据格式异常或超出 1 MiB 限制。";

        if (ex is HttpRequestException hre)
        {
            if (hre.StatusCode is HttpStatusCode.Forbidden or HttpStatusCode.TooManyRequests)
                return $"GitHub API 暂时受限（HTTP {(int)hre.StatusCode}，可能触发频率限制）。请稍后重试。{proxyHint}";
            if (hre.StatusCode is HttpStatusCode.NotFound)
                return $"GitHub 发行接口返回 404（未找到仓库发行列表）。{proxyHint}";
            if (hre.StatusCode is { } code && (int)code >= 500)
                return $"GitHub 服务暂不可用（HTTP {(int)code}）{attemptSuffix}。请稍后重试。{proxyHint}";
        }

        Exception? cur = ex;
        while (cur is not null)
        {
            if (cur is AuthenticationException)
                return $"TLS 安全握手失败（常见于代理中断或证书拦截）。{proxyHint}";
            if (cur is SocketException se)
            {
                var detail = se.SocketErrorCode switch
                {
                    SocketError.HostNotFound or SocketError.TryAgain => "DNS 解析失败，无法解析 api.github.com",
                    SocketError.ConnectionRefused => "代理端口或远端服务器拒绝连接",
                    SocketError.ConnectionReset or SocketError.ConnectionAborted => "连接被中断或重置（常见于代理波动）",
                    SocketError.TimedOut => "网络连接超时",
                    _ => $"网络套接字错误（{se.SocketErrorCode}）"
                };
                return $"{detail}{attemptSuffix}。{proxyHint}";
            }
            cur = cur.InnerException;
        }

        return $"发行查询异常（{ex.GetType().Name}）{attemptSuffix}。{proxyHint}";
    }

    private static string GetProxyHint()
    {
        try
        {
            var proxy = WebRequest.DefaultWebProxy;
            if (proxy is not null && !proxy.IsBypassed(Endpoint))
            {
                var resolved = proxy.GetProxy(Endpoint);
                if (resolved is not null && !string.Equals(resolved.Host, Endpoint.Host, StringComparison.OrdinalIgnoreCase))
                    return "当前已启用系统代理，请确认代理运行正常。";
            }
        }
        catch
        {
            return "无法确认系统代理状态，请检查网络及代理设置。";
        }
        return "当前未检测到系统代理，若网络受限请检查代理设置。";
    }

    public static int CompareTags(string left,string right)
    {
        static (int[] Parts, string? Pre)? Parse(string tag)
        {
            if(tag.StartsWith('v'))tag=tag[1..];
            var match=System.Text.RegularExpressions.Regex.Match(tag,
                @"^(\d{1,4})\.(\d{1,4})\.(\d{1,4})(?:-([A-Za-z0-9.-]{1,32}))?(?:\+[A-Za-z0-9.-]{1,32})?$");
            if(!match.Success)return null;
            return (new[]{int.Parse(match.Groups[1].Value),int.Parse(match.Groups[2].Value),
                int.Parse(match.Groups[3].Value)},match.Groups[4].Success?match.Groups[4].Value:null);
        }
        var a=Parse(left);var b=Parse(right);
        if(a is null || b is null)throw new ArgumentException("发行版本号格式不可比较");
        for(var i=0;i<3;i++)if(a.Value.Parts[i]!=b.Value.Parts[i])
            return a.Value.Parts[i].CompareTo(b.Value.Parts[i]);
        var x=a.Value.Pre;var y=b.Value.Pre;
        if(x==y)return 0;
        if(x is null)return 1; // stable releases outrank their prereleases
        if(y is null)return -1;
        var xs=x.Split('.');var ys=y.Split('.');
        for(int i=0;i<Math.Min(xs.Length,ys.Length);i++)
        {
            bool xn=ulong.TryParse(xs[i],out var xv);
            bool yn=ulong.TryParse(ys[i],out var yv);
            int diff=xn && yn ? xv.CompareTo(yv) : xn ? -1 : yn ? 1 :
                StringComparer.Ordinal.Compare(xs[i],ys[i]);
            if(diff!=0)return diff;
        }
        return xs.Length.CompareTo(ys.Length);
    }
}

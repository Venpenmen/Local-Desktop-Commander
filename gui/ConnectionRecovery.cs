using Microsoft.Win32;
using System.Net.NetworkInformation;
using System.Windows;
using System.Windows.Threading;

namespace LocalDC.Gui;

public partial class MainWindow
{
    private readonly DispatcherTimer recovery = new();
    private string? routeProvider, routeRevision, recoveryAttempt;
    private int faultSamples;
    private bool signaling;
    private async void LoadRoutes_Click(object sender, System.Windows.RoutedEventArgs e)
    {
        var provider = (string)((System.Windows.Controls.Button)sender).Tag;
        await Run(async () =>
        {
            var result = await client.RequestAsync("routes.get",new {provider});
            RouteList.Text=string.Join(Environment.NewLine,result.GetProperty("backups").EnumerateArray()
                .Select(b => $"{GuiState.Value(b,"address")} {GuiState.Value(b,"label")}".Trim()));
            RouteDirect.IsChecked=result.GetProperty("allowDirect").GetBoolean();
            routeRevision=GuiState.Value(result,"revision");
            routeProvider=provider;
            RouteProvider.Text=(provider=="openai"?"ChatGPT":"Gemini")+" · 每行一个本机 HTTP 地址，空格后可填写线路或地区备注";
        });
    }
    private async void SaveRoutes_Click(object sender, System.Windows.RoutedEventArgs e)
    {
        if(routeProvider==null||routeRevision==null){vm.Message="请先读取对应端策略。";return;}
        var lines=RouteList.Text.Split('\n',StringSplitOptions.RemoveEmptyEntries|StringSplitOptions.TrimEntries);
        var backups=lines.Select(line=>line.Split(' ',2,StringSplitOptions.TrimEntries))
            .Select(p=>new {address=p[0],label=p.Length==2?p[1]:""}).ToArray();
        if(!Confirm($"保存 {routeProvider} 的备用策略？仅填写可信本机 HTTP 代理。"))return;
        await Run(async ()=>{
            var result=await client.RequestAsync("routes.set",new {confirmed=true,provider=routeProvider,
                revision=routeRevision,backups,allowDirect=RouteDirect.IsChecked==true});
            routeRevision=GuiState.Value(result,"revision");
            vm.Message="已保存。ChatGPT 自动中继将在复查时应用，Gemini 在下次启动生效。";
        });
    }
    private async void RecheckRoutes_Click(object sender,System.Windows.RoutedEventArgs e)
    {
        await Run(async ()=>{
            await client.RequestAsync("routes.check",new {manual=true});
            vm.Message="已提交检测。健康线路保持不变，稍后查看诊断。";
        });
    }
    private async void ObserveRelay()
    {
        if(!vm.Fresh || vm.Busy || closing || signaling)return;
        if(vm.Get("network","route")==null || vm.Get("readiness","control") is not ("disconnected" or "offline" or "failed") ||
           !int.TryParse(vm.Get("readiness","pollFailures"),out var count) || count<3){faultSamples=0;return;}
        var birth=vm.Get("actual","birth");
        if(++faultSamples<3 || birth==null || recoveryAttempt==birth)return;
        recoveryAttempt=birth;
        await Run(async ()=>{
            await client.RequestAsync("routes.recover",new {confirmed=true,pid=vm.Get("actual","pid"),birth,
                revision=vm.Get("configuration","revision")},TimeSpan.FromSeconds(150));
            await Read();
        });
    }
    private int attempts;
    private string? previousProxy;
    private readonly Dictionary<string, DateTime> lastSuccess = new();
    private static string ProxyFingerprint()
    {
        try
        {
            using var settings = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Internet Settings");
            return $"{settings?.GetValue("ProxyEnable")}/{settings?.GetValue("ProxyServer")}";
        }
        catch { return ""; }
    }
    private void InitializeRecovery()
    {
        previousProxy = ProxyFingerprint();
        NetworkChange.NetworkAddressChanged += AddressChanged;
        SystemEvents.PowerModeChanged += PowerChanged;
        timer.Tick += ObserveProxy;
        recovery.Tick += Recover;
    }
    private void StopRecovery()
    {
        NetworkChange.NetworkAddressChanged -= AddressChanged;
        SystemEvents.PowerModeChanged -= PowerChanged;
        timer.Tick -= ObserveProxy;
        recovery.Stop();
    }
    private void ObserveProxy(object? sender,EventArgs args)
    {
        ObserveRelay();
        var next = ProxyFingerprint();
        if (previousProxy != next) { previousProxy = next; QueueProbe(); }
    }
    private void AddressChanged(object? sender,EventArgs args) => QueueProbe();
    private void PowerChanged(object sender,PowerModeChangedEventArgs args)
    {
        if (args.Mode == PowerModes.Resume) QueueProbe();
    }
    private void QueueProbe() => Dispatcher.InvokeAsync(() =>
    {
        if (closing) return;
        attempts=0;
        ScheduleProbe(2);
    });
    private void ScheduleProbe(int seconds)
    {
        recovery.Stop();
        recovery.Interval=TimeSpan.FromSeconds(seconds);
        recovery.Start();
    }
    private async void Recover(object? sender,EventArgs args)
    {
        recovery.Stop();
        if (closing) return;
        if (!vm.Busy && attempts==0 && vm.Get("network","pid")!=null && !signaling){
            signaling=true;
            try { await client.RequestAsync("routes.check",new {manual=false}); }
            catch { vm.Message="无法通知中继，请检查网络诊断。"; }
            finally { signaling=false; }
        }
        if (!vm.Busy) await Refresh(false);
        if (closing || recovery.IsEnabled) return;
        var failed = !vm.Fresh || vm.Busy ||
            (vm.Get("actual","state") == "running" && vm.Get("readiness","local") != "True") ||
            (vm.Get("gemini","state") == "running" && vm.Get("gemini","connection","publicTunnel","verified") == "False");
        if (!failed) return;
        if (++attempts < 4) ScheduleProbe(2 << attempts);
        else vm.Message="网络变化后仍未确认连接。请检查对应通道的代理和诊断信息，再决定是否重启。写入及命令结果待确认，请勿重复提交。";
    }
    private void ShowEvidence()
    {
        string Layer(string name, bool? ok)
        {
            if (ok==true) lastSuccess[name]=DateTime.Now;
            var last=lastSuccess.TryGetValue(name,out var t)? t.ToString("MM-dd HH:mm:ss"):"无";
            return $"{name} {(ok==true?"正常":ok==false?"未就绪":"未知")}（最近正常 {last}）";
        }
        bool? Flag(params string[] path) => bool.TryParse(vm.Get(path),out var b)?b:null;
        var chat=Flag("installation","chatgpt","initialized")==false ? "尚未配置，请运行 Setup 添加" :
            Layer("进程",vm.Get("actual","state")=="running")+" · "+Layer("本地就绪",Flag("readiness","local"))+$" · 控制平面 {vm.Get("readiness","control") ?? "未知"} · 发现 {vm.Get("readiness","discovery") ?? "未知"} · 公网未验证";
        var gem=Flag("gemini","initialized")==false ? "尚未配置，请运行 Setup 添加" : Flag("gemini","dependenciesPresent")==false ? "依赖缺失，请运行 Setup 修复" :
            Layer("Host",vm.Get("gemini","state")=="running")+$" · 工具 {vm.Get("gemini","toolCount") ?? "未知"} · "+Layer("公网隧道",Flag("gemini","connection","publicTunnel","verified"));
        if(vm.Get("network","reason") is string reason)
            chat+=$"\n启动或中继路径 {vm.Get("network","route")??"未就绪"} · {vm.Get("network","source")} {vm.Get("network","label")} · {reason} · 最近成功 {vm.Get("network","lastSuccess")} · 上次切换 {vm.Get("network","changed")}";
        if(vm.Get("gemini","route","route") is string path)
            gem+=$"\nHost 启动路径 {path} · {vm.Get("gemini","route","source")} {vm.Get("gemini","route","label")} · 启动探测 {vm.Get("gemini","route","lastSuccess")??"未验证"}";
        ConnectionEvidence.Text=$"{DateTime.Now:HH:mm:ss}  ChatGPT  {chat}\nGemini  {gem}\n客户端调用请核对调用观测，未验证时请勿重放写操作。";
    }
}

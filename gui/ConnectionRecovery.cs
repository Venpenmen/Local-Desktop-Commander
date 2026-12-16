using Microsoft.Win32;
using System.Net.NetworkInformation;
using System.Windows;
using System.Windows.Threading;

namespace LocalDC.Gui;

public partial class MainWindow
{
    private readonly DispatcherTimer recovery = new();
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
        ConnectionEvidence.Text=$"{DateTime.Now:HH:mm:ss}  ChatGPT  {chat}\nGemini  {gem}\n客户端调用请核对调用观测，未验证时请勿重放写操作。";
    }
}

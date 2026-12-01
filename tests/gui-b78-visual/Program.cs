using System.Reflection;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using LocalDC.Gui;

internal static class Program
{
    private static int result;
    private static IEnumerable<TextBlock> Texts(DependencyObject element)
    {
        if (element is TextBlock t) yield return t;
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(element); i++)
            foreach (var node in Texts(VisualTreeHelper.GetChild(element,i))) yield return node;
    }
    [STAThread]
    private static int Main(string[] args)
    {
        if (!args.Contains("--root")) throw new Exception("ISOLATED_HOSTED_RC_ROOT_REQUIRED");
        var project=Path.GetFullPath(Path.Combine(AppContext.BaseDirectory,"..","..","..","..",".."));
        var diagnostics=Path.Combine(AppContext.BaseDirectory,"diagnostics");
        Directory.CreateDirectory(diagnostics);
        foreach (var file in new[] {"mcp-inspect.mjs","tool-diff.mjs","tool-catalog.mjs"})
            File.Copy(Path.Combine(project,"gui",file),Path.Combine(diagnostics,file),true);
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.DispatcherUnhandledException += (_,e) => { Console.Error.WriteLine("WPF_DISPATCH_ERROR "+e.Exception.Message); result=1;e.Handled=true;app.Shutdown(); };
        app.Dispatcher.BeginInvoke(new Action(async () =>
        {
            MainWindow? window=null;
            try
            {
                window=new MainWindow {
                    Left=-32000,Top=-32000,ShowInTaskbar=false,ShowActivated=false,
                    WindowStartupLocation=WindowStartupLocation.Manual
                };
                window.Show();
                var vm=(GuiState)typeof(MainWindow).GetField("vm",BindingFlags.Instance|BindingFlags.NonPublic)!.GetValue(window)!;
                var deadline=DateTimeOffset.UtcNow.AddSeconds(80);
                while(DateTimeOffset.UtcNow<deadline && !vm.ProbeFresh && vm.InspectionStatus!="failed")
                    await Task.Delay(350);
                if(!vm.ProbeFresh)throw new Exception("HOSTED_GUI_PROBE_NOT_FRESH: "+vm.ToolSummary);
                if(vm.ToolCountHeadline!="21/21" || vm.Tools.Count!=21)
                    throw new Exception("HOSTED_GUI_TOOL_COUNT_MISMATCH: "+vm.ToolCountHeadline);
                Console.WriteLine("PASS offscreen GUI bound 21/21 actual hosted tools");
                if(!vm.LayerDetails.Contains("L2 MCP 协议：正常") ||
                   !vm.LayerDetails.Contains("L3 公网传输：控制平面正常"))
                    throw new Exception("HOSTED_GUI_LAYER_MISMATCH");
                Console.WriteLine("PASS offscreen GUI L2/L3 actual health");
                if(!vm.LayerDetails.Contains("L4 远程客户端：") || !vm.LayerDetails.Contains("未验证"))
                    throw new Exception("HOSTED_GUI_L4_FALSE_VERIFICATION");
                Console.WriteLine("PASS offscreen GUI does not fabricate remote client verification");
                window.UpdateLayout();
                if(!Texts(window).Any(t=>t.Text=="21/21"))
                    throw new Exception("HOSTED_GUI_VISUAL_TEXT_NOT_BOUND");
                Console.WriteLine("PASS rendered GUI actually displays 21/21");
                Console.WriteLine("B78_OFFSCREEN_GUI_PASS 4");
            }
            catch(Exception ex){result=1;Console.Error.WriteLine("B78_OFFSCREEN_GUI_FAIL "+ex);}
            finally{try{window?.Close();}catch{}app.Shutdown();}
        }),DispatcherPriority.ApplicationIdle);
        app.Run();
        return result;
    }
}

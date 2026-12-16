using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using LocalDC.Gui;

internal static class Program
{
    private static int failed;
    private static readonly List<string> Checks = [];
    private static readonly string Root = Path.GetFullPath(
        Path.Combine(AppContext.BaseDirectory, "..","..","..","..",".."));
    private static void Check(bool condition, string name)
    {
        if (!condition) throw new Exception("FAIL " + name);
        Checks.Add(name);
        Console.WriteLine("PASS " + name);
    }
    private static void Screenshot(FrameworkElement element, string name, double scale = 1)
    {
        var panel = element as Panel;
        var originalBackground = panel?.Background;
        if (panel is not null) panel.Background =
            Application.Current.Resources["PageBackground"] as Brush ??
            new SolidColorBrush(Color.FromRgb(244, 246, 248));
        element.LayoutTransform = new ScaleTransform(scale, scale);
        element.UpdateLayout();
        var size = new Size(element.ActualWidth * scale, element.ActualHeight * scale);
        var width = Math.Max(1, (int)Math.Ceiling(size.Width));
        var height = Math.Max(1, (int)Math.Ceiling(size.Height));
        var image = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        image.Render(element);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(image));
        using var file = File.Create(Path.Combine(Root,"test-runtime",name));
        encoder.Save(file);
        if (panel is not null) panel.Background = originalBackground;
        Check(file.Length > 6000, name + " rendered and persisted");
    }
    [STAThread]
    private static void Main(string[] args)
    {
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.DispatcherUnhandledException += (_,e) =>
        { Console.Error.WriteLine(e.Exception); failed=1; e.Handled=true; app.Shutdown(); };
        app.Dispatcher.BeginInvoke(new Action(async () =>
        {
            try
            {
                var output=Path.Combine(Root,"test-runtime");
                Directory.CreateDirectory(output);
                var win=new MainWindow { Left=-32000, Top=-32000,Width=1540,Height=950,ShowActivated=false,ShowInTaskbar=false,WindowStartupLocation=WindowStartupLocation.Manual };
                if(args.Contains("--idle")){
                    win.Show();
                    if(args.Contains("--mini"))win.WindowState=WindowState.Minimized;
                    var seconds=int.Parse(args.Last());
                    if(args.Contains("--sample")){
                        using var proc=System.Diagnostics.Process.GetCurrentProcess();
                        void Sample(int elapsed, bool collect){
                            long managed=GC.GetTotalMemory(collect);
                            proc.Refresh();
                            Console.WriteLine($"{elapsed},{collect},{proc.PrivateMemorySize64},{managed},{proc.HandleCount},{proc.Threads.Count},{GC.CollectionCount(2)}");
                        }
                        for(int i=0;i<seconds;i+=5){
                            Sample(i,false);
                            await Task.Delay(TimeSpan.FromSeconds(Math.Min(5,seconds-i)));
                        }
                        Sample(seconds,false);
                        Sample(seconds,true);
                    }else await Task.Delay(TimeSpan.FromSeconds(seconds));
                    win.Close();
                    app.Shutdown();
                    return;
                }
                var panel=(FrameworkElement)win.FindName("ActivityPanel");
                var center=(M2ActivityCenter)panel.DataContext;
                center.BindPreferences(Path.Combine(output,"fixture-prefs.json"));
                center.AutoRefresh=false;
                win.Show();
                ((TabItem)win.FindName("ActivityTab")).IsSelected=true;
                await Task.Delay(3500);
                var rows=new[]{
                    """{"schema":1,"seq":12,"event_id":"12","engine_pid":789,"provider":"gemini","event_type":"execution.completed","execution_id":"abc","tool_name":"start_process","status":"completed","arg_summary":{"pid":123}}""",
                    """{"schema":1,"seq":11,"event_id":"11","engine_pid":789,"execution_id":"abc","request_id":"cmd","provider":"gemini","event_type":"request.completed","tool_name":"start_process","status":"completed","arg_summary":{"executable":"node","shell":"pwsh"}}""",
                    """{"schema":1,"seq":13,"event_id":"13","engine_pid":789,"request_id":"move","provider":"openai","event_type":"request.completed","tool_name":"move_file","status":"completed","arg_summary":{"source":"alpha.txt","destination":"beta.txt"}}""",
                    """{"schema":1,"seq":14,"event_id":"14","engine_pid":789,"request_id":"file","provider":"openai","event_type":"request.completed","tool_name":"read_file","status":"completed","arg_summary":{"target":"report.txt"}}"""
                };
                var legacy=args.Contains("--legacy");
                foreach(var source in new[]{"api","direct"})
                {
                    var model=new M2ActivityCenter();
                    model.BindPreferences(Path.Combine(output,"fixture-prefs.json"));
                    panel.DataContext=model;
                    if(source=="api"){
                        using var data=JsonDocument.Parse("{\"events\":["+string.Join(",",rows)+"]}");
                        model.ApplyApiResponse(data.RootElement);
                    }else{
                        var dir=Directory.CreateTempSubdirectory("v121-visual");
                        File.WriteAllLines(Path.Combine(dir.FullName,"events.jsonl"),rows);
                        Check(model.TryReadDirectIncremental(dir.FullName),"direct ingestion");
                    }
                    Check(model.TotalCount==(legacy?4:3),source+" orphan count");
                    if(legacy)Check(model.Rows.Any(r=>r.TimelineSummary=="pid=123"),"legacy PID-only split");
                    else Check(model.Rows.Any(r=>r.ArgSummary.Contains("pid=123") && r.TargetSummary=="node"),"reconciled PID and executable");
                    model.SelectedRow=model.Rows.Single(r=>r.RequestId=="move");
                    foreach(var timeline in new[]{true,false}){
                        model.IsTimelineView=timeline;
                        await Task.Delay(400);
                        panel.UpdateLayout();
                        var texts=Walk(panel).OfType<TextBlock>().Where(t=>t.IsVisible).Select(t=>t.Text).ToArray();
                        var name=source+(timeline?"-timeline":"-cards");
                        Screenshot(panel,name+".png");
                        Console.WriteLine(string.Join(" | ",texts.Where(t=>t.Contains(".txt")||t.Contains("pid="))));
                        Check(texts.Contains("report.txt") && texts.Contains("node"),name+" file and command");
                        var move=legacy?"beta.txt":"alpha.txt → beta.txt";
                        Check(texts.Contains(move) && texts.Contains("操作对象："+move),name+" move and details");
                        if(!legacy)Check(model.ExportText.Contains(move),name+" export");
                    }
                }
                if(args.Contains("--real")){
                    var root=args[Array.IndexOf(args,"--root")+1];
                    var client=new ManagementClient(root);
                    await client.RequestAsync("state");
                    var actual=await client.RequestAsync("trace.query");
                    foreach(var source in new[]{"api","direct"}){
                        var model=new M2ActivityCenter();
                        model.BindPreferences(Path.Combine(output,"fixture-prefs.json"));
                        panel.DataContext=model;
                        if(legacy && source=="api"){
                            try{model.ApplyApiResponse(actual);throw new Exception("Expected legacy parse failure");}
                            catch(InvalidOperationException){Check(true,"legacy API nullable duration exception");}
                            continue;
                        }
                        if(source=="api") model.ApplyApiResponse(actual);
                        else Check(model.TryReadDirectIncremental(actual.GetProperty("observabilityDir").GetString()!),"real trace JSONL");
                        if(legacy){
                            Check(model.Rows.Any(r=>r.ToolName=="read_file" && r.TargetSummary=="—"),"legacy direct lost filename");
                            model.IsTimelineView=true;
                            await Task.Delay(400);
                            Screenshot(panel,"legacy-lost-target.png");
                            continue;
                        }
                        var file=model.Rows.Single(r=>r.ToolName=="read_file" && r.TargetSummary.EndsWith("sample.txt"));
                        model.SelectedRow=file;
                        foreach(var timeline in new[]{true,false}){
                            model.IsTimelineView=timeline;
                            await Task.Delay(400);
                            panel.UpdateLayout();
                            string name="real-"+source+(timeline?"-timeline":"-cards");
                            Screenshot(panel,name+".png");
                            var texts=Walk(panel).OfType<TextBlock>().Where(t=>t.IsVisible).Select(t=>t.Text).ToArray();
                            Check(texts.Contains(file.TargetSummary) && texts.Contains("操作对象："+file.TargetSummary) && model.ExportText.Contains(file.TargetSummary),name+" WPF and export");
                        }
                    }
                }
                win.Close();
            }
            catch(Exception e){Console.Error.WriteLine(e);failed=1;}
            app.Shutdown();
        }));
        app.Run();
        Environment.ExitCode=failed;
    }
    static IEnumerable<DependencyObject> Walk(DependencyObject parent){
        for(int i=0;i<VisualTreeHelper.GetChildrenCount(parent);i++){
            var child=VisualTreeHelper.GetChild(parent,i);
            yield return child;
            foreach(var item in Walk(child))yield return item;
        }
    }
}

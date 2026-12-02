using System.Text.Json;
using System.Text.Json.Nodes;
using LocalDC.Gui;

static void Check(bool test, string label)
{
    if (!test) throw new Exception("FAIL " + label);
    Console.WriteLine("PASS " + label);
}
static JsonElement Json(object value) => JsonSerializer.SerializeToElement(value);
string[] files = ["create_directory", "edit_block", "get_file_info", "get_more_search_results", "get_usage_stats",
    "list_directory", "list_searches", "move_file", "read_file", "read_multiple_files", "start_search",
    "stop_search", "write_file", "write_pdf"];
string[] terminal = ["force_terminate", "interact_with_process", "kill_process", "list_processes",
    "list_sessions", "read_process_output", "start_process"];
var names = files.Concat(terminal).OrderBy(x => x,StringComparer.Ordinal).ToArray();
static object State(int pid=500, string mode="terminal", string access="full") => new {
    instance = new { id="gui", key="hosted-fixture", transport="openai" },
    actual = new { state="running", version="p6", pid, birth=638999000000000000L, mode },
    readiness = new { local=true, expectedTools=mode=="files"?14:21, remoteInvocation="unverified" },
    fileAccess = new { actual = new { mode=access, allowedRoot="D:\\Fixture" }, target=new { mode=access } }
};
var vm = new GuiState();
vm.Apply(Json(State()));
Check(vm.ToolCountHeadline=="—/21" && vm.LayerDetails.Contains("L3 公网传输：未验证"), "hosted state does not fabricate discovery");
var managementSnapshot = JsonNode.Parse(JsonSerializer.Serialize(State()))!;
managementSnapshot["transports"] = JsonSerializer.SerializeToNode(new[] { new { health = new { ControlStatus = "ok", Control = "polling" } } });
vm.Apply(Json(managementSnapshot));
Check(vm.ToolCountHeadline=="—/21" && vm.LayerDetails.Contains("控制平面正常（管理状态）"), "L3 management health does not imply L2 discovered");
vm.Apply(Json(State()));
var success = Json(new {
    schema=1,status="ok",actual=names,expected=names,fileCatalog=files,
    missing=Array.Empty<string>(),extra=Array.Empty<string>(),
    counts=new {actual=21,expected=21},
    checkedUtc="2026-12-01T04:25:00Z",
    layers=new {engine="ready",mcp="ready",transport="ready",client="observed"}
});
Check(vm.ApplyInspection(success,vm.InspectionKey), "current hosted instance accepts observation");
Check(vm.ProbeFresh && vm.ToolCountHeadline=="21/21" && vm.Tools.Count==21, "observed catalog drives all 21 tools");
Check(vm.LayerDetails.Contains("L2 MCP 协议：远程工具清单一致") &&
      vm.LayerDetails.Contains("L3 公网传输：控制平面正常"), "hosted L2 and L3 derive from evidence");
Check(vm.LayerDetails.Contains("工具调用记录") && vm.LayerDetails.Contains("客户端身份未验证") &&
      !vm.LayerDetails.Contains("L4 远程客户端：已验证"), "audit is never misrepresented as remote client verification");
vm.Apply(Json(State(pid:501)));
Check(!vm.ProbeFresh && vm.ToolCountHeadline=="—/21", "changed PID invalidates prior discovery");
Check(!vm.ApplyInspection(success, "running:500:terminal"), "stale result never rebinds another instance");
vm.Apply(Json(State(pid:501,access:"restricted")));
Check(!vm.ProbeFresh, "permission transition does not inherit old probe");
vm.FailInspection("HOSTED_TOOL_CATALOG_INCOMPLETE",vm.InspectionKey);
Check(vm.InspectionStatus=="failed" && vm.ToolCountHeadline=="—/21" &&
      vm.ToolSummary.Contains("HOSTED_TOOL_CATALOG_INCOMPLETE"), "incomplete catalog never masquerades as 21 tools");
vm.Apply(Json(State(pid:502)));
var mismatch=Json(new {schema=1,status="mismatch",actual=names.Take(14).ToArray(),expected=names,
    fileCatalog=files,missing=terminal,extra=Array.Empty<string>(),counts=new {actual=14,expected=21}});
Check(vm.ApplyInspection(mismatch,vm.InspectionKey) && vm.InspectionStatus=="mismatch" &&
      vm.ToolCountHeadline=="14/21", "mismatched hosted catalog is explicitly visible");
var catalogVm = new GuiState();
catalogVm.Apply(Json(State()));
var catalogOnly = Json(new {
    schema=1,status="catalog-only",discoverySource="local-engine",
    remoteCatalogStatus="incomplete",actual=names,expected=names,fileCatalog=files,
    missing=Array.Empty<string>(),extra=Array.Empty<string>(),
    counts=new {actual=21,expected=21},checkedUtc="2026-12-02T00:00:00Z",
    layers=new {engine="ready",mcp="catalog-only",transport="ready",client="unverified"},
    control=new {mcpObservedCount=0,mcpObservedComplete=false}
});
Check(catalogVm.ApplyInspection(catalogOnly,catalogVm.InspectionKey) &&
      catalogVm.InspectionStatus=="catalog-only" && catalogVm.ProbeFresh,
      "local engine catalog has an explicit catalog-only state");
Check(catalogVm.ToolCountLabel=="本地引擎工具清单" &&
      catalogVm.ToolCountHeadline=="21 项" && catalogVm.Tools.Count==21,
      "catalog-only renders real local tool names without claiming remote discovery");
Check(catalogVm.ToolDiff.Contains("未进行差异比较") &&
      catalogVm.ToolSummary.Contains("远程清单") &&
      catalogVm.DiagnosticsAdvice.Contains("远程工具发现仍未验证"),
      "catalog-only clearly disclaims remote catalog and comparison");
Check(catalogVm.LayerDetails.Contains("本地引擎清单已发现（远程清单未验证）") &&
      catalogVm.LayerDetails.Contains("L4 远程客户端：未验证"),
      "catalog-only preserves independent L2 and L4 evidence boundaries");
Console.WriteLine("B78_HOSTED_VIEWMODEL_PASS 15");
var priorGeneration = catalogVm.InspectionKey;
catalogVm.Invalidate();
Check(catalogVm.InspectionStatus=="stale" && catalogVm.Tools.Count==0,
    "management read failure removes current tool evidence");
catalogVm.Apply(Json(State()));
Check(!catalogVm.ApplyInspection(success,priorGeneration) && !catalogVm.ProbeFresh,
    "same-PID recovery rejects the pre-failure result");
Check(catalogVm.ApplyInspection(catalogOnly,catalogVm.InspectionKey) &&
      catalogVm.ApplyInspection(success,catalogVm.InspectionKey) && catalogVm.InspectionStatus=="ok",
    "a recovered snapshot upgrades catalog-only to ok");
var originalKey=catalogVm.InspectionKey;
catalogVm.Apply(Json(State(pid:509)));
catalogVm.Apply(Json(State()));
Check(!catalogVm.ApplyInspection(success,originalKey) && catalogVm.InspectionStatus=="unverified",
    "an intervening identity transition rejects an old completion");
Check(catalogVm.ApplyInspection(Json(new {status="unavailable"}),catalogVm.InspectionKey) &&
      catalogVm.InspectionStatus=="failed" && !catalogVm.ProbeFresh,
    "unavailable stays distinct from a verified catalog");

var localState = JsonNode.Parse(JsonSerializer.Serialize(State()))!;
localState["instance"]!["transport"] = "local-dev";
var localVm = new GuiState();
localVm.Apply(Json(localState));
Check(localVm.ApplyInspection(success,localVm.InspectionKey) &&
      localVm.ToolStatusShort.Contains("清单一致") &&
      !localVm.ToolStatusShort.Contains("远程清单") &&
      localVm.LayerDetails.Contains("L2 MCP 协议：正常") &&
      localVm.ToolSummary=="工具名称与数量一致",
      "local-dev discovery wording remains local and does not claim remote discovery");
Console.WriteLine("LOCALDEV_DISCOVERY_WORDING_PASS 1");
if (args.Length > 0)
{
    // Read-only integration with the user's separate running RC, never mutate it.
    var rc = Path.GetFullPath(args[0]);
    var source = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", ".."));
    var diagnostics = Path.Combine(AppContext.BaseDirectory, "diagnostics");
    Directory.CreateDirectory(diagnostics);
    foreach (var file in new[] { "mcp-inspect.mjs", "tool-diff.mjs", "tool-catalog.mjs" })
        File.Copy(Path.Combine(source, "gui", file), Path.Combine(diagnostics, file), true);
    var observed = await new ManagementClient(rc).RequestAsync("state");
    Check(GuiState.Value(observed, "instance", "transport") == "openai" &&
          GuiState.Value(observed, "actual", "state") == "running",
          "integration uses real running hosted RC only");
    var inspected = await new McpDiagnostics(rc).InspectAsync(observed, TimeSpan.FromSeconds(55));
    Check(GuiState.Value(inspected, "status") == "ok" &&
          GuiState.Value(inspected, "counts", "actual") ==
          GuiState.Value(observed, "readiness", "expectedTools"),
          "real C# inspector returns validated hosted tool discovery");
    var liveVm = new GuiState();
    liveVm.Apply(observed);
    Check(liveVm.ApplyInspection(inspected, liveVm.InspectionKey) &&
          liveVm.ProbeFresh && liveVm.LayerDetails.Contains("L3 公网传输：控制平面正常"),
          "real hosted GUI state binds diagnostic evidence");
    Check(liveVm.LayerDetails.Contains("未验证"),
          "real client identity stays unverified without external attestation");
    Console.WriteLine("B78_HOSTED_CSHARP_INTEGRATION_PASS 4");
}

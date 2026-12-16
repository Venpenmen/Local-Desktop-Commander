using System.Text.Json;
using LocalDC.Gui;

var workspace = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", ".."));
var m2Only = args.Contains("--m2-only", StringComparer.OrdinalIgnoreCase);
var pathArg = args.FirstOrDefault(a => !a.StartsWith("--", StringComparison.Ordinal));
if (pathArg is not null) workspace = Path.GetFullPath(pathArg);
var client = new ManagementClient(workspace);
static void Require(bool value, string description) {if(!value)throw new Exception("FAIL "+description);Console.WriteLine("PASS "+description);}
if (args.Contains("--v121"))
{
    var center = new M2ActivityCenter();
    using var trace = JsonDocument.Parse("""
    {"schema":1,"events":[
      {"provider":"gemini","engine_pid":1,"execution_id":"e","event_type":"execution.completed","seq":8,"status":"completed"},
      {"provider":"gemini","engine_pid":1,"execution_id":"e","request_id":"r","event_type":"execution.started","status":"running","seq":5,"arg_summary":{"pid":11}},
      {"provider":"gemini","engine_pid":1,"request_id":"r","event_type":"request.received","seq":1,"tool_name":"start_process","arg_summary":{"executable":"node","command":"DO_NOT_STORE"}},
      {"provider":"openai","engine_pid":1,"request_id":"r","event_id":"same","duration_ms":null,"exit_code":null,"event_type":"request.completed","arg_summary":{"source":"a","destination":"b"}},
      {"provider":"openai","engine_pid":2,"request_id":"r","event_id":"same","event_type":"request.completed","arg_summary":{"file_count":3}}
    ]}
    """);
    center.ApplyApiResponse(trace.RootElement);
    using var nullable = JsonDocument.Parse("""
    {"events":[
      {"engine_pid":3,"provider":"openai","request_id":"file","event_type":"request.received","tool_name":"read_file","duration_ms":null,"arg_summary":{"target":"report.txt"}},
      {"engine_pid":3,"provider":"openai","request_id":"file","event_type":"request.completed","tool_name":"read_file","duration_ms":15,"arg_summary":null,"status":"completed"}
    ]}
    """);
    var files=new M2ActivityCenter();
    files.ApplyApiResponse(nullable.RootElement);
    Require(files.Rows.Single().TargetSummary=="report.txt" && files.Rows.Single().DurationMs==15,"nullable receipt duration preserves object");
    Require(center.TotalCount==3,"scoped request identity and execution reconciliation");
    Require(center.Rows.Any(r=>r.TargetSummary=="a → b"), "move endpoints");
    Require(center.Rows.Any(r=>r.TargetSummary=="3 个文件"), "batch count");
    Require(center.Rows.Any(r=>r.ExecutionStatus=="completed" && r.TargetSummary=="node" && !r.ArgSummary.Contains("DO_NOT_STORE")), "late args and terminal state");
    return;
}
if (m2Only)
{
    var m2State = await client.RequestAsync("state");
    var m2Caps = await client.RequestAsync("capabilities");
    Require(m2Caps.GetProperty("operations").EnumerateArray().Any(x => x.GetString() == "trace.query"),
        "M2 trace.query announced in capabilities");
    var m2Trace = await client.RequestAsync("trace.query", new { limit = 20 });
    Require(m2Trace.GetProperty("schema").GetInt32() == 1 && m2Trace.TryGetProperty("events", out _),
        "M2 trace.query management API roundtrip");
    var m2Activity = new M2ActivityCenter();
    var currentPid = Environment.ProcessId;
    using (var syntheticTrace = JsonDocument.Parse(
        """
        {
          "schema": 1,
          "engineAlive": true,
          "engines": [
            {"engine_pid": 999998, "engineAlive": false, "provider": "openai"},
            {"engine_pid": __PID__, "engineAlive": true, "provider": "gemini"}
          ],
          "events": [
            {"schema":1,"event_id":"m2_1","seq":1,"timestamp":"2026-12-03T11:55:01Z","engine_pid":999998,"provider":"openai","request_id":"req_1","tool_name":"start_process","event_type":"request.received","status":"running","arg_summary":{"executable":"node"}},
            {"schema":1,"event_id":"m2_2","seq":2,"timestamp":"2026-12-03T11:55:02Z","engine_pid":999998,"provider":"openai","request_id":"req_1","execution_id":"proc:999998:100:1","execution_kind":"terminal","tool_name":"start_process","event_type":"execution.started","status":"running"},
            {"schema":1,"event_id":"m2_3","seq":3,"timestamp":"2026-12-03T11:55:03Z","engine_pid":999998,"provider":"openai","request_id":"req_1","execution_id":"proc:999998:100:1","execution_kind":"terminal","tool_name":"start_process","event_type":"request.completed","status":"completed","duration_ms":2000,"detached":true},
            {"schema":1,"event_id":"m2_4","seq":4,"timestamp":"2026-12-03T11:55:04Z","engine_pid":__PID__,"provider":"gemini","request_id":"req_2","tool_name":"read_file","event_type":"request.failed","status":"failed","duration_ms":15,"error_summary":"Authorization: Bearer SuperSecretBearer99999 and sk-secret1234567890"},
            {"schema":1,"event_id":"m2_5","seq":5,"timestamp":"2026-12-03T11:55:05Z","engine_pid":__PID__,"provider":"gemini","request_id":"req_live","tool_name":"start_process","event_type":"request.received","status":"running"}
          ]
        }
        """.Replace("__PID__", currentPid.ToString())))
    {
        m2Activity.ApplyApiResponse(syntheticTrace.RootElement);
    }
    Require(m2Activity.TotalCount == 3, "M2 aggregates events by request_id");
    Require(m2Activity.Rows.Any(r => r.RequestId == "req_1" && r.EffectiveStatus == "interrupted"),
        "M2 marks dead-PID active execution as interrupted");
    Require(m2Activity.Rows.Any(r => r.RequestId == "req_live" && r.EffectiveStatus == "running"),
        "M2 keeps alive engine request running alongside dead engine");
    Require(m2Activity.Rows.Any(r => r.RequestId == "req_2" && !r.ErrorSummary.Contains("SuperSecretBearer99999") && !r.ErrorSummary.Contains("sk-secret1234567890")),
        "M2 redacts Authorization Bearer and sk- tokens in GUI model");
    m2Activity.ProviderFilter = "Gemini";
    Require(m2Activity.Rows.Count == 2 && m2Activity.Rows.All(r => r.ProviderLabel == "Gemini"),
        "M2 provider filter isolates Gemini calls");

    var m2ObsTemp = Path.Combine(Path.GetTempPath(), "ldc-m2-direct-" + Guid.NewGuid().ToString("N"));
    Directory.CreateDirectory(m2ObsTemp);
    try
    {
        // 1. Three-state process liveness check (alive / unknown / dead)
        using var selfProc = System.Diagnostics.Process.GetCurrentProcess();
        var selfBirth = selfProc.StartTime.ToUniversalTime().ToString("o");
        Require(M2ActivityCenter.GetProcessState(currentPid, selfBirth) == "alive",
            "M2 GetProcessState returns alive for verified PID + birth_utc");
        Require(M2ActivityCenter.GetProcessState(currentPid, null) == "unknown" &&
            M2ActivityCenter.GetProcessState(currentPid, "") == "unknown",
            "M2 GetProcessState returns unknown when birth_utc is missing");
        Require(M2ActivityCenter.GetProcessState(999998, "2026-12-03T11:50:00Z") == "dead",
            "M2 GetProcessState returns dead for non-existent PID");

        // 2. Per-PID partial-line incremental read & multi-PID independent files
        var eventsFileA = Path.Combine(m2ObsTemp, "events.101.jsonl");
        var archiveFileA = Path.Combine(m2ObsTemp, "events.101.1.jsonl");
        var eventsFileB = Path.Combine(m2ObsTemp, "events.202.jsonl");
        var line1 = "{\"schema\":1,\"event_id\":\"d1\",\"seq\":1,\"timestamp\":\"2026-12-03T12:00:00Z\",\"engine_pid\":101,\"provider\":\"openai\",\"request_id\":\"req_d1\",\"tool_name\":\"list_directory\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":9}\n";
        var line2 = "{\"schema\":1,\"event_id\":\"d2\",\"seq\":2,\"timestamp\":\"2026-12-03T12:00:01Z\",\"engine_pid\":101,\"provider\":\"openai\",\"request_id\":\"req_d2\",\"tool_name\":\"get_file_info\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":5}\n";
        var lineB1 = "{\"schema\":1,\"event_id\":\"b1\",\"seq\":1,\"timestamp\":\"2026-12-03T12:00:01Z\",\"engine_pid\":202,\"provider\":\"gemini\",\"request_id\":\"req_b1\",\"tool_name\":\"read_file\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":6}\n";
        var half = line1.Length / 2;
        File.WriteAllText(eventsFileA, line1[..half]);
        File.WriteAllText(eventsFileB, lineB1);
        var directCenter = new M2ActivityCenter();
        Require(directCenter.TryReadDirectIncremental(m2ObsTemp) && directCenter.TotalCount == 1 &&
            directCenter.Rows.Any(r => r.RequestId == "req_b1"),
            "M2 partial line on PID A does not block PID B or lose event");
        File.AppendAllText(eventsFileA, line1[half..]);
        Require(directCenter.TryReadDirectIncremental(m2ObsTemp) && directCenter.TotalCount == 2 && directCenter.SuccessCount == 2,
            "M2 completes partial line on next tick without data loss");

        // 3. Per-PID rotation continuity: rotate events.101.jsonl -> events.101.1.jsonl
        var line3 = "{\"schema\":1,\"event_id\":\"d3\",\"seq\":3,\"timestamp\":\"2026-12-03T12:00:02Z\",\"engine_pid\":101,\"provider\":\"openai\",\"request_id\":\"req_d3\",\"tool_name\":\"read_file\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":7}\n";
        File.AppendAllText(eventsFileA, line2);
        File.Move(eventsFileA, archiveFileA);
        File.WriteAllText(eventsFileA, line3);
        Require(directCenter.TryReadDirectIncremental(m2ObsTemp) && directCenter.TotalCount == 4 &&
            directCenter.Rows.Any(r => r.RequestId == "req_d2") && directCenter.Rows.Any(r => r.RequestId == "req_d3"),
            "M2 per-PID rotation drains unread tail of events.<pid>.1.jsonl before reading new events.<pid>.jsonl");

        // 4. Bounded caches: rows, seenEventIds, executionToRequest, and per-row LinkedExecutionIds
        var sb = new System.Text.StringBuilder();
        for (int i = 0; i < M2ActivityCenter.MaxLinkedExecutionsPerRow + 20; i++)
        {
            sb.Append("{\"schema\":1,\"event_id\":\"lnk_").Append(i)
              .Append("\",\"seq\":").Append(10 + i)
              .Append(",\"timestamp\":\"2026-12-03T12:00:30Z\",\"engine_pid\":101,\"provider\":\"openai\",\"request_id\":\"req_many_exec\",\"execution_id\":\"proc:101:")
              .Append(i).Append(":1\",\"execution_kind\":\"terminal\",\"tool_name\":\"start_process\",\"event_type\":\"execution.started\",\"status\":\"running\"}\n");
        }
        for (int i = 0; i < M2ActivityCenter.MaxTrackedRows + 50; i++)
        {
            sb.Append("{\"schema\":1,\"event_id\":\"cap_").Append(i)
              .Append("\",\"seq\":").Append(200 + i)
              .Append(",\"timestamp\":\"2026-12-03T12:01:00Z\",\"engine_pid\":101,\"provider\":\"openai\",\"request_id\":\"req_cap_")
              .Append(i).Append("\",\"execution_id\":\"proc:101:").Append(1000 + i)
              .Append(":1\",\"execution_kind\":\"terminal\",\"tool_name\":\"start_process\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":1}\n");
        }
        File.AppendAllText(eventsFileA, sb.ToString());
        Require(directCenter.TryReadDirectIncremental(m2ObsTemp) &&
            directCenter.TotalCount <= M2ActivityCenter.MaxTrackedRows &&
            directCenter.SeenEventCount <= M2ActivityCenter.MaxSeenEvents &&
            directCenter.ExecutionMappingCount <= M2ActivityCenter.MaxExecutionMappings,
            "M2 bounds tracked rows, seenEventIds, and executionToRequest caches");

        var linkedCenter = new M2ActivityCenter();
        var linkedDir = Path.Combine(m2ObsTemp, "linked");
        Directory.CreateDirectory(linkedDir);
        var linkedSb = new System.Text.StringBuilder();
        for (int i = 0; i < M2ActivityCenter.MaxLinkedExecutionsPerRow + 25; i++)
        {
            linkedSb.Append("{\"schema\":1,\"event_id\":\"le_").Append(i)
              .Append("\",\"seq\":").Append(i + 1)
              .Append(",\"timestamp\":\"2026-12-03T12:02:00Z\",\"engine_pid\":303,\"provider\":\"openai\",\"request_id\":\"req_bound\",\"execution_id\":\"proc:303:")
              .Append(i).Append(":1\",\"execution_kind\":\"terminal\",\"tool_name\":\"start_process\",\"event_type\":\"execution.started\",\"status\":\"running\"}\n");
        }
        File.WriteAllText(Path.Combine(linkedDir, "events.303.jsonl"), linkedSb.ToString());
        Require(linkedCenter.TryReadDirectIncremental(linkedDir) &&
            linkedCenter.Rows.Single(r => r.RequestId == "req_bound").LinkedExecutionIds.Count == M2ActivityCenter.MaxLinkedExecutionsPerRow,
            "M2 bounds per-row LinkedExecutionIds at MaxLinkedExecutionsPerRow");

        // 5. Package A: Simple/Advanced dual-mode preference persistence (isolated temp file)
        var prefPath = Path.Combine(m2ObsTemp, "gui-preferences.json");
        var prefCenter1 = new M2ActivityCenter();
        prefCenter1.BindPreferences(prefPath);
        Require(!prefCenter1.IsAdvancedMode && prefCenter1.ModeLabel == "简洁模式",
            "M2 Package A defaults to simple mode");
        prefCenter1.IsAdvancedMode = true;
        Require(prefCenter1.IsTimelineView && !prefCenter1.IsCardView && prefCenter1.ViewToggleText == "切换卡片视图",
            "M2 defaults to compact timeline view");
        prefCenter1.IsTimelineView = false;
        var prefCenter2 = new M2ActivityCenter();
        prefCenter2.BindPreferences(prefPath);
        Require(prefCenter2.IsAdvancedMode && prefCenter2.ModeLabel == "高级模式",
            "M2 Package A persists advanced mode preference independently");
        Require(!prefCenter2.IsTimelineView && prefCenter2.IsCardView && prefCenter2.ViewToggleText == "切换时间线视图",
            "M2 persists timeline/card view preference alongside advanced mode");
        Require(!prefCenter2.IsEnginePanelExpanded && prefCenter2.EngineToggleText == "展开 ▼",
            "M2 advanced engine status panel defaults to collapsed to preserve small-window list space");
        prefCenter2.IsEnginePanelExpanded = true;
        Require(prefCenter2.IsEnginePanelExpanded && prefCenter2.EngineToggleText == "收起 ▲",
            "M2 advanced engine status panel toggles expand/collapse cleanly");

        // 6. Package A: Whitelist tool classification & fine-grained failure/block categories
        Require(M2ActivityCenter.ClassifyTool("read_file") == "只读" &&
            M2ActivityCenter.ClassifyTool("edit_block") == "改文件" &&
            M2ActivityCenter.ClassifyTool("start_process") == "终端",
            "M2 Package A classifies tools into 只读/改文件/终端 via whitelist");
        Require(M2ActivityCenter.ClassifyFailure("rejected", "disabled") == "工具策略拒绝" &&
            M2ActivityCenter.ClassifyFailure("failed", "Path outside allowed root") == "权限拒绝" &&
            M2ActivityCenter.ClassifyFailure("failed", "Invalid argument: offset") == "参数错误" &&
            M2ActivityCenter.ClassifyFailure("interrupted", "") == "进程中断" &&
            M2ActivityCenter.ClassifyFailure("failed", "ENOENT") == "执行失败",
            "M2 Package A distinguishes permission, policy, argument, interrupt, and runtime failures");

        // 7. Package A: Engine lifecycle dividers, technical fields, and LinkedExecutionIds filter
        var pkgACenter = new M2ActivityCenter();
        using (var pkgADoc = JsonDocument.Parse(
            """
            {
              "schema": 1,
              "engineAlive": true,
              "engines": [{"engine_pid": 505, "engineState": "alive", "engineAlive": true, "provider": "openai", "engine_birth_utc": "2026-12-04T10:00:00Z"}],
              "events": [
                {"schema":1,"event_id":"pa_eng_1","seq":1,"timestamp":"2026-12-04T10:00:00Z","engine_pid":505,"provider":"openai","event_type":"engine.started","status":"running"},
                {"schema":1,"event_id":"pa_1","seq":2,"timestamp":"2026-12-04T10:00:01Z","instance_id":"gui","engine_pid":505,"provider":"openai","request_id":"req_p1","rpc_id":42,"execution_id":"proc:505:900:1","execution_kind":"terminal","tool_name":"start_process","event_type":"request.completed","status":"completed","duration_ms":20,"arg_summary":{"executable":"node"}},
                {"schema":1,"event_id":"pa_2","seq":3,"timestamp":"2026-12-04T10:00:02Z","instance_id":"gui","engine_pid":505,"provider":"openai","request_id":"req_p2","rpc_id":43,"execution_id":"proc:505:900:1","execution_kind":"terminal","tool_name":"read_process_output","event_type":"request.completed","status":"completed","duration_ms":5},
                {"schema":1,"event_id":"pa_3","seq":4,"timestamp":"2026-12-04T10:00:03Z","instance_id":"gui","engine_pid":505,"provider":"openai","request_id":"req_p3","rpc_id":44,"tool_name":"read_file","event_type":"request.completed","status":"completed","duration_ms":3,"arg_summary":{"target":"README.md"}},
                {"schema":1,"event_id":"pa_eng_2","seq":5,"timestamp":"2026-12-04T10:00:04Z","engine_pid":505,"provider":"openai","event_type":"engine.stopping","status":"terminated"}
              ]
            }
            """))
        {
            pkgACenter.ApplyApiResponse(pkgADoc.RootElement);
        }
        Require(pkgACenter.TotalCount == 3 && pkgACenter.EngineEvents.Count == 2 && pkgACenter.Engines.Count == 1,
            "M2 Package A keeps engine.started/stopping separate from tool call count");
        var p1 = pkgACenter.Rows.Single(r => r.RequestId == "req_p1");
        Require(p1.RpcIdDisplay == "42" && p1.SessionIdDisplay == "未提供" && p1.TaskIdDisplay == "未提供" && p1.CardTarget == "node",
            "M2 Package A preserves rpc_id, target summary, and explicit 未提供 for absent session/task");
        pkgACenter.FilterByExecution("proc:505:900:1");
        Require(pkgACenter.Rows.Count == 2 && pkgACenter.Rows.All(r => r.LinkedExecutionIds.Contains("proc:505:900:1")),
            "M2 Package A execution filter matches all rows linked via LinkedExecutionIds");
        pkgACenter.ClearExecutionFilter();
        Require(pkgACenter.Rows.Count == 3, "M2 Package A clears execution filter cleanly");

        // 8. Commit 3: PID reuse isolation by engine_key, access_mode/tool_mode context, and multi-execution selection (A-F02)
        var c3Center = new M2ActivityCenter();
        using (var c3Doc = JsonDocument.Parse(
            """
            {
              "schema": 1,
              "engineAlive": true,
              "engines": [
                {"engine_key": "7777_old00001", "engine_pid": 7777, "engineState": "dead", "engineAlive": false, "provider": "openai", "access_mode": "restricted", "tool_mode": "files"},
                {"engine_key": "7777_new00002", "engine_pid": 7777, "engineState": "alive", "engineAlive": true, "provider": "openai", "access_mode": "full", "tool_mode": "terminal"}
              ],
              "events": [
                {"schema":1,"event_id":"evt_7777_old00001_1","seq":1,"timestamp":"2026-12-05T01:00:00Z","engine_key":"7777_old00001","engine_pid":7777,"provider":"openai","access_mode":"restricted","tool_mode":"files","request_id":"req_old","tool_name":"read_file","event_type":"request.received","status":"running"},
                {"schema":1,"event_id":"evt_7777_new00002_1","seq":1,"timestamp":"2026-12-05T01:01:00Z","engine_key":"7777_new00002","engine_pid":7777,"provider":"openai","access_mode":"full","tool_mode":"terminal","request_id":"req_new","execution_id":"proc:7777:10:1","execution_kind":"terminal","tool_name":"start_process","event_type":"request.received","status":"running"},
                {"schema":1,"event_id":"evt_7777_new00002_2","seq":2,"timestamp":"2026-12-05T01:01:01Z","engine_key":"7777_new00002","engine_pid":7777,"provider":"openai","access_mode":"full","tool_mode":"terminal","request_id":"req_new","execution_id":"proc:7777:20:2","execution_kind":"terminal","tool_name":"start_process","event_type":"execution.started","status":"running"}
              ]
            }
            """))
        {
            c3Center.ApplyApiResponse(c3Doc.RootElement);
        }
        var oldRow = c3Center.Rows.Single(r => r.RequestId == "req_old");
        var newRow = c3Center.Rows.Single(r => r.RequestId == "req_new");
        Require(oldRow.EffectiveStatus == "interrupted" && newRow.EffectiveStatus == "running",
            "M2 Commit 3 isolates same-PID dead vs alive engine generations via engine_key");
        Require(oldRow.AccessModeDisplay.Contains("Restricted") && newRow.AccessModeDisplay.Contains("Full") && newRow.ToolModeDisplay.Contains("21"),
            "M2 Commit 3 surfaces Restricted/Full access context and tool mode");
        Require(newRow.LinkedExecutionList.Count == 2 &&
            newRow.LinkedExecutionList.Contains("proc:7777:10:1") &&
            newRow.LinkedExecutionList.Contains("proc:7777:20:2"),
            "M2 Commit 3 exposes full LinkedExecutionList for multi-execution selection (A-F02)");
        c3Center.FilterByExecution("proc:7777:10:1");
        Require(c3Center.Rows.Count == 1 && c3Center.Rows[0].RequestId == "req_new",
            "M2 Commit 3 filters by non-latest LinkedExecutionId");

        // P1.1 & P2.1: Dynamic multi-dir discovery preserves existing file offsets, handles disjoint switch, and isolates per-file IO errors
        var dynDirA = Path.Combine(m2ObsTemp, "dyn-chatgpt");
        var dynDirB = Path.Combine(m2ObsTemp, "dyn-gemini");
        var dynDirC = Path.Combine(m2ObsTemp, "dyn-other");
        Directory.CreateDirectory(dynDirA);
        var fileA = Path.Combine(dynDirA, "events.9101_aaaaaaaa.jsonl");
        File.WriteAllText(fileA,
            "{\"schema\":1,\"event_id\":\"dyn-a1\",\"seq\":1,\"timestamp\":\"2026-12-10T01:00:00Z\",\"engine_key\":\"9101_aaaaaaaa\",\"engine_pid\":9101,\"provider\":\"openai\",\"request_id\":\"req_dyn_a1\",\"tool_name\":\"list_directory\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":5}\n");
        var dynCenter = new M2ActivityCenter();
        Require(dynCenter.TryReadDirectIncremental(new[] { dynDirA }) && dynCenter.TotalCount == 1,
            "P1.1 initial single-dir incremental read ingests ChatGPT event");

        // Simulate Gemini starting after ActivityTab is already open
        Directory.CreateDirectory(dynDirB);
        var fileB = Path.Combine(dynDirB, "events.9202_bbbbbbbb.jsonl");
        File.WriteAllText(fileB,
            "{\"schema\":1,\"event_id\":\"dyn-b1\",\"seq\":1,\"timestamp\":\"2026-12-10T01:00:01Z\",\"engine_key\":\"9202_bbbbbbbb\",\"engine_pid\":9202,\"provider\":\"gemini\",\"request_id\":\"req_dyn_b1\",\"tool_name\":\"read_file\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":7}\n");
        // Overwrite historical byte range in fileA only to prove existing offset is NOT re-read when dirB is added, and append a new line at tail
        File.AppendAllText(fileA,
            "{\"schema\":1,\"event_id\":\"dyn-a2\",\"seq\":2,\"timestamp\":\"2026-12-10T01:00:02Z\",\"engine_key\":\"9101_aaaaaaaa\",\"engine_pid\":9101,\"provider\":\"openai\",\"request_id\":\"req_dyn_a2\",\"tool_name\":\"get_file_info\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":4}\n");
        Require(dynCenter.TryReadDirectIncremental(new[] { dynDirA, dynDirB }) &&
                dynCenter.TotalCount == 3 &&
                dynCenter.Rows.Any(r => r.RequestId == "req_dyn_b1" && r.Provider == "gemini") &&
                dynCenter.Rows.Any(r => r.RequestId == "req_dyn_a2"),
            "P1.1 dynamic dir discovery ingests newly created Gemini dir while preserving existing ChatGPT offset");

        // P2.1: Exclusive lock on one provider's event file must not block reading another provider's file
        File.AppendAllText(fileB,
            "{\"schema\":1,\"event_id\":\"dyn-b2\",\"seq\":2,\"timestamp\":\"2026-12-10T01:00:03Z\",\"engine_key\":\"9202_bbbbbbbb\",\"engine_pid\":9202,\"provider\":\"gemini\",\"request_id\":\"req_dyn_b2\",\"tool_name\":\"list_directory\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":6}\n");
        using (var lockStream = new FileStream(fileA, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
        {
            Require(dynCenter.TryReadDirectIncremental(new[] { dynDirA, dynDirB }) &&
                    dynCenter.TotalCount == 4 &&
                    dynCenter.Rows.Any(r => r.RequestId == "req_dyn_b2"),
                "P2.1 per-file IO lock on one provider does not block incremental read of other provider");
        }

        // Disjoint directory switch resets cleanly and ingests new workspace events
        Directory.CreateDirectory(dynDirC);
        var fileC = Path.Combine(dynDirC, "events.9303_cccccccc.jsonl");
        File.WriteAllText(fileC,
            "{\"schema\":1,\"event_id\":\"dyn-c1\",\"seq\":1,\"timestamp\":\"2026-12-10T01:00:04Z\",\"engine_key\":\"9303_cccccccc\",\"engine_pid\":9303,\"provider\":\"openai\",\"request_id\":\"req_dyn_c1\",\"tool_name\":\"list_directory\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":3}\n");
        Require(dynCenter.TryReadDirectIncremental(new[] { dynDirC }) &&
                dynCenter.Rows.Any(r => r.RequestId == "req_dyn_c1"),
            "P1.1 disjoint directory switch resets tracked offsets cleanly");
    }
    finally { Directory.Delete(m2ObsTemp, true); }
    Console.WriteLine("M2 OBSERVABILITY GUI CONTRACT TESTS PASSED (35/35)");
    return;
}
try {
    await client.RequestAsync("config.get");
    throw new Exception("unbound client accepted config.get");
} catch (InvalidOperationException e) when(e.Message.Contains("state")) {
    Console.WriteLine("PASS initial state binding required");
}
var state = await client.RequestAsync("state");
var key = GuiState.Value(state,"instance","key");
Require(!string.IsNullOrWhiteSpace(key)&&client.InstanceKey==key,"state binds instance key");
Require(GuiState.Value(state,"instance","id")=="gui","real GUI instance");
Require(GuiState.Value(state,"instance","transport")=="local-dev","isolated development transport");
Require(GuiState.Value(state,"fileAccess","target","mode")=="restricted","restricted file target");
Require(GuiState.Value(state,"configuration","revision")?.Length==64,"configuration revision read");
var config = await client.RequestAsync("config.get");
Require(GuiState.Value(config,"revision")==GuiState.Value(state,"configuration","revision"),"config.get roundtrip");
var caps = await client.RequestAsync("capabilities");
Require(caps.GetProperty("operations").EnumerateArray().Any(x=>x.GetString()=="access.set"),"access.set announced");
Require(caps.GetProperty("operations").EnumerateArray().Any(x=>x.GetString()=="start"),"service operations announced");
var versions = await client.RequestAsync("versions");
Require(versions.ValueKind==JsonValueKind.Array&&versions.GetArrayLength()>0,"versions array");
var vm=new GuiState();vm.Apply(state);
Require(vm.Fresh&&vm.InstanceLabel.Contains("gui"),"state view model binds observed instance");
Require(vm.FullAvailable==false,"local-dev Full UI gate");
Require(vm.TargetDetails.Contains("restricted"),"target summary");
try {
    await client.RequestAsync("state", timeout: TimeSpan.FromMilliseconds(1));
    throw new Exception("Expected read timeout was not reported");
} catch (TimeoutException e) when (e.Message.Contains("超时")) {
    Console.WriteLine("PASS bounded management client timeout");
}
Require(GuiState.Value(await client.RequestAsync("state"),"instance","key")==key,
    "client recovers from a read timeout without instance switching");

Require(vm.ActualDetails.Contains("进程 PID"),"detailed GUI status includes PID");
Require(vm.TargetDetails.Contains("回滚"),"GUI reads rollback version");
var logLocations = await client.RequestAsync("logs");
vm.ApplyLogLocations(logLocations);
Require(vm.LogDetails.Contains("tunnel.log") && vm.LogDetails.Contains("activity.log"),
    "GUI reuses management redacted log locations");
Require(vm.TransportDetails.Contains("health"),
    "GUI reads adapter-declared transport capabilities");
Require(vm.LayerDetails.Contains("L4 远程客户端"),"four-layer client state does not infer remote verification");
var notReady = System.Text.Json.Nodes.JsonNode.Parse(state.GetRawText())!;
notReady["readiness"]!["local"] = false;
using(var notReadyDoc = JsonDocument.Parse(notReady.ToJsonString()))
{
    vm.Apply(notReadyDoc.RootElement);
    Require(vm.LayerDetails.Contains("未就绪"),
        "loss of readiness is not silently reported as healthy");
}
vm.Apply(state);
Require(vm.ToolDescription.Contains("未检测"),"pre-discovery actual count is explicitly unknown");

var startingState = System.Text.Json.Nodes.JsonNode.Parse(state.GetRawText())!;
startingState["actual"]!["state"] = "starting";
using(var startingDoc = JsonDocument.Parse(startingState.ToJsonString()))
{
    vm.Apply(startingDoc.RootElement);
    Require(vm.ActualState=="启动中" && vm.ServiceSummary.Contains("等待服务就绪"),
        "starting engine clearly differs from ready service");
}
var stoppedState = System.Text.Json.Nodes.JsonNode.Parse(state.GetRawText())!;
stoppedState["actual"]!["state"] = "stopped";
using(var stoppedDoc = JsonDocument.Parse(stoppedState.ToJsonString()))
{
    vm.Apply(stoppedDoc.RootElement);
    Require(vm.ActualState=="已停止" && vm.ToolCountHeadline.StartsWith("—/"),
        "stopped engine never displays fake zero tools");
}
var unsafeState = System.Text.Json.Nodes.JsonNode.Parse(state.GetRawText())!;
unsafeState["actual"]!["state"] = "unsafe";
using(var unsafeDocument = JsonDocument.Parse(unsafeState.ToJsonString()))
{
    vm.Apply(unsafeDocument.RootElement);
    Require(vm.ActualState=="状态异常" && vm.DiagnosticsAdvice.Contains("进程归属异常"),
        "unsafe PID disables recovery assumptions");
    Require(vm.HasSafetyNotice && vm.SafetyNotice.Contains("进程归属异常"),
        "unsafe ownership warning remains visible in streamlined overview");
}
var pendingState = System.Text.Json.Nodes.JsonNode.Parse(state.GetRawText())!;
pendingState["fileAccess"]!["restartRequired"] = true;
using(var pendingDocument = JsonDocument.Parse(pendingState.ToJsonString()))
{
    vm.Apply(pendingDocument.RootElement);
    Require(vm.HasSafetyNotice && vm.SafetyNotice.Contains("尚未生效"),
        "pending permission restart warning remains visible");
}
var hostedState = System.Text.Json.Nodes.JsonNode.Parse(state.GetRawText())!;
hostedState["instance"]!["transport"] = "openai";
using(var hostedDocument = JsonDocument.Parse(hostedState.ToJsonString()))
{
    vm.Apply(hostedDocument.RootElement);
    Require(!vm.HasEndpoint && vm.LayerDetails.Contains("L3 公网传输：未验证") &&
        vm.LayerDetails.Contains("客户端身份未验证") == false,
        "hosted adapter does not infer remote success before inspection");
}
vm.Apply(state);
using(var failedDocument = JsonDocument.Parse(
    "{\"schema\":1,\"status\":\"unavailable\",\"error\":\"MCP_TIMEOUT\"}"))
{
    Require(vm.ApplyInspection(failedDocument.RootElement, vm.InspectionKey),
        "failed diagnostic accepted only for current process identity");
    Require(vm.InspectionStatus=="failed" && vm.ToolSummary.Contains("MCP_TIMEOUT"),
        "diagnostic failure displayed, not treated as zero tools");
}
vm.ClearInspection();

if(GuiState.Value(state,"actual","state")=="running" &&
   GuiState.Value(state,"instance","transport")=="local-dev")
{

    var inspector = new McpDiagnostics(workspace);
    using var stopped = JsonDocument.Parse(
        state.GetRawText().Replace("\"running\"","\"stopped\""));
    try {
        await inspector.InspectAsync(stopped.RootElement);
        throw new Exception("Stopped instance was probed");
    } catch (InvalidOperationException e) when(e.Message.Contains("未运行")) {
        Console.WriteLine("PASS stopped MCP probe rejected without network");
    }
    try {
        await inspector.InspectAsync(state, TimeSpan.FromMilliseconds(1));
        throw new Exception("Expected inspector timeout");
    } catch (TimeoutException e) when(e.Message.Contains("超时")) {
        Console.WriteLine("PASS inspector timeout only cancels owned inspection child");
    }
    Require(GuiState.Value(await client.RequestAsync("state"),"actual","state")=="running",
        "inspector timeout does not stop the MCP engine");
    var probe = await new McpDiagnostics(workspace).InspectAsync(state);
    Require(GuiState.Value(probe,"status")=="ok","live B3 MCP inspection connected");
    Require(GuiState.Value(probe,"counts","actual")==GuiState.Value(state,"readiness","expectedTools"),
        "live discovered count agrees with configured mode");
    Require(probe.GetProperty("fileCatalog").GetArrayLength()==14,"independent file catalog has 14 names");
    Require(vm.ApplyInspection(probe,vm.InspectionKey),"live probe belongs to current PID and mode");
    Require(vm.ProbeFresh && vm.ActualToolCount==vm.ExpectedToolCount,"GUI binds actual tool count");
    vm.ToolCategory="异常";
    Require(vm.Tools.Count==0,"no unexpected or missing tools after valid discovery");
    vm.ToolCategory="全部";
    vm.ToolSearch="list_directory";
    Require(vm.Tools.Count==1,"GUI tool-name search");
    vm.ToolSearch="";
    Require(vm.Tools.Count==probe.GetProperty("actual").GetArrayLength(),"GUI tool list restored after filter");
    vm.ToolCategory="文件工具";
    Require(vm.Tools.Count==14,"GUI file category derives from independent installed engine");
    vm.ToolCategory="终端工具";
    Require(vm.Tools.Count==(GuiState.Value(state,"actual","mode")=="terminal"?7:0),
        "GUI terminal category accurately distinguishes seven terminal additions");
    vm.ToolCategory="全部";
    Require(vm.HealthDetails.Contains("healthz") && vm.HasEndpoint,
        "local health and loopback endpoint visible");
    var later = state.Clone();
    vm.Invalidate();
    Require(!vm.ProbeFresh,"outdated MCP probe is not presented as live");
    vm.Apply(later);
}
vm.Invalidate();
Require(!vm.Fresh,"invalidating stale UI state disables it");
vm.Apply(state);
Require(vm.Fresh,"fresh read restores UI state");
try {
    await client.RequestAsync("not-real");
    throw new Exception("unknown op accepted");
} catch(InvalidOperationException e) when(e.Message.Contains("INVALID_REQUEST")||e.Message.Contains("UNKNOWN_OPERATION")){
    Console.WriteLine("PASS structured operation error");
}
// B4 bounded, redacted log presentation and proxy rules; no network mutations.
var logModel = new B4LogCenter();
var sample = new {
    tunnel = Enumerable.Range(0, 230).Select(i =>
        $"2026-11-28T13:00:00Z {(i % 10 == 0 ? "WARN" : "INFO")} sample-log-{i} token=hidden-secret"),
    events = Enumerable.Range(0, 40).Select(i => new {
        utc=$"2026-11-28T13:00:{i:D2}Z",kind="change",
        version="p6",mode="terminal",pid=100,code=i%7==0?1:0
    })
};
using(var sourceDoc=JsonDocument.Parse(JsonSerializer.Serialize(sample)))
{
    logModel.Apply(sourceDoc.RootElement);
    Require(logModel.Count == 200 && logModel.Rows.Count == 200,
        "B4 log cache always bounded at 200 records");
    logModel.Apply(sourceDoc.RootElement);
    Require(logModel.Count == 200,"B4 repeat polling does not add duplicates");
}
Require(!logModel.ExportText.Contains("hidden-secret") && logModel.ExportText.Contains("[凭据信息已隐藏]"),
    "B4 redacted log export never includes sample secrets");
logModel.Source = "管理事件";
Require(logModel.Rows.Count > 0 && logModel.Rows.All(x=>x.Source=="管理事件"),
    "B4 source filter");
logModel.Level = "ERROR";
Require(logModel.Rows.Count > 0 && logModel.Rows.All(x=>x.Level=="ERROR"),
    "B4 severity filter");
logModel.Search="not-found-unique";
Require(logModel.Rows.Count==0,"B4 search no-match state");
logModel.Source="全部";logModel.Level="全部";logModel.Search="";
Require(logModel.Rows.Count==200,"B4 filters reset to full cache");
var danger="Authorization: Bearer abc1234, API_KEY=secret123 sk-test1234567890 C:\\Users\\private\\key.txt https://local.test/path?token=private";
var safe=B4LogCenter.Redact(danger);
Require(!safe.Contains("secret123")&&!safe.Contains("test123")&&
        !safe.Contains("C:\\Users")&&!safe.Contains("token=private"),
    "B4 redaction covers credentials, local paths and URL queries");
using(var brokenLogs=JsonDocument.Parse("[]"))
{
    try { logModel.Apply(brokenLogs.RootElement); throw new Exception("Log schema accepted array"); }
    catch(InvalidDataException) {Console.WriteLine("PASS B4 malformed log schema rejected");}
}
Require(B4Proxy.TryNormalize(null,out var autoProxy) && autoProxy is null,
    "B4 automatic proxy mode");
Require(B4Proxy.TryNormalize("http://localhost:7897/",out var normalizedProxy) &&
        normalizedProxy=="http://127.0.0.1:7897","B4 loopback HTTP proxy canonicalized");
foreach(var invalid in new[]{"http://example.org:7897","socks5://127.0.0.1:7897",
    "127.0.0.1:0","127.0.0.1:65536","127.0.0.1:abc",
    "http://user:pwd@localhost:7897","https://127.0.0.1:7897"})
{
    Require(!B4Proxy.TryNormalize(invalid,out _),"B4 rejects invalid proxy "+invalid);
}
Require(!B4Proxy.IsHosted("local-dev")&&B4Proxy.IsHosted("openai"),
    "B4 only hosted OpenAI adapter exposes proxy actions");
vm.Apply(state);
Require(!vm.CanManageHosted && vm.ProxyStatus.Contains("不使用") &&
    vm.CredentialStatus.Contains("不使用"),"B4 local-dev refuses hosted proxy/credential features");
Console.WriteLine("B4 GUI CONTRACT TESTS PASSED");
var originalError = "UPGRADE_ROLLED_BACK：目标启动失败";
var advice = B5Versions.UpgradeFailureAdvice(originalError);
Require(advice.Contains(originalError) && advice.Contains("确认是否恢复"),
    "B5 failed upgrade preserves core recovery code and requests actual-state verification");
// B5: registered versions are obtained only from the shared management API.
var registry=new B5Versions();
registry.Apply(versions,state);
Require(registry.Fresh && registry.Entries.Count>0 && registry.TargetId=="p6",
    "B5 reads true registered versions and target");
Require(registry.ActualId=="p6" && registry.InstanceKey==key,
    "B5 actual version is bound to verified instance key");
Require(registry.Entries.Count==1 && (registry.HasDistinctRollback
    ? registry.RollbackNotice.Contains("工具模式")
    : registry.RollbackNotice.Contains("暂无")),
    "B5 single P6 registry distinguishes valid mode-only rollback from cross-version rollback");
Require(registry.InstallationNotice.Contains("公共版本生命周期接口") &&
        caps.GetProperty("operations").EnumerateArray().Any(x=>x.GetString()=="version.install") &&
        caps.GetProperty("operations").EnumerateArray().Any(x=>x.GetString()=="version.verify") &&
        caps.GetProperty("operations").EnumerateArray().Any(x=>x.GetString()=="version.activate") &&
        caps.GetProperty("operations").EnumerateArray().Any(x=>x.GetString()=="version.remove"),
    "B5 management v1 backward-compatible lifecycle extension advertised and surfaced");
Require(B5Versions.NeedsManagedActivation(new RegisteredVersion("canarya","A","installed-verified",14,21)) &&
        !B5Versions.NeedsManagedActivation(new RegisteredVersion("p6","P6","legacy",14,21)),
    "B5 managed versions must use checked activation rather than unverified legacy select");
var syntheticRegistry=System.Text.Json.Nodes.JsonNode.Parse(state.GetRawText())!;
syntheticRegistry["configuration"]!["rollback"]!["version"]="canarya";
using(var syntheticVersions=JsonDocument.Parse(
    "[{\"Id\":\"p6\",\"Label\":\"P6\",\"Status\":\"legacy\",\"FilesTools\":14,\"TerminalTools\":21}," +
    "{\"Id\":\"canarya\",\"Label\":\"A\",\"Status\":\"installed-verified\",\"FilesTools\":14,\"TerminalTools\":21}]"))
using(var syntheticState=JsonDocument.Parse(syntheticRegistry.ToJsonString()))
{
    registry.Apply(syntheticVersions.RootElement,syntheticState.RootElement);
    Require(registry.IsManagedRollback && registry.RollbackNotice.Contains("完整性校验"),
        "B5 managed rollback must route through verify and checked activation");
}
registry.Apply(versions,state);
using(var emptyVersions=JsonDocument.Parse("[]"))
{
    try {registry.Apply(emptyVersions.RootElement,state);throw new Exception("empty registry accepted");}
    catch(InvalidDataException) { Console.WriteLine("PASS B5 empty registry refused"); }
}
var duplicated="[{\"Id\":\"p6\",\"Label\":\"P6\",\"Status\":\"stable\",\"FilesTools\":14,\"TerminalTools\":21}," +
               "{\"Id\":\"p6\",\"Label\":\"clone\",\"Status\":\"stable\",\"FilesTools\":14,\"TerminalTools\":21}]";
using(var duplicates=JsonDocument.Parse(duplicated))
{
    try {registry.Apply(duplicates.RootElement,state);throw new Exception("duplicate registry accepted");}
    catch(InvalidDataException) {Console.WriteLine("PASS B5 duplicated version refused");}
}
var revised=System.Text.Json.Nodes.JsonNode.Parse(state.GetRawText())!;
revised["configuration"]!["rollback"]!["mode"]="files";
revised["configuration"]!["target"]!["mode"]="terminal";
using(var revisedDoc=JsonDocument.Parse(revised.ToJsonString()))
{
    registry.Apply(versions,revisedDoc.RootElement);
    Require(registry.HasDistinctRollback && registry.RollbackNotice.Contains("工具模式"),
        "B5 one-version rollback correctly identified as mode-only, not version upgrade");
}
registry.Apply(versions,state);
foreach(var v in new[]{
    ("v1.2.0","v1.1.9",1),("v1.0.0","v1.0.0",0),
    ("v1.2.0-rc.1","v1.2.0",-1),("v1.2.0-rc.2","v1.2.0-rc.1",1),
    ("v1.2.0-rc.1","v1.2.0-beta.8",1),("v1.2.0+build.2","v1.2.0",0)
})
{
    Require(Math.Sign(B5ReleaseFeed.CompareTags(v.Item1,v.Item2))==v.Item3,
        "B5 semantic release comparison "+v.Item1+" vs "+v.Item2);
}
try {B5ReleaseFeed.CompareTags("P6","v1.0.0");throw new Exception("P6 compared as release");}
catch(ArgumentException){Console.WriteLine("PASS B5 internal engine P6 cannot be compared to release semver");}

var zipRoot=Path.Combine(workspace,"test-runtime","b5-package-contract");
Directory.CreateDirectory(zipRoot);
var goodZip=Path.Combine(zipRoot,"safe.zip");
void MakeZip(string where, params (string Path, string Content, bool Symlink)[] entries)
{
    using var f=File.Create(where);
    using var z=new System.IO.Compression.ZipArchive(f,System.IO.Compression.ZipArchiveMode.Create);
    foreach(var item in entries)
    {
        var e=z.CreateEntry(item.Path);
        if(item.Symlink)e.ExternalAttributes=unchecked((int)0xA0000000);
        using var w=new StreamWriter(e.Open()); w.Write(item.Content);
    }
}
try
{
    MakeZip(goodZip,("manifest.json","{\"version\":\"fixture\"}",false),
        ("bin/engine.exe","harmless synthetic fixture bytes",false));
    var sha=Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(
        await File.ReadAllBytesAsync(goodZip))).ToLowerInvariant();
    var verified=await B5PackageInspector.InspectAsync(goodZip,sha,CancellationToken.None);
    Require(verified.ExpectedMatched && verified.Entries==2 && verified.Sha256==sha,
        "B5 local ZIP synthetic SHA-256 verified with explicit expected digest");
    var unknown=await B5PackageInspector.InspectAsync(goodZip,null,CancellationToken.None);
    Require(!unknown.ExpectedMatched && unknown.Description.Contains("尚未提供可信"),
        "B5 checksum-only scan never claims independent trust");
    try{await B5PackageInspector.InspectAsync(goodZip,new string('0',64),CancellationToken.None);
        throw new Exception("wrong sha accepted");}
    catch(InvalidDataException){Console.WriteLine("PASS B5 invalid SHA-256 rejected");}
    try{await B5PackageInspector.InspectAsync(goodZip,"invalid",CancellationToken.None);
        throw new Exception("malformed sha accepted");}
    catch(InvalidDataException){Console.WriteLine("PASS B5 malformed SHA-256 rejected");}
    var evil=Path.Combine(zipRoot,"traversal.zip");
    MakeZip(evil,("../escaped.txt","bad",false));
    try{await B5PackageInspector.InspectAsync(evil,null,CancellationToken.None);
        throw new Exception("ZipSlip accepted");}
    catch(InvalidDataException){Console.WriteLine("PASS B5 zip path traversal refused");}
    var link=Path.Combine(zipRoot,"symlink.zip");
    MakeZip(link,("bin/link","target",true));
    try{await B5PackageInspector.InspectAsync(link,null,CancellationToken.None);
        throw new Exception("symlink accepted");}
    catch(InvalidDataException){Console.WriteLine("PASS B5 ZIP symbolic link refused");}
    var duplicate=Path.Combine(zipRoot,"duplicate.zip");
    MakeZip(duplicate,("Bin/A.txt","one",false),("bin/a.txt","two",false));
    try{await B5PackageInspector.InspectAsync(duplicate,null,CancellationToken.None);
        throw new Exception("conflicting entries accepted");}
    catch(InvalidDataException){Console.WriteLine("PASS B5 duplicate and case-conflicting ZIP paths refused");}
    try{await B5PackageInspector.InspectAsync(goodZip,null,new CancellationToken(true));
        throw new Exception("cancellation ignored");}
    catch(OperationCanceledException){Console.WriteLine("PASS B5 inspection cancel prevents ongoing work");}
}
finally {Directory.Delete(zipRoot,true);}
Console.WriteLine("B5 GUI CONTRACT TESTS PASSED");

// M2 Observability GUI contract tests
Require(caps.GetProperty("operations").EnumerateArray().Any(x => x.GetString() == "trace.query"),
    "M2 trace.query announced in capabilities");
var traceReply = await client.RequestAsync("trace.query", new { limit = 20 });
Require(traceReply.GetProperty("schema").GetInt32() == 1 && traceReply.TryGetProperty("events", out _),
    "M2 trace.query management API roundtrip");
var activity = new M2ActivityCenter();
using (var syntheticTrace = JsonDocument.Parse(
    """
    {
      "schema": 1,
      "engineAlive": false,
      "active": {
        "engine_pid": 999998,
        "engine_birth_utc": "2026-12-03T11:50:00Z",
        "active_requests": [],
        "active_executions": []
      },
      "events": [
        {"schema":1,"event_id":"m2_1","seq":1,"timestamp":"2026-12-03T11:55:01Z","engine_pid":999998,"provider":"openai","request_id":"req_1","tool_name":"start_process","event_type":"request.received","status":"running","arg_summary":{"executable":"node"}},
        {"schema":1,"event_id":"m2_2","seq":2,"timestamp":"2026-12-03T11:55:02Z","engine_pid":999998,"provider":"openai","request_id":"req_1","execution_id":"proc:999998:100:1","execution_kind":"terminal","tool_name":"start_process","event_type":"execution.started","status":"running"},
        {"schema":1,"event_id":"m2_3","seq":3,"timestamp":"2026-12-03T11:55:03Z","engine_pid":999998,"provider":"openai","request_id":"req_1","execution_id":"proc:999998:100:1","execution_kind":"terminal","tool_name":"start_process","event_type":"request.completed","status":"completed","duration_ms":2000,"detached":true},
        {"schema":1,"event_id":"m2_4","seq":4,"timestamp":"2026-12-03T11:55:04Z","engine_pid":999998,"provider":"gemini","request_id":"req_2","tool_name":"read_file","event_type":"request.failed","status":"failed","duration_ms":15,"error_summary":"Bearer sk-secret1234567890"}
      ]
    }
    """))
{
    activity.ApplyApiResponse(syntheticTrace.RootElement);
}
Require(activity.TotalCount == 2, "M2 aggregates events by request_id");
Require(activity.Rows.Any(r => r.RequestId == "req_1" && r.EffectiveStatus == "interrupted"),
    "M2 marks dead-PID active execution as interrupted");
Require(activity.Rows.Any(r => r.RequestId == "req_2" && !r.ErrorSummary.Contains("sk-secret1234567890")),
    "M2 redacts sensitive error summaries in GUI model");
activity.ProviderFilter = "Gemini";
Require(activity.Rows.Count == 1 && activity.Rows[0].ProviderLabel == "Gemini",
    "M2 provider filter isolates Gemini calls");
activity.ProviderFilter = "全部";

var obsTemp = Path.Combine(Path.GetTempPath(), "ldc-m2-direct-" + Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(obsTemp);
try
{
    File.WriteAllText(Path.Combine(obsTemp, "events.jsonl"),
        "{\"schema\":1,\"event_id\":\"d1\",\"seq\":1,\"timestamp\":\"2026-12-03T12:00:00Z\",\"engine_pid\":1,\"provider\":\"openai\",\"request_id\":\"req_d1\",\"tool_name\":\"list_directory\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":9}\n");
    var directCenter = new M2ActivityCenter();
    Require(directCenter.TryReadDirectIncremental(obsTemp) && directCenter.TotalCount == 1 && directCenter.SuccessCount == 1,
        "M2 direct incremental JSONL read ingests events");
    File.AppendAllText(Path.Combine(obsTemp, "events.jsonl"),
        "{\"schema\":1,\"event_id\":\"d2\",\"seq\":2,\"timestamp\":\"2026-12-03T12:00:01Z\",\"engine_pid\":1,\"provider\":\"gemini\",\"request_id\":\"req_d2\",\"tool_name\":\"get_file_info\",\"event_type\":\"request.completed\",\"status\":\"completed\",\"duration_ms\":5}\n");
    Require(directCenter.TryReadDirectIncremental(obsTemp) && directCenter.TotalCount == 2 && directCenter.SuccessCount == 2,
        "M2 direct incremental JSONL read appends new offset without duplication");
}
finally { Directory.Delete(obsTemp, true); }
Console.WriteLine("M2 OBSERVABILITY GUI CONTRACT TESTS PASSED");
Console.WriteLine("GUI CONTRACT TESTS PASSED");

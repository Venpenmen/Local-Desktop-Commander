# Local DC M2：调用过程可视化（运行时可观测性）

## 1. 设计目标与边界

M2 为 Local Desktop Commander 建立统一、只读、非阻塞的运行时调用可观测体系，覆盖 ChatGPT（OpenAI Tunnel）、Gemini（独立适配器/未来统一集成）与本地开发代理。

- **只展示真实事件**：仅采集 LDC 运行时真实接收的 MCP `tools/call` 请求与底层终端/搜索执行体状态，不读取也不展示 AI 隐藏思考链。
- **不破坏原有契约与权限**：不改变 14/21 工具清单、Restricted/Full 文件权限边界或终端权限声明。
- **隐私红线**：不默认保存文件内容、完整命令参数、绝对路径或凭据；仅保留白名单脱敏摘要与路径/凭据脱敏后的首行错误摘要（≤ 256 字符）。
  - **路径摘要规则（Package B）**：仅在 `restricted` 模式下，经真实路径与重解析点边界校验确认目标位于 `LOCAL_DC_ROOT` 内时输出授权根内相对路径（如 `src/server.ts`）；`full` 模式、授权根外、同前缀兄弟目录、符号链接/Junction 或无法确认边界时一律安全退回 basename。
  - **结果体量统计（Package B）**：`request.completed` / `request.failed` 附带可选纯数字字段 `result_bytes` 与 `result_lines`（直接遍历文本返回块统计 UTF-8 字节数与行数，不保存原始返回内容，统计异常不影响原工具调用）。
- **GUI 关闭不影响引擎**：事件持久化于实例隔离目录 `<runtime>/observability/`，GUI 关闭后引擎与采集继续运行，重开即可恢复。

## 2. 事件存储与保留

- 目录：`${LOCAL_DC_STATE_DIR}/observability/`（运行态为 `engine/runtime/observability/`，测试态为 `engine/test-runtime/observability/`）。
- `events.<engine_key>.jsonl`：按引擎启动代次 `engine_key`（`<engine_pid>_<8位随机boot_id>`）隔离的 Append-only UTF-8 JSONL，单文件上限 2 MiB，超限自动滚动为 `events.<engine_key>.1.jsonl`（每代次总占用 ≤ 4 MiB），彻底消除多进程共享写入、滚动竞争及 Windows PID 重用导致的文件/`event_id`/游标冲突。读取端同时兼容旧 `events.<pid>.jsonl` 与 `events.jsonl`。
- `active.<engine_key>.json`：按 `engine_key` 隔离的原子快照文件，记录 `engine_key`、`engine_pid`、`engine_birth_utc`（基于 OS 进程运行时间反推的真实进程创建时间）、`provider`、`access_mode`（`restricted` / `full`）、`tool_mode`（`files` / `terminal`）、`instance_id` 及当前活跃请求/执行体；读取端按 `(engine_pid, engine_birth_utc)` 校验三态存活状态（`alive` / `dead` / `unknown`）。
- **UI 来源隔离**：携带 `origin: 'ui'` 的控件自刷新调用及 `track_ui_event` 不会进入 Agent 调用观测记录。

## 3. 事件模型（Schema v1）

事件类型：
- 引擎级：`engine.started`、`engine.stopping`
- 请求级：`request.received`、`request.rejected`、`request.completed`、`request.failed`、`request.cancelled`、`request.aborted`
- 执行级：`execution.started`、`execution.waiting_input`、`execution.completed`、`execution.failed`、`execution.terminated`

核心关联字段：
- `event_id`（`evt_<enginePid>_<seq>`）与引擎单调递增序列号 `seq`
- `instance_id`（来自 `LOCAL_DC_INSTANCE_KEY`）、`provider`（来自 `LOCAL_DC_PROVIDER`：`openai` / `gemini` / `local-dev` / `stdio`）
- `request_id`（基于 `AsyncLocalStorage` 并发隔离）、`rpc_id`（JSON-RPC ID）
- `execution_id`（`proc:<enginePid>:<childPid>:<startTs>` 或 `search:<enginePid>:<searchId>`）与 `execution_kind`（`terminal` / `search`）
- `session_id` / `task_id`（可选预留，客户端未显式提供时为 `null`，不进行启发式聚类）

## 4. 管理 API 与 GUI 集成

- 公共管理 API v1 新增只读操作 `trace.query`（通过 `capabilities.operations` 暴露），支持 `limit`、`sinceSeqByEngine`（按引擎 PID 独立游标，避免多引擎 seq 互扰；保留 `sinceSeq` 单引擎兼容）、`provider`、`tool`、`status` 及可选多目录聚合 `extraDirs` / `sources.json`；对已退出的 `engine_pid` 自动将遗留活跃项修正为 `interrupted`，对缺少出生时间的快照标为 `unknown`。详见 [management-api.md](management-api.md)。
- WPF GUI 新增第 7 页 **调用观测**：通过 `trace.query` 校验实例与路径后，支持 800ms 准实时只读多文件独立字节偏移刷新，提供总览计数、来源/状态/关键词筛选、选中调用详情与时间线、脱敏复制与导出，并对行缓存、事件去重集、执行体映射及单行 `LinkedExecutionIds`（≤ 64）施加有界上限。
  - **简洁模式（默认）**：左侧卡片聚焦四要素（来源+操作性质、操作对象、时间与耗时、细分状态徽章），按工具名白名单固定分类为 `只读` / `改文件` / `终端`，并将失败细分为 `权限拒绝`、`工具策略拒绝`、`参数错误`、`进程中断`、`执行失败`。
  - **高级模式（可一键切换，偏好独立持久化于 `%LOCALAPPDATA%\LocalDC\gui-preferences.json`）**：展开引擎三态运行状态与独立 `engine.started/stopping` 启停分隔线、技术详情（`Request ID`、`RPC ID`、`Engine PID`、`Client`、`Instance ID`、`Session ID`、`Task ID`）以及基于完整 `LinkedExecutionIds` 的一键执行体联动筛选。

## 5. 与 M1（Gemini 支线）协作契约

- M1 启动器/桥接器（如 `transports/gemini/bridge.mjs`）在拉起 `engine/stdio.mjs` 时**必须显式注入** `LOCAL_DC_PROVIDER=gemini` 与 `LOCAL_DC_INSTANCE_KEY`（不得依赖 `LOCAL_DC_TRANSPORT` 推断，避免 Restricted 模式下被误判为 `local-dev`）。
- 若 Gemini 引擎与 ChatGPT 引擎使用不同运行目录，M1 集成时可通过主观测目录下的 `sources.json` 或 `trace.query` 的 `extraDirs` 将 Gemini 观测目录纳入聚合查询，无需强行合并两个引擎的运行时目录。

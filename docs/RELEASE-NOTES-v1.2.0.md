# Local Desktop Commander v1.2.0 — 双端 GUI 稳定版

**发行版本：1.2.0（Stable）。**软件版本与 MCP 引擎注册 ID `p6` 相互独立。

## 功能增量

- 统一管理 ChatGPT/OpenAI 和 Gemini Web MCP，两个通道保持独立的运行状态、文件授权根、Restricted/Full 和 Files(14)/Terminal(21) 工具模式。
- Gemini 内置适配器支持网页端 OAuth 与按配置启用的 Cloudflare Named、ngrok、Cloudflare Quick 或外部 HTTPS 通道；不内嵌用户 Tunnel Token 或第三方隧道可执行程序。
- WPF 新增「调用观测」：只读、脱敏、多来源工具调用及后台执行状态；简洁/高级模式、紧凑时间线/卡片视图、引擎面板折叠与偏好持久化。
- Gemini 首次启动/重启的 GUI 调用等待窗口延长，并将管理 Host 启动预算设为支持的最大 60 秒；超时后刷新实际状态而非盲目重复启动。

## 安装、升级与配置边界

- Windows x64 发行包包含 GUI、共享管理核心、OpenAI 适配器、Gemini 生产模块及双方各自锁定的 npm 清单，不包含 node_modules、访问目录、运行状态、DPAPI 凭据或 OAuth 授权文件。
- 新装运行 `Setup-LDC-GUI.cmd`。除原 MCP Engine 生产依赖外，安装器会通过 `transports/gemini/package-lock.json` 执行锁定的 Gemini 生产依赖安装；需具备 Node.js 20+ 与可用的 npm 依赖源。
- **从 v1.1.1 原位升级必须使用新包的升级入口。** 旧版自带 `Update-LDC-GUI.cmd` 无法识别新增的 Gemini 模块。停止目标安装的 ChatGPT/Gemini 通道及 GUI，解压 v1.2.0 ZIP 后，从新包根目录运行 `Upgrade-Existing-LDC-GUI.cmd`，输入旧安装目录、原版 ZIP 路径和发行方独立公布的可信 SHA-256；它调用新包自带更新器，核验 SHA、运行进程与目标目录，交互确认后备份并执行受控升级。不要运行旧版目录中的更新器。
- **首次从 v1.1.1 升级为 v1.2.0 后，再运行一次 `Setup-LDC-GUI.cmd`** 安装 Gemini 运行依赖，之后使用 `Start-LDC-GUI.cmd`。ChatGPT Tunnel ID/Runtime Key 可由受控升级保留；Gemini 仍需单独配置授权根、OAuth 与其使用的公网隧道凭据。
- 旧版维护入口、管理 API v1、原有离线更新/回滚机制继续保留。软件升级不同于 GUI 内部管理的 B5 引擎版本激活。运行中升级和生产替换必须在单独授权窗口进行。

## 已有验证及后续门禁

- **R5 发行工程验收 CLOSED：** RC2 候选 383 文件；隔离全新安装、v1.1.1→RC2 升级、故障注入回滚、383/383 文件 SHA、升级后双端本地 MCP 14 工具及 GUI 启动均通过。
- **R6 自动化验收：** M1 GUI 契约 26/26、Gemini 双端隔离端到端 12/12、M2 Package B 重测 9/9 PASS。首次冷启动新文件写入超时保留为观察项，后续双端官方客户端均已完成新文件创建和回读。
- **R6 GUI 人工验收：** 用户已明确确认 RC2 隔离 GUI 视觉验收通过。
- **R6.2 官方客户端验收通过（RC3 rev2）。** ChatGPT 发现 21 项工具，Gemini Web 发现 14 项工具。两端完成连接、目录枚举、读取、新建及回读，跨授权根读取均被拒绝。工具数量取决于各通道配置。早期绝对路径请求曾被拒绝，最终使用授权根相对路径复验通过。
- **RC3 rev3 增加 Gemini 独立 HTTP 代理。** 默认关闭。运行设置可保存本机回环 HTTP 地址，GUI 和 CLI 共用同一份实例配置。下次启动时由 Host 加载，回环直连。关闭可保留地址，清除会同时关闭。仅此选项要求 Node.js 提供 `http.setGlobalProxyFromEnv`（已在 v24.17.0 测试）。不支持时会明确报错。修改代理后需重启 Gemini 并检查 Host 代理与公网状态。
- **启动可靠性。** Named 启动辅助进程使用 Windows PowerShell 自带模块验证签名和文件权限。GUI 等待 Gemini 启动或重启时，读取管理响应并确认 CLI 已退出。启动调用上限 150 秒，Host 启动预算 60 秒。
- Named 探测对响应头前的超时或连接重置每项最多重试一次，单次最多 8 秒，整轮预算 28 秒。两项元数据及未授权 401 Bearer 校验仍须全部通过，失败后显示 degraded。网络曾间歇失效并恢复。
- 代理服务需自行保持可用。当前版本不自动发现代理或跟随端口变化。TUN、Fake-IP 与网络切换仍可能影响公网可达性。官方客户端功能证据来自 rev2，rev3 对受影响范围定向回归。
- 正式生产实例升级独立于公开发行，须在维护窗口完成备份、升级和实际客户端验收。

参见 `docs/b7-installation.md`、`docs/gui-usage.md`、`docs/m1-gemini-unified-contract.md`、`docs/m2-observability.md` 和 `THIRD_PARTY_NOTICES.md`。

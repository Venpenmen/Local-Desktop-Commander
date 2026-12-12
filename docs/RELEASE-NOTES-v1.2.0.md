# Local Desktop Commander v1.2.0 — 双端 GUI 发行候选

**状态：Release Candidate 准备阶段；不是正式发行声明。** 最后已公开稳定版为 v1.1.1。软件版本与 MCP 引擎注册 ID `p6` 相互独立。

## 功能增量

- 统一管理 ChatGPT/OpenAI 和 Gemini Web MCP，两个通道保持独立的运行状态、文件授权根、Restricted/Full 和 Files(14)/Terminal(21) 工具模式。
- Gemini 内置适配器支持网页端 OAuth 与按配置启用的 Cloudflare Named、ngrok、Cloudflare Quick 或外部 HTTPS 通道；不内嵌用户 Tunnel Token 或第三方隧道可执行程序。
- WPF 新增「调用观测」：只读、脱敏、多来源工具调用及后台执行状态；简洁/高级模式，紧凑时间线/卡片视图、引擎面板折叠与偏好持久化。
- Gemini 首次启动/重启的 GUI 调用等待窗口延长，并将管理 Host 启动预算设为支持的最大 60 秒；超时后刷新实际状态而非盲目重复启动。

## 安装、升级与配置边界

- 完整 Windows x64 候选包含 GUI、共享管理核心、OpenAI 适配器、Gemini 生产模块及双方各自锁定的 npm 清单，不包含 node_modules、访问目录、运行状态、DPAPI 凭据或 OAuth 授权文件。
- 新装运行 `Setup-LDC-GUI.cmd`。除原 MCP Engine 生产依赖外，安装器会通过 `transports/gemini/package-lock.json` 执行锁定的 Gemini 生产依赖安装；需具备 Node.js 20+ 与可用的 npm 依赖源（ZIP 本身不捆绑 npm 模块）。
- **从 v1.1.1 原位升级必须使用新包的升级入口。** 旧版自带 `Update-LDC-GUI.cmd` 无法识别新增的 Gemini 模块，已在隔离验收中确认拒绝。停止目标安装的 ChatGPT/Gemini 通道及 GUI，解压 v1.2.0 ZIP 后，从**新包根目录**运行 `Upgrade-Existing-LDC-GUI.cmd`，输入旧安装目录、原版 ZIP 路径和发行方独立公布的可信 SHA-256；它调用新包自带更新器，核验 SHA、运行进程与目标目录，交互确认后备份并执行受控升级。不要运行旧版目录中的更新器。
- **首次从 v1.1.1 升级为 v1.2.0 后，再运行一次 `Setup-LDC-GUI.cmd`** 安装 Gemini 运行依赖，之后使用 `Start-LDC-GUI.cmd`。无需重输现有 ChatGPT Tunnel ID/Runtime Key；Gemini 仍需单独配置授权根、OAuth 与其使用的公网隧道凭据。
- 旧版维护入口、管理 API v1、原有离线更新/回滚机制继续保留。软件升级不同于 GUI 内部管理的 B5 引擎版本激活。运行中升级和生产替换必须在单独授权窗口进行。

## 已有验证及后续门禁

- M1/M2 联合分支 `b8eadf6` 的开发阶段已报告 Engine 和 WPF Release 构建通过、定向回归 81/81 PASS；L5 真机报告覆盖 ChatGPT + Gemini 官网调用、跨端权限隔离和双端 WPF 同屏，L5-08 经用户授权复用历史真机证据，不记为当轮 PASS。
- 当前 v1.2.0 **发行适配**（版本号、完整打包、Gemini 依赖部署、升级白名单、冷启动等待）是新改动，仍须完成独立的发行包完整性、全新安装、v1.1.1→v1.2.0 升级、错误回滚及真实双端冒烟验证。先达到 RC 门禁，才可讨论正式 Tag、GitHub Release 和生产升级。

参见 `docs/b7-installation.md`、`docs/gui-usage.md`、`docs/m1-gemini-unified-contract.md`、`docs/m2-observability.md` 和 `THIRD_PARTY_NOTICES.md`。

# Local Desktop Commander v1.2.5 — Windows GUI 三端稳定版

[English](README.md) · **简体中文**

Local Desktop Commander（LDC）让 **ChatGPT、Gemini 与 Claude** 通过 MCP（Model Context Protocol）使用 Windows 本机的文件与终端工具。你可以在 AI 对话中阅读项目、修改文件、执行命令和运行测试，并在 LDC 图形界面查看实际调用记录。工具在自己的电脑上运行；被请求的文件内容和执行结果会返回 AI 客户端。

## v1.2.5 主要更新

- **统一凋零风暴像素图标：** 定稿的 7 尺寸 `LDC_WitherStorm_Pixel.ico` 全面覆盖 `LocalDC.Gui.exe`、窗口/任务栏、All-in-One `LocalDC-Setup.exe` 与桌面/开始菜单快捷方式，升级后自动触发 Windows `SHChangeNotify` 刷新图标缓存。
- **调用观测智能归档：** 优先归档纯启停空会话（保留最新 2 个），含工具调用会话保底保留最新 4 个（7 天内且 ≤ 4 MiB 最多保留 12 个）。
- **检查发行更新诊断与重试：** 自动走系统代理并在瞬态故障时重试 1 次，明确区分 DNS、TLS、连接拒绝/重置、超时与 HTTP 限流。
- **停止后清理残留启动包装进程：** 主动停止跳过 `Read-Host` 等待，兜底回收无业务子进程的同实例 `LDC.ps1 -Action Launch` 残留包装进程。

## v1.2.4 主要更新

- **All-in-One 图形化安装向导（`LocalDC-Setup-v1.2.4-x64.exe`）：** 单文件自包含 WPF 向导，内置完整 v1.2.4 发行包及编译期钉死 SHA-256，无需额外下载或手动解压 ZIP；支持 **跟随系统 / 浅色 / 深色** 三态主题，提供 **全新安装 / 恢复安装、修复增配、离线升级、安全卸载** 四大功能（快捷方式按实例精确归属）。首次依赖安装仍需 Node.js 20+ 与 npm 依赖源。
- **EXE 直启与单实例保护：** 桌面与开始菜单快捷方式直接指向 `LocalDC.Gui.exe --root <安装目录>`，不再弹出 `.cmd` 黑框；支持按实例隔离的单实例互斥锁、同实例窗口唤醒与启动前预检（`management/LDC-CLI.ps1` 与 `.ldc-maintenance.json`）。
- **统一离线维护核心（`management/LDC-Maintenance.ps1`）：** 集中收口安装/修复/升级/卸载维护锁、同卷暂存与完整提交回滚、按清单精准卸载（`KeepConfig` 保留未登记与用户修改文件）、保留配置卸载后自动恢复安装（核验统一 `RequiredFiles` 哈希）、`COMMITTED` 后安全清理不误回滚，以及 `LDC-RELEASE-MANIFEST.json` 双向精确文件集合校验（内置零依赖 `release-signature.mjs` Ed25519 工具供后续签名发行启用）。
- **启动提速与断电锁文件自愈（Gemini & Claude 双端共享）：** `verifyNamedPublic` 三路探针改为 `Promise.all` 并发；合并双 PID 的 `Win32_Process` 查询；`validateRoot()` 进程内缓存（配置变更时失效）；`cloudflared.exe` 原生校验钉死 SHA-256 后缓存 Authenticode 验签；`cloudflare-named` 支持两阶段就绪（`asyncPublicProbe: true`）并拆分 `lastProbeUtc` / `lastVerifiedUtc` / `lastFailureUtc`；关键落盘补 `fsyncSync` + 原子替换；全零损坏锁/临时文件在保守确认无存活进程（匹配完整路径与分离 `--runtime`/`--instance` 参数）后自愈并记 `recovered-corrupt-lock`，全零 `oauth-state.dpapi` 明确报 `OAUTH_STATE_CORRUPTED`。
- **调用观测提速与一键启动优化：** `trace.query` 新增 `dirsOnly: true` 极速目录发现与已退出引擎旧日志自动非破坏性归档至 `archive/`；修复 `claude.start` / `claude.restart` 分离式子进程 stderr 等待问题；「一键启动全部」自动跳过未初始化或未配置公网 Issuer 的通道。

## 核心能力

- **文件与终端工具：** Files 模式提供 14 项文件工具；Terminal 模式增加 7 项终端与进程工具，共 21 项。
- **独立权限与严格隔离：** Restricted 将文件工具限定在授权目录内；Full 允许文件工具访问本机盘符，仍受 Windows 权限约束。三端各自独立维护互斥锁、运行目录、默认端口（Gemini `18767`、Claude `18770`）、授权根、工具模式、DPAPI 凭据与进程树。**Gemini 与 Claude 继续保持双隧道独立隔离。**
- **三端统一 GUI（连接与设置）：** 同一 WPF GUI 统一管理 ChatGPT（OpenAI Secure MCP Tunnel）、Gemini Web MCP 与 Claude Remote MCP，支持本地 DPAPI 受控显隐与安全复制 OAuth 凭据（排除 Windows 剪贴板历史与云同步，30 秒按序列号清除）。
- **M2 三端调用观测：** 只读脱敏时间线与卡片，自动聚合 ChatGPT / Gemini / Claude 观测目录，不记录模型隐藏思考链。

## 快速入门

下载 [最新稳定版 Windows x64 发行包](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest)：
- **推荐新手 / 首次安装：** `LocalDC-Setup-v1.2.5-x64.exe`（All-in-One 图形化安装器，内置完整发行包）。
- **绿色版 / 离线升级：** `LDC-v1.2.5-Windows-x64.zip`。

运行环境：Windows x64、[Node.js](https://nodejs.org/en/download/) 20 或更新版本（推荐 LTS）、可用的 npm 依赖源，以及具备自定义 MCP 接入权限的 AI 账户。GUI 与安装向导均已自包含，无需另装 .NET 运行时。

| 使用对象 | 首次需要准备 | 教程 |
| --- | --- | --- |
| ChatGPT | OpenAI Tunnel ID、Runtime Key；无需公网域名 | [ChatGPT 从零接入](docs/setup-chatgpt.zh-CN.md) |
| Gemini | HTTPS 公网入口、隧道凭据与 OAuth | [Gemini 接入](docs/setup-gemini.zh-CN.md) |
| Claude | HTTPS 公网入口、Cloudflare Named 隧道与 5 分钟预授权 / DCR | 在 GUI「连接与设置 → Claude」中配置 |
| Gemini / Claude 固定域名 | 可由 Cloudflare 管理的域名 | [免费域名、DNS 与子域名](docs/setup-domain.zh-CN.md) |

首次推荐 Files + Restricted。**Terminal 命令始终使用当前 Windows 用户权限，不受文件授权根限制。** 密钥仅在本机安全入口输入，不要发送到 AI 对话或提交仓库。

## 迁移与升级

- **v1.0.0 / v1.0.1：** 停止旧实例，使用新包的 `Migrate-LDC-GUI.cmd` 迁移；旧安装及加密凭据源保留。
- **v1.1.1 / v1.2.0 / v1.2.1 / v1.2.2 / v1.2.3 / v1.2.4 → v1.2.5：** 停止所有通道与 GUI，可直接使用 `LocalDC-Setup-v1.2.5-x64.exe`（「离线升级」标签页，默认勾选内置包）完成升级；或解压 ZIP 后从**新包**运行 `Upgrade-Existing-LDC-GUI.cmd` 并提供可信 SHA-256。升级保留既有配置与 DPAPI 凭据。
- **维护：** `LDC-Manager.cmd` 是备用 TUI；`Update-LDC-GUI.cmd` 用于兼容的离线更新。软件发行版本与内置引擎注册 ID `p6` 不同，GUI 发行检查目前仅查询信息。

## 使用文档

| 文档 | 内容 |
| --- | --- |
| [快速入门](docs/quick-start.zh-CN.md) | 安装、权限、首次调用、升级 |
| [ChatGPT 接入](docs/setup-chatgpt.zh-CN.md) | Platform 权限、Tunnel、Runtime Key、插件 |
| [域名与 DNS](docs/setup-domain.zh-CN.md) | 免费域名、Nameserver、Cloudflare |
| [Gemini 接入](docs/setup-gemini.zh-CN.md) | Named Tunnel、连接器、OAuth、代理及备选方式 |
| [常见故障](docs/troubleshooting-user.zh-CN.md) | 安装、网络、发现、授权及升级 |
| [GUI 使用说明](docs/gui-usage.md) | 功能操作与技术背景 |

## 网络自适应与代理

ChatGPT 自动模式随内置 `p6` Tunnel 启动一个本机中继（`management/relay.mjs`），无需 Python。按顺序复验仍属于本端候选的上次成功代理、Windows 系统代理、启动环境和本端备用列表（最多 6 条，各端独立保存），允许回退时最后尝试直连。Gemini / Claude 代理在下次启动对应 Host 时生效，不影响 Cloudflare 连接器或浏览器出口。

## 已知限制

平台接入权限因账户和工作空间而异。网络变化可能导致 HTTPS 或公网隧道故障。Gemini / Claude 独立 HTTP 代理要求 Node.js 支持 `http.setGlobalProxyFromEnv`。Cloudflare Quick 域名会变化且不支持 SSE。应用内在线自动下载与自动升级计划在 [路线图](ROADMAP.md) 的 `v1.2.6` 交付。

## 开发与许可证

参见 [发行说明](docs/RELEASE-NOTES-v1.2.5.md)、[工具清单](docs/tools.md)、[管理 API](docs/management-api.md)、[传输契约](docs/transport-extensions.md)、[安全说明](SECURITY.md)及[第三方声明](THIRD_PARTY_NOTICES.md)。构建与测试脚本位于 `scripts/`。

LDC 原创代码采用 MIT 许可证，版权归 Venpenmen 所有。保留上游及第三方许可声明。

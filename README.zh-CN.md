# Local Desktop Commander v1.2.3 — Windows GUI 三端稳定版

[English](README.md) · **简体中文**

Local Desktop Commander（LDC）让 **ChatGPT、Gemini 与 Claude** 通过 MCP（Model Context Protocol）使用 Windows 本机的文件与终端工具。你可以在 AI 对话中阅读项目、修改文件、执行命令和运行测试，并在 LDC 图形界面查看实际调用记录。工具在自己的电脑上运行；被请求的文件内容和执行结果会返回 AI 客户端。

## 主要功能

- **文件与终端工具：** Files 模式提供 14 项文件工具；Terminal 模式增加 7 项终端与进程工具，共 21 项。
- **独立权限与严格隔离：** Restricted 将文件工具限定在授权目录内；Full 允许文件工具访问本机盘符，仍受 Windows 权限约束。三端各自独立维护互斥锁、运行目录、默认端口（Gemini `18767`、Claude `18770`）、授权根、工具模式、DPAPI 凭据与进程树。
- **三端统一 GUI（连接与设置）：** 同一 WPF GUI 统一管理 ChatGPT（OpenAI Secure MCP Tunnel）、Gemini Web MCP 与 Claude Remote MCP；原「连接管理」与「运行设置」已合并为 **「连接与设置」** 导航页，支持顶部三端分段切换；保留标准 MCP stdio 接入。
- **OAuth 凭据受控显隐与安全复制：** Gemini / Claude 手动 OAuth `Client ID / Client Secret` 支持在 WPF 本地通过 DPAPI 按需读取（不经 PowerShell stdout 或通用管理 JSON API）；默认掩码、支持直接复制、15 秒自动重掩码、失焦/切页/最小化/锁屏/重置立即清零，复制时排除 Windows 剪贴板历史与云同步并在 30 秒后按序列号安全清除。
- **连接方式：** ChatGPT 使用 OpenAI 官方隧道（内置 `p6` 自动中继）；Gemini 与 Claude 共享 `remote-mcp` profile 传输层，支持 Cloudflare Named、ngrok、Cloudflare Quick 与 External HTTPS；Claude 专属支持受控 DCR 动态注册与 5 分钟本机预授权。
- **M2 三端调用观测：** 只读脱敏时间线与卡片，自动聚合 ChatGPT / Gemini / Claude 观测目录，支持按 `Claude` 筛选并在详情面板展示 **执行者 / 操作性质 / 被执行对象 / 回传状态**，不记录模型隐藏思考链。

## 快速入门

下载 [最新稳定版 Windows x64 发行包](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest)。需要 Windows x64、[Node.js](https://nodejs.org/en/download/) 20 或更新版本（推荐仍受支持的 LTS）、可用的 npm 依赖源，以及具备自定义 MCP 接入权限的 AI 账户。GUI 已自包含，无需另装 .NET 运行时。

| 使用对象 | 首次需要准备 | 教程 |
| --- | --- | --- |
| ChatGPT | OpenAI Tunnel ID、Runtime Key；无需公网域名 | [ChatGPT 从零接入](docs/setup-chatgpt.zh-CN.md) |
| Gemini | HTTPS 公网入口、隧道凭据与 OAuth | [Gemini 接入](docs/setup-gemini.zh-CN.md) |
| Claude | HTTPS 公网入口、Cloudflare Named 隧道与 5 分钟预授权 / DCR | 在 GUI「连接与设置 → Claude」中配置 |
| Gemini / Claude 固定域名 | 可由 Cloudflare 管理的域名 | [免费域名、DNS 与子域名](docs/setup-domain.zh-CN.md) |

Setup 选择：`1` 仅 ChatGPT、`2` 仅 Gemini、`3` 仅 Claude、`4` ChatGPT + Gemini、`5` 全部三端。仅 Gemini / Claude 无需 OpenAI Tunnel ID。重新运行 Setup 可增配其他端。

1. 按 [快速入门](docs/quick-start.zh-CN.md) 准备工作区、校验 ZIP 并解压到普通目录（不要放在 Git 工作区内）。
2. 双击 `Setup-LDC-GUI.cmd`，选择需要的提供端、授权目录及工具模式。
3. 按客户端教程配置凭据、启动通道并关联应用。
4. 使用测试文件验证实际读写。日常运行 `Start-LDC-GUI.cmd`；关闭 GUI 不会停止后台服务。

首次推荐 Files + Restricted。**Terminal 命令始终使用当前 Windows 用户权限，不受文件授权根限制。** 密钥仅在本机安全入口输入，不要发送到 AI 对话或提交仓库。

## 迁移与升级

- **v1.0.0 / v1.0.1：** 停止旧实例，使用新包的 `Migrate-LDC-GUI.cmd` 迁移；旧安装及加密凭据源保留。
- **v1.1.1 / v1.2.0 / v1.2.1 / v1.2.2 → v1.2.3：** 停止目标通道与 GUI，校验并解压新 ZIP，从**新包**运行 `Upgrade-Existing-LDC-GUI.cmd`，输入旧安装路径、原 ZIP 和可信 SHA-256。升级保留既有 Gemini 配置与 DPAPI OAuth 授权；如需增配 Claude，在目标目录运行一次 `Setup-LDC-GUI.cmd` 即可。不要使用 v1.1.1 自带的更新器跨版本升级。
- **维护：** `LDC-Manager.cmd` 是备用 TUI；`Update-LDC-GUI.cmd` 用于兼容的离线更新。软件发行版本与内置引擎注册 ID `p6` 不同，GUI 发行检查目前仅查询信息。

完整步骤见 [快速入门](docs/quick-start.zh-CN.md) 和 [安装迁移技术指南](docs/b7-installation.md)。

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

ChatGPT 自动模式随内置 `p6` Tunnel 启动一个本机中继（`management/relay.mjs`），无需 Python。按顺序复验仍属于本端候选的上次成功代理、Windows 系统代理、启动环境和本端备用列表（最多 6 条，各端独立保存），允许回退时最后尝试直连。直连仍可能受系统 TUN 影响；手动模式只固定入口，不能固定上游节点。Gemini / Claude 代理在下次启动对应 Host 时生效，不影响 Cloudflare 连接器或浏览器出口。

## 已知限制

平台接入权限因账户和工作空间而异。网络变化可能导致 HTTPS 或公网隧道故障。Gemini / Claude 独立 HTTP 代理要求 Node.js 支持 `http.setGlobalProxyFromEnv`；端口变化需手动更新并重启对应端。Cloudflare Quick 域名会变化且不支持 SSE。共用离线维护助手与图形化 EXE 安装器（v1.2.4）、应用内受控在线升级（v1.2.5）见 [路线图](ROADMAP.md)，尚未在 v1.2.3 实现。

## 开发与许可证

参见 [发行说明](docs/RELEASE-NOTES-v1.2.3.md)、[工具清单](docs/tools.md)、[管理 API](docs/management-api.md)、[传输契约](docs/transport-extensions.md)、[安全说明](SECURITY.md)及[第三方声明](THIRD_PARTY_NOTICES.md)。构建与测试脚本位于 `scripts/`。

LDC 原创代码采用 MIT 许可证，版权归 Venpenmen 所有。保留上游及第三方许可声明。

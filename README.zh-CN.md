# Local Desktop Commander v1.2.1 — Windows GUI 双端开发版

> 此开发版仅供隔离验收。请核对验收记录中的提交号与 ZIP 摘要。下文的 Latest 链接指向公开稳定版，不能用于取得本验收包。

[English](README.md) · **简体中文**

Local Desktop Commander（LDC）让 ChatGPT 和 Gemini 通过 MCP（Model Context Protocol）使用 Windows 本机的文件与终端工具。你可以在 AI 对话中阅读项目、修改文件、执行命令和运行测试，并在 LDC 图形界面查看实际调用记录。工具在自己的电脑上运行；被请求的文件内容和执行结果会返回 AI 客户端。

## 主要功能

- **文件与终端工具：** Files 模式提供 14 项文件工具；Terminal 模式增加 7 项终端与进程工具，共 21 项。
- **独立权限：** Restricted 将文件工具限定在授权目录内；Full 允许文件工具访问本机盘符，仍受 Windows 权限约束。
- **双端管理：** 同一 GUI 管理 ChatGPT（OpenAI Secure MCP Tunnel）和 Gemini Web MCP，分别配置授权根、工具模式、凭据、代理及运行状态；保留标准 MCP stdio 接入。
- **连接方式：** ChatGPT 使用 OpenAI 官方隧道；Gemini 支持 Cloudflare Named、ngrok、Cloudflare Quick 和 External HTTPS。
- **管理与调用观测：** WPF GUI 支持启停、重启、配置、诊断及只读脱敏时间线/卡片，不记录模型隐藏思考链。

## 快速入门

下载 [最新稳定版 Windows x64 发行包](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest)。需要 Windows x64、[Node.js](https://nodejs.org/en/download/) 20 或更新版本（推荐仍受支持的 LTS）、可用的 npm 依赖源，以及具备自定义 MCP 接入权限的 AI 账户。GUI 已自包含，无需另装 .NET 运行时。

| 使用对象 | 首次需要准备 | 教程 |
| --- | --- | --- |
| ChatGPT | OpenAI Tunnel ID、Runtime Key；无需公网域名 | [ChatGPT 从零接入](docs/setup-chatgpt.zh-CN.md) |
| Gemini | HTTPS 公网入口、隧道凭据与 OAuth | [Gemini 接入](docs/setup-gemini.zh-CN.md) |
| Gemini 固定域名 | 可由 Cloudflare 管理的域名 | [免费域名、DNS 与子域名](docs/setup-domain.zh-CN.md) |

Setup 选 1 仅 ChatGPT、2 仅 Gemini、3 双端。仅 Gemini 无需 OpenAI Tunnel ID。重新运行 Setup 可增配另一端。

1. 按 [快速入门](docs/quick-start.zh-CN.md) 准备工作区、校验 ZIP 并解压到普通目录（不要放在 Git 工作区内）。
2. 双击 `Setup-LDC-GUI.cmd`，选择授权目录、输入 Tunnel ID 并选择工具模式。
3. 按客户端教程配置凭据、启动通道并关联应用。
4. 使用测试文件验证实际读写。日常运行 `Start-LDC-GUI.cmd`；关闭 GUI 不会停止后台服务。

首次推荐 Files + Restricted。**Terminal 命令始终使用当前 Windows 用户权限，不受文件授权根限制。** 密钥仅在本机安全入口输入，不要发送到 AI 对话或提交仓库。

## 迁移与升级

- **v1.0.0/v1.0.1：** 停止旧实例，使用新包的 `Migrate-LDC-GUI.cmd` 迁移；旧安装及加密凭据源保留。
- **v1.1.1 → v1.2.1：** 停止目标通道与 GUI，校验并解压新 ZIP，从新包运行 `Upgrade-Existing-LDC-GUI.cmd`，输入旧安装路径、原 ZIP 和可信 SHA-256。升级后在目标目录运行一次 `Setup-LDC-GUI.cmd` 安装 Gemini 锁定依赖，再启动。不要使用 v1.1.1 自带的更新器。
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

## 已知限制

平台接入权限因账户和工作空间而异。网络变化可能导致 HTTPS 或公网隧道故障。Gemini 独立 HTTP 代理要求 Node.js 支持 `http.setGlobalProxyFromEnv`；端口变化需手动更新并重启 Gemini。Cloudflare Quick 域名会变化且不支持 SSE。应用内自助升级、 TUN/Fake-IP 适配见 [路线图](ROADMAP.md)，尚未在 v1.2.1 实现。

## 开发与许可证

参见 [发行说明](docs/RELEASE-NOTES-v1.2.1.md)、[工具清单](docs/tools.md)、[管理 API](docs/management-api.md)、[传输契约](docs/transport-extensions.md)、[安全说明](SECURITY.md)及[第三方声明](THIRD_PARTY_NOTICES.md)。构建与测试脚本位于 `scripts/`。

LDC 原创代码采用 MIT 许可证，版权归 Venpenmen 所有。保留上游及第三方许可声明。

## v1.2.1 隔离验收 · 网络自适应

使用标准 Start-LDC-GUI.cmd，打开后启动已配置的通道。ChatGPT 自动模式随内置 p6 Tunnel 启动一个本机中继，无需 Python。优先复验仍属于本端候选的上次成功代理，然后检查 Windows 系统代理、启动环境和本端备用列表。允许回退时最后尝试直连。直连仍可能受 TUN 影响。手动只固定入口，不能固定上游节点。

在网络设置选择“读取 ChatGPT”或“读取 Gemini”，每行填写一个已运行的可信本机 HTTP 地址，例如 localhost:8080，可在空格后添加地区备注。最多六条，备注不验证地理位置。两端分别保存。Gemini 在下次启动应用，Host 代理不代表 Cloudflare 或浏览器出口。更换网络后用“重新检测 ChatGPT 中继”复查。新连接采用已选路径，活动连接不会强制迁移。访问受限时请检查账号及服务资格。

从临时中继迁移前核对旧启动器状态中的端口和所属进程。仅在确认原手动地址为该中继且完成备份后，停止对应实例的 ChatGPT，选择自动并保存，再由标准入口启动。请勿把旧中继自身加入备用列表。其他手动配置原样保留。独立测试勿复用正式 Tunnel 或授权目录。

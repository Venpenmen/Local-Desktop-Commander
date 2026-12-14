# Local Desktop Commander v1.2.0 — Windows GUI 双端稳定版

[English](README.md) · **简体中文**

## 工具介绍

Local Desktop Commander（LDC）是一个部署在 Windows 本机的 MCP 工具运行时，为兼容的 AI 客户端提供受控的本地文件操作与终端执行能力。它充当 AI 客户端与本机 Windows 环境之间的执行桥梁：工具实际运行在安装 LDC 的电脑上，使用当前 Windows 用户身份及系统权限；客户端通过支持的 MCP 传输方式连接本地运行时。LDC 本身不是云盘，处理的文件和进程仍位于用户自己的电脑。

- **文件与终端工具：** Files 模式提供 14 项 MCP 文件工具；Terminal 模式额外提供 7 项命令执行工具，共 21 项。Restricted 文件权限将文件工具限制在指定授权目录内；Full 允许文件工具访问本机盘符，但仍受 Windows 权限约束。终端命令始终使用当前 Windows 用户权限，不受文件授权根限制，也不构成沙箱。
- **双客户端独立管理：** v1.2.0 在同一个 Windows GUI 中统一管理 ChatGPT（OpenAI Tunnel）与 Gemini Web MCP。两端分别维护运行状态、授权根目录、工具模式、文件权限和连接凭据，同时保留标准 MCP stdio 接入方式。
- **灵活的连接方式：** ChatGPT 使用现有 OpenAI Tunnel 集成；Gemini 支持配置 Cloudflare Named、Cloudflare Quick、ngrok 或外部 HTTPS 通道，也可按实例配置可选的本机 HTTP 代理，用于 Gemini 出站请求。
- **本地管理与调用观测：** WPF 管理 GUI 和共享管理核心负责初始化、启动/停止/重启、配置、凭据、升级及故障恢复。只读「调用观测」以脱敏方式展示双端工具调用元数据和后台执行状态，不展示文件正文、凭据或模型隐藏思考链。

LDC 面向希望让 AI 助手协助处理本机 Windows 工作，同时保留对本地运行环境、文件权限和客户端连接方式控制权的用户。
为 MCP 客户端提供 Windows 本地文件和终端工具。**v1.2.0 为双端稳定版**：在 v1.1.1 基础上集成 ChatGPT OpenAI Tunnel、Gemini Web MCP 通道与统一 WPF「调用观测」，继续保留标准 stdio。ChatGPT 与 Gemini 的文件根、权限和通道分别管理。

## 安装与使用

1. 从发行方独立渠道取得 ZIP 的可信 SHA-256，校验后解压到普通目录，不要放在 Git 工作区内。
2. 如果电脑尚未安装 Node.js，请先安装 20 或更高版本。
3. **新用户首次安装：** 双击 `Setup-LDC-GUI.cmd`。程序检查发行文件和运行环境，按需安装锁定的生产依赖，初始化实例；若安装目录的直接同级位置恰好发现一个旧版安装，会询问是否迁移，否则引导选择授权目录、输入自己的 Tunnel ID，并选择默认 Files 或 Terminal 模式（文件访问权限默认 Restricted），随后打开 GUI。
4. 在 GUI → 运行设置 → 传输凭据中安全输入 Runtime Key。密钥使用当前 Windows 账户的 DPAPI 保护。然后在 GUI 中启动服务。
5. **日常使用：** 双击 `Start-LDC-GUI.cmd`。程序检查初始化是否完整，并避免为同一安装重复打开 GUI。重复运行 Setup 也会保留已有配置，不会重复打开窗口。
6. **从 v1.0.0/v1.0.1 迁移：** 先停止旧版对应实例，再双击 `Migrate-LDC-GUI.cmd`，按提示输入旧版安装目录。迁移入口会自动准备新版运行时，不需要先运行 Setup，也不会要求重新创建 Tunnel ID。旧版安装及加密凭据源会保留；确认新版正常工作后再决定是否退役旧版。

**版本说明：** 软件版本为 **v1.2.0**；默认内置 MCP 引擎仍使用管理注册 ID `p6`，不能将它误认为新软件版本或第二个引擎。

**从 v1.1.1 升级：** 旧版自带 `Update-LDC-GUI.cmd` 不支持新增加的 Gemini 文件。先停止目标 ChatGPT/Gemini 通道并关闭 GUI，取得正式 ZIP 及独立可信的 SHA-256，**解压新发行包，从新包根目录运行 `Upgrade-Existing-LDC-GUI.cmd`**，指定旧安装目录、原 ZIP 与可信哈希。升级保留运行配置、DPAPI 凭据和工作区并备份旧文件；**升级后在目标安装中再运行一次 `Setup-LDC-GUI.cmd` 安装 Gemini 锁定生产依赖**，然后使用 `Start-LDC-GUI.cmd`。

Gemini 网页接入在 GUI 中独立设置授权根与 Files/Terminal、Restricted/Full，按需配置 OAuth 和 Cloudflare Named/ngrok 等公网隧道；不复用 ChatGPT Runtime Key，亦不会自动生成新的 Gemini OAuth 授权。Gemini 可选的本机 HTTP 代理按实例保存并在重启后加载，启用时要求 Node.js 支持 `http.setGlobalProxyFromEnv`。端口变化后需更新配置并重启 Gemini，暂不支持自动发现系统代理。调用观测支持只读脱敏时间线/卡片视图和双端同屏，不记录 AI 隐藏思考链。参见 [v1.2.0 发行说明](docs/RELEASE-NOTES-v1.2.0.md)。

`LDC-Manager.cmd` 是故障恢复和维护时使用的 PowerShell TUI 备用入口。普通日常使用原有五个主入口；从 v1.1.1 升级时另用新包提供的 `Upgrade-Existing-LDC-GUI.cmd`。`scripts/` 内其余文件属于底层实现和诊断工具，无需手动执行。

文件模式提供 14 项工具；终端模式额外提供 7 项工具，命令使用当前 Windows 用户权限。文件工具的授权目录限制不构成终端沙箱。不要分享 Runtime Key，也不要把密钥放入命令行参数、压缩包或代码仓库。

## 已知限制

部分网络仍会发生瞬时 HTTPS 连接故障。本地健康状态或工具清单不能替代官方客户端实际调用证据。Gemini 代理端口变化后需手动更新已保存的设置并重启；代理自动发现与 TUN 适配另行规划。

## 开发与文档

构建和测试辅助脚本位于 `scripts/`。参见[GUI 安装与迁移指南](docs/b7-installation.md)、[GUI 使用说明](docs/gui-usage.md)、[管理 API v1](docs/management-api.md)、[传输契约](docs/transport-extensions.md)、[安全说明](SECURITY.md)和[第三方声明](THIRD_PARTY_NOTICES.md)。

LDC 原创代码采用 MIT 许可证，版权归 Venpenmen 所有。保留上游及第三方许可声明。

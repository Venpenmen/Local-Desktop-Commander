# Local Desktop Commander v1.1.0 — Windows GUI 正式版

[English](README.md) · **简体中文**

为 MCP 客户端提供 Windows 本地文件和终端工具。本 v1.1.0 GUI 正式版适配 Desktop Commander MCP v0.3.4，通过 OpenAI Secure MCP Tunnel 接入 ChatGPT，同时保留标准 stdio。

## 安装与使用

1. 从发行方独立渠道取得 ZIP 的可信 SHA-256，校验后解压到普通目录，不要放在 Git 工作区内。
2. 如果电脑尚未安装 Node.js，请先安装 20 或更高版本。
3. **新用户首次安装：** 双击 `Setup-LDC-GUI.cmd`。程序检查发行文件和运行环境，按需安装锁定的生产依赖，初始化实例；若安装目录的直接同级位置恰好发现一个旧版安装，会询问是否迁移，否则引导选择授权目录、输入自己的 Tunnel ID，并选择默认 Files 或 Terminal 模式（文件访问权限默认 Restricted），随后打开 GUI。
4. 在 GUI → 运行设置 → 传输凭据中安全输入 Runtime Key。密钥使用当前 Windows 账户的 DPAPI 保护。然后在 GUI 中启动服务。
5. **日常使用：** 双击 `Start-LDC-GUI.cmd`。程序检查初始化是否完整，并避免为同一安装重复打开 GUI。重复运行 Setup 也会保留已有配置，不会重复打开窗口。
6. **从 v1.0.0/v1.0.1 迁移：** 先停止旧版对应实例，再双击 `Migrate-LDC-GUI.cmd`，按提示输入旧版安装目录。迁移入口会自动准备新版运行时，不需要先运行 Setup，也不会要求重新创建 Tunnel ID。旧版安装及加密凭据源会保留；确认新版正常工作后再决定是否退役旧版。

**版本说明：** 软件 GUI 发行版本为 **v1.1.0**；默认内置 MCP 引擎仍登记为历史 `p6 / v1.0.0`，这是引擎注册标签而非软件发行版本，保留以兼容旧版配置和迁移。

**后续软件更新：** 停止本安装的服务并关闭 GUI，下载官方发行 ZIP 及独立发布的 SHA-256，双击 `Update-LDC-GUI.cmd` 输入 ZIP 路径及可信哈希。脚本保留运行配置、备份旧文件并在写入故障时回滚；这不同于 GUI 内的 MCP 引擎版本切换。

`LDC-Manager.cmd` 是故障恢复和维护时使用的 PowerShell TUI 备用入口。普通用户只需使用以上五个主入口；`scripts/` 内其余文件属于底层实现和诊断工具，无需手动执行。

文件模式提供 14 项工具；终端模式额外提供 7 项工具，命令使用当前 Windows 用户权限。文件工具的授权目录限制不构成终端沙箱。不要分享 Runtime Key，也不要把密钥放入命令行参数、压缩包或代码仓库。

## 开发与文档

构建和测试辅助脚本位于 `scripts/`。参见[GUI 安装与迁移指南](docs/b7-installation.md)、[GUI 使用说明](docs/gui-usage.md)、[管理 API v1](docs/management-api.md)、[传输契约](docs/transport-extensions.md)、[安全说明](SECURITY.md)和[第三方声明](THIRD_PARTY_NOTICES.md)。

LDC 原创代码采用 MIT 许可证，版权归 Venpenmen 所有。保留上游及第三方许可声明。

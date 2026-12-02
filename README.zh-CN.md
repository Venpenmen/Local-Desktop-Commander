# Local Desktop Commander v1.1.1 — Windows GUI 正式版

[English](README.md) · **简体中文**

Local Desktop Commander 为 MCP 客户端提供 Windows 本地文件和终端工具。v1.1.1 是 Windows GUI 稳定维护版，适配 Desktop Commander MCP v0.3.4，通过 OpenAI Secure MCP Tunnel 接入 ChatGPT，同时保留标准 stdio，并包含 v1.1.0 Discovery Hotfix。

## v1.1.1 更新内容

- 延长首选代理的 HTTPS 预检连接预算，增加一次有界重试，并提供脱敏的超时、TLS、连接错误和 HTTP 状态诊断；继续保留证书校验。
- GUI 自动重新检查工具清单，拒绝实例身份或状态已失效的探测结果。远程发现恢复后，可从“仅本地清单”状态更新为本地与远程清单一致。
- 统一软件版本显示为 v1.1.1；升级时保留已有 p6 引擎登记、Tunnel、凭据及运行配置。

## 安装与使用

1. 下载 Windows x64 ZIP，并使用随包提供的 `SHA256SUMS.txt` 核对 SHA-256，确认一致后解压到普通目录，不要放在 Git 工作区内。
2. 如果电脑尚未安装 Node.js，请先安装 20 或更高版本。
3. **新用户首次安装：** 双击 `Setup-LDC-GUI.cmd`。程序检查发行文件和运行环境，按需安装锁定的生产依赖并初始化实例；只检查安装目录的直接同级位置。如果发现唯一且完整的 v1.0.0/v1.0.1 安装，会询问是否迁移；否则引导选择授权目录、输入自己的 Tunnel ID，并选择默认 Files 或 Terminal 模式（文件访问权限默认 Restricted），随后打开 GUI。
4. 在 GUI → 运行设置 → 传输凭据中安全输入 Runtime Key。密钥使用当前 Windows 账户的 DPAPI 保护，然后在 GUI 中启动服务。
5. **日常使用：** 双击 `Start-LDC-GUI.cmd`。程序检查初始化状态，并避免为同一安装重复打开 GUI。
6. **从 v1.1.0、Discovery Hotfix 或此前的本地 HTTPS 修复版本升级：** 关闭目标 GUI 并停止该安装对应的 Tunnel，在目标安装目录运行 `Update-LDC-GUI.cmd`，选择官方 v1.1.1 ZIP 并输入独立发布的可信 SHA-256。更新器会备份受影响文件、保留运行配置和凭据；更新失败时恢复原文件。
7. **从 v1.0.0/v1.0.1 迁移：** 先通过旧版自己的入口停止旧实例，再运行 `Migrate-LDC-GUI.cmd` 并选择旧版安装目录。迁移后旧版目录及加密凭据源保持不变；确认新版正常工作后再决定是否退役旧版。

**版本说明：** 软件 GUI 发行版本为 **v1.1.1**；默认内置 MCP 引擎仍登记为历史 `p6 / v1.0.0`。p6 是引擎注册标识，不是软件发行版本，保留它是为了兼容既有引擎管理和配置。

`LDC-Manager.cmd` 是故障恢复和维护时使用的 PowerShell TUI 备用入口。普通用户优先使用 GUI 入口；`scripts/` 内其余文件属于底层实现和诊断工具。

文件模式提供 14 项工具；终端模式额外提供 7 项工具。终端命令使用当前 Windows 用户权限，文件工具的授权目录限制不构成终端沙箱。不要分享 Runtime Key，也不要把密钥放入命令行参数、压缩包或代码仓库。

## 已知问题

部分网络在 HTTPS 预检时仍可能出现 Schannel 握手失败。有界重试可以恢复部分瞬时故障，但具体网络成因尚未确定。Tunnel 未提供完整远程快照时，GUI 会显示本地工具清单，并将远程发现标记为“未验证”；本地健康状态或清单不能替代远程客户端的实际工具调用证据。

## 开发与文档

构建和测试辅助脚本位于 `scripts/`。参见[GUI 安装与迁移指南](docs/b7-installation.md)、[GUI 使用说明](docs/gui-usage.md)、[管理 API v1](docs/management-api.md)、[传输契约](docs/transport-extensions.md)、[安全说明](SECURITY.md)和[第三方声明](THIRD_PARTY_NOTICES.md)。

LDC 原创代码采用 MIT 许可证，版权归 Venpenmen 所有。保留上游及第三方许可声明。

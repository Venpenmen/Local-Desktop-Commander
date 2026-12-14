# 配置（Legacy TUI）

> 本页说明早期 TUI 部署的配置入口。当前 v1.1.1 GUI 用户请使用 [GUI 使用说明](gui-usage.md)；Runtime Key 应通过 GUI 的安全凭据入口配置。

使用部署的 scripts/configure.ps1 设置已存在的本机授权目录、现有 Tunnel ID 和默认模式。凭据由菜单 12 隐藏输入并交给 Windows DPAPI。菜单 11 管理回环代理。实际 profile、配置与凭据均为本机文件。

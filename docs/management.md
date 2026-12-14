# Legacy TUI management / 旧版 TUI 管理控制台

> 本页的菜单编号和 scripts/configure.ps1 流程适用于保留的 TUI/CLI 维护入口。v1.1.1 普通用户优先使用 GUI，参见 [GUI 使用说明](gui-usage.md) 和 [安装迁移指南](b7-installation.md)。

Use an existing authorized Secure MCP Tunnel. Configure its ID with scripts/configure.ps1 and save its runtime key using menu 12. In ChatGPT, select the existing tunnel for your custom MCP app. Refresh discovery, check for 14 or 21 tools and perform a real call. An HTTP 200 local health check is separate from hosted discovery.

使用已授权的 Secure MCP Tunnel。用 scripts/configure.ps1 配置 Tunnel ID，通过菜单 12 保存运行密钥。在 ChatGPT 的自定义 MCP 应用中选择该隧道，刷新工具，检查 14 或 21 项并实际调用。本地健康 HTTP 200 与托管发现分别核验。

1 Start / 启动 · 2 Stop / 停止 · 3 Restart / 重启 · 4 Mode / 模式 · 5 Version / 版本 · 6 Authorized folder / 授权目录 · 7 Status / 状态 · 8 Logs / 日志 · 9 Rollback / 回滚 · 10 Exit / 退出 · 11 Network / 网络 · 12 Save key / 保存密钥 · 13 Forget key / 清除密钥 · 14 Diagnose / 诊断

The console and [JSON CLI](management-api.md) share lifecycle operations, settings, and process ownership checks. Diagnostic URLs report the tunnel's sampled local status.
操作 6 管理文件权限和受限根。先停止目标实例，保存后下次启动生效。参见 [文件访问权限](file-access.md)。

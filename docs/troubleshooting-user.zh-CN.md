# 常见故障与排查

[English](troubleshooting-user.md) · [返回首页](../README.zh-CN.md)

优先使用 GUI 的「服务概览」「连接管理」「工具管理」和「日志中心」。先确定失败的是安装、本机启动、公网连接、平台授权还是实际调用，不要一遇到错误就重装。

| 现象 | 检查与处理 |
| --- | --- |
| Setup 提示 Node/npm 或依赖缺失 | 重新打开 PowerShell，确认 `node --version`、`npm.cmd --version`；检查 npm 源和网络，重新执行 Setup |
| Setup 要求 Tunnel ID，但只想使用 Gemini | v1.2.0 首次初始化仍要求 OpenAI Tunnel；参见 [快速入门](quick-start.zh-CN.md)，不要填写假 ID |
| ChatGPT 无 Tunnel 或创建权限 | 核对组织、工作空间关联、Runtime Key 及 [平台权限](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels) |
| Gemini Host 不启动或连接器缺失 | 检查 [Gemini 安装步骤](setup-gemini.zh-CN.md)、正确的 bin 路径、签名及本机端口占用 |
| Cloudflare 域名 Pending | 检查 Nameserver 委派及 [Cloudflare 排查](https://developers.cloudflare.com/dns/zone-setups/troubleshooting/pending-nameservers/) |
| Gemini 公网探测失败 | 核对 Tunnel、路由、域名、Issuer、本机端口；确认连接器出站网络可用 |
| HTTPS 超时、切换代理后 degraded | 核对 HTTP 代理地址和端口，保存并重启对应通道；区分 Host 与公网连接器。TUN/Fake-IP 可能影响 DNS 与隧道 |
| Gemini OAuth 拒绝或预授权过期 | 核对准确回调、手动客户端凭据及 Issuer；重新预授权并完成关联 |
| 14/21 工具数不符 | 核对实际工具模式；刷新应用并新建对话，再执行测试 |
| Restricted 路径被拒绝 | 将测试文件放入对应通道授权根；不要为排错盲目扩大权限 |
| GUI 无法启动 | 检查 Setup 完成情况，使用 `LDC-Manager.cmd` 查看状态与诊断 |
| 升级失败 | 保留升级窗口、日志与 upgrade-backups，检查是否已恢复；不要并行执行第二次升级或删除旧目录 |

Gemini HTTP 代理仅影响 Host 的 HTTP/HTTPS 请求，不自动替代 cloudflared 的网络路径。v1.2.0 尚不支持自动跟随代理端口变化。不要在原因不明时修改全局 DNS、防火墙或系统代理。

## 提交问题

通过 [GitHub Issues](https://github.com/Venpenmen/Local-Desktop-Commander/issues) 报告问题。提供 LDC、Windows、Node.js 版本，使用的客户端、工具与权限模式、隧道提供商、错误提示及脱敏日志摘要。说明本地就绪、公网探测、客户端发现及实际调用分别是否通过。不要上传 Runtime Key、Tunnel Token、OAuth Secret、DPAPI 文件或原始用户文件。旧 TUI 诊断见 [历史维护说明](troubleshooting.md)。

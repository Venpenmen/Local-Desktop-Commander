# ChatGPT 从零接入 LDC

Setup 选 1 仅 ChatGPT、2 仅 Gemini、3 双端。仅 Gemini 无需 OpenAI Tunnel ID。重新运行 Setup 可增配另一端。

[English](setup-chatgpt.md) · [快速入门](quick-start.zh-CN.md)

ChatGPT 通过 OpenAI Secure MCP Tunnel 调用本机 LDC。连接器主动建立出站 HTTPS 连接，无需自己的公网域名、服务器或入站端口转发。LDC 发行包已包含 OpenAI 隧道客户端，由 LDC 管理，无需额外初始化上游客户端。

## 1. 创建 Tunnel

1. 登录 [OpenAI Platform](https://platform.openai.com/)，选择自己的 Platform 组织，同时确认要使用 LDC 的 ChatGPT 工作空间。
2. 打开 [Tunnel 管理页面](https://platform.openai.com/settings/organization/tunnels)，创建 Tunnel（名称可填 LDC），关联目标 ChatGPT 工作空间和相应 Platform 组织。已有适用 Tunnel 可复用，但不要同时给两个 LDC 实例使用同一通道。
3. 复制 Tunnel ID（以 `tunnel_` 开头），后续 Setup 需要它。

Platform 与 ChatGPT 的接入权限分别管理：

| 操作 | 所需权限 |
| --- | --- |
| 查看和创建/修改 Tunnel | Tunnels Read + Manage |
| 运行 Tunnel、在 ChatGPT 选择 Tunnel | Tunnels Read + Use |

若权限不足，可查看 [组织角色](https://platform.openai.com/settings/organization/people/roles) 和 [组织群组](https://platform.openai.com/settings/organization/people/groups)，由组织管理员授权。ChatGPT 端按 [开发者模式帮助](https://help.openai.com/en/articles/12584461-developer-mode-apps-and-full-mcp-connectors-in-chatgpt-beta) 确认接入资格。购买订阅本身不保证两个入口都可用。

## 2. 创建 Runtime Key

前往 [组织级 Runtime API Keys](https://platform.openai.com/settings/organization/api-keys)，创建用于 Tunnel 的运行密钥，确认其所属主体具有目标 Tunnel 的 Read + Use 权限。参考 [OpenAI 官方 onboarding](https://github.com/openai/tunnel-client/blob/master/docs/onboarding.md)。不要用长期管理用 Admin API Key 代替运行密钥。

Tunnel ID 是连接标识；Runtime Key 是秘密凭据。保存密钥，稍后只在 LDC 本机凭据输入框粘贴，不要发送到对话。

## 3. 安装、配置及启动

1. 按 [快速入门](quick-start.zh-CN.md) 下载、校验并运行 `Setup-LDC-GUI.cmd`。
2. 填入已存在的授权目录和 Tunnel ID，首次推荐 Files + Restricted。
3. 在 GUI「运行设置 → 传输凭据」的 OpenAI Runtime Key 输入框粘贴密钥并保存。Windows DPAPI 按当前用户保护它。
4. 若需代理，在 OpenAI 网络代理区域选择自动或实际本机 HTTP 代理地址，如 `http://127.0.0.1:7890`（仅示例），保存后重启该通道。
5. 启动 ChatGPT 通道，查看「连接管理」中的本地健康、控制平面与工具状态。

## 4. 关联 ChatGPT 应用

打开 [ChatGPT Plugins](https://chatgpt.com/plugins)，创建自定义 MCP server。如果入口不同，参阅 [官方 Secure MCP Tunnel 指南](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)。

选择 Tunnel 连接方式，选中自己的 Tunnel 或按页面允许的方式填写 Tunnel ID，名称填 LDC。LDC 的 ChatGPT stdio 通道不另设 OAuth；若界面要求 MCP 应用认证方式，选择无认证（No authentication），Runtime Key 仍用于隧道连接。完成页面要求的确认。若 Tunnel 不显示，检查工作空间关联与 Read + Use 权限。

保持通道运行，在新的 ChatGPT 对话选择 LDC，完成 [首次调用验收](quick-start.zh-CN.md#4-首次调用验收)。切换工具模式后刷新应用工具列表再测试。

## 5. 常见问题

- 无法打开 Tunnel 管理：确认组织及功能资格，参阅 [官方权限说明](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels#permissions-and-access)。
- Runtime Key 无法连接：核对组织级密钥权限及代理，不要在命令行或对话中输出密钥。
- 本地 ready 但无工具：检查应用关联、远程发现状态，刷新应用并新建对话。
- Secure MCP Tunnel 用于私有连接，不用于公开插件提交。

更多见 [故障排查](troubleshooting-user.zh-CN.md)。

# Gemini 网页接入 LDC

Setup 选 1 仅 ChatGPT、2 仅 Gemini、3 双端。仅 Gemini 无需 OpenAI Tunnel ID。重新运行 Setup 可增配另一端。

[English](setup-gemini.md) · [快速入门](quick-start.zh-CN.md)

Gemini 通过公网 HTTPS 调用 LDC，OAuth / PKCE 管理授权。推荐使用具有固定地址的 Cloudflare Named Tunnel。本指南适用于 v1.2.1 开发版 GUI 安装；先完成 [Setup](quick-start.zh-CN.md)。Gemini 配置独立于 ChatGPT。

## 1. 检查账户与选择方案

在 [Gemini 网页](https://gemini.google.com/) 确认是否存在自定义 MCP 应用入口，并参阅 [官方自定义应用帮助](https://support.google.com/gemini/answer/17209137) 中的当前资格要求。该帮助页目前列出 Gemini Spark 资格、美国地区、年满 18 岁、个人 Google 账户及开启 Keep Activity 等条件；实际入口以当前账户为准。没有入口时先确认资格，不必提前付费购买域名或服务。

| 方式 | 适用情况 |
| --- | --- |
| Cloudflare Named | 固定域名、长期使用 |
| ngrok | 服务商分配固定域名，受套餐额度约束 |
| Cloudflare Quick | 随机临时地址，重建后需重新授权；不支持 SSE |
| External HTTPS | 已有自行维护的 HTTPS 转发 |

## 2. 准备 Cloudflare Named Tunnel

先按 [域名与 DNS](setup-domain.zh-CN.md) 准备状态为 Active 的域名。

1. 打开 [Cloudflare Tunnel 管理](https://dash.cloudflare.com/?to=%2F%3Aaccount%2Ftunnels)（或从 [后台](https://dash.cloudflare.com/) 进入 Networking → Tunnels），创建远程管理 Tunnel，名称例如 ldc-gemini。
2. 在连接器安装说明中取得 Tunnel Token（若显示安装命令，仅复制其中的 Token）。**不要执行注册 Windows 系统服务的命令**；LDC 自己启动连接器。
3. 在 Tunnel 的 Routes 中新增 Published application，按下表设置。若后台要求连接器先上线，可先完成下一节，再回来添加路由。

| 字段 | 示例 |
| --- | --- |
| Subdomain | gemini |
| Domain | example.dpdns.org |
| Path | 留空 |
| Type | HTTP |
| Service URL | `http://127.0.0.1:18767` |

生成的固定地址为 `https://gemini.example.dpdns.org`，请替换为自己的实际域名。参阅 [Cloudflare 官方创建指南](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/get-started/create-remote-tunnel/)。路由应覆盖 OAuth 元数据、授权和 MCP 路径，而不是只转发 /mcp；不要在前面叠加未经验证的 Cloudflare Access 登录页。

## 3. 安装连接器并配置 LDC

正式 ZIP **不包含 cloudflared.exe 或 ngrok.exe**。从 [Cloudflare 官方下载页](https://developers.cloudflare.com/tunnel/downloads/) 获取 Windows x64 的 cloudflared，核对来源和 Windows 数字签名，将其命名为 `cloudflared.exe`，放在当前 LDC 安装目录下（目录不存在时新建）：

```text
management\runtime\gemini\bin\cloudflared.exe
```

无需全局 PATH 或 Windows 服务。LDC Named Agent 会核对 Cloudflare 数字签名；验证失败时重新获取可信文件，不要绕过校验。

打开已完成 Setup 的 LDC，停止正在运行的 Gemini。在「运行设置」Gemini 区域选择独立授权根、Restricted 与 Files，点击「保存 Gemini 权限与模式」。再填写：

| 字段 | 示例 |
| --- | --- |
| 隧道提供商 | Cloudflare Named |
| 固定 HTTPS Issuer | `https://gemini.example.dpdns.org`（不加 /mcp） |
| 本地回环端口 | 18767 |
| 启动时启用 OAuth 网关 / 公网隧道 | 均启用 |

点击「保存隧道配置」，在密码框输入本人 Cloudflare Token，点击「保存 Token」。凭据经 DPAPI 保存。启动 Gemini，点击「公网探测 (verified)」。若路由尚未配置，先完成路由再探测。修改端口须同步 Cloudflare Service URL。预期本地 Host 正常运行且公网探测通过。

## 4. 完成 Gemini OAuth 授权

1. 打开 [Gemini](https://gemini.google.com/)，按 [官方自定义应用帮助](https://support.google.com/gemini/answer/17209137) 进入 Connected Apps / Custom apps，填写 `https://你的实际域名/mcp`。在高级选项查看手动 OAuth 配置及 Gemini 提供的精确 Google 回调 URL。
2. 在 LDC「连接管理 → OAuth / PKCE 授权管理」粘贴回调并点击「注册回调」。LDC 在本机生成客户端 ID 和密钥；使用实际支持的 Google HTTPS 回调，不要自行编造。
3. **v1.2.1 GUI 没有显示 Client Secret 的按钮。** 在自己的 Windows 电脑打开普通 PowerShell，进入 LDC 安装根目录，运行下面的只读命令，显示默认 hosted 实例的两项 OAuth 客户端凭据。命令使用项目 DPAPI 读取模块，不修改授权、不启动第二个 Host。请勿通过 AI 终端工具运行、截图、录屏、重定向或发送输出。如果文件不存在，检查是否已注册回调以及当前目录是否正确。

```powershell
node --input-type=module -e "import { createSecretStore } from './transports/gemini/secret-store.mjs'; import { existsSync } from 'node:fs'; const p='./management/runtime/gemini/gemini-hosted'; if(!existsSync(p+'/credentials/oauth-state.dpapi')) throw Error('OAuth state not found'); const m=createSecretStore(p).read().manual; if(!m) throw Error('Register callback first'); console.log('Client ID: '+m.client_id); console.log('Client Secret: '+m.client_secret);"
```

4. 将 Client ID 和 Client Secret 填入 Gemini 对应高级 OAuth 字段，关闭本机凭据窗口。点击 LDC「一键预授权（5分钟）」，随即在 Gemini 页面完成关联和授权；过期则重新预授权。
5. 新建对话选择 LDC，执行 [首次调用验收](quick-start.zh-CN.md#4-首次调用验收)，核对实际文件与调用观测。注册回调、公网探测、OAuth 授权和真实工具调用分别检查。

更换 Issuer 需按 GUI 提示重置授权；权限或模式变化也可能撤销授权。重新关联并测试。不要混用 Cloudflare Token、OAuth Client Secret 或 OpenAI Runtime Key。

## 5. 其他公网方式

- **ngrok：** 在 [ngrok 后台](https://dashboard.ngrok.com/) 获取固定 HTTPS 域名及 [authtoken](https://dashboard.ngrok.com/get-started/your-authtoken)，从 [官方下载页](https://ngrok.com/download) 获取 Windows x64 连接器，命名为 `ngrok.exe` 放入同一 `management/runtime/gemini/bin/`。选择 ngrok、填写域名 origin（不加 /mcp），保存 Token 并启动。公网验证失败时检查套餐限制或浏览器警告，不绕过服务规则。
- **Cloudflare Quick：** 使用上述 cloudflared，选择 Quick；启动后以实际分配地址为准。临时域名变化会使旧授权失效，不支持 SSE，长期使用优先 Named。
- **External HTTPS：** 自行维护公网 HTTPS 到本机 OAuth 网关的转发，配置固定 Issuer 和本地端口；LDC 不管理外部转发进程。

## 6. 代理与网络

Gemini 独立 HTTP 代理默认关闭。需要时填写实际回环地址（如 `localhost:8080`），勾选启用、保存并重启 Gemini。仅代理 Host 出站 HTTP/HTTPS，本机回环仍直连；不更改全局代理，也不保证 cloudflared 连通。运行 `node -p "typeof require('node:http').setGlobalProxyFromEnv"`，返回 function 才支持。端口变化需手动更新。其他错误见 [故障排查](troubleshooting-user.zh-CN.md)。

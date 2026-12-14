# Local DC Gemini · C5 独立版安装与关联

> 历史阶段操作记录：本文保留 C5 初期 ngrok/OAuth 接入步骤。后续 C5-U 已扩展公网提供商，Gemini 官方网页四模式真实验收现已通过；当前适配状态为独立 Beta / Maintenance Only。不要将本文中的“仍需完成验收”理解为当前状态，也不要将早期单一提供商步骤视为完整的当前部署指南。最新状态以根目录 ROADMAP 及 C5-N/C5-U 验收记录为准。

此工作区记录 Windows 本地 OAuth 和 14/21 工具适配的 C5 阶段实现，不是整套 M7 正式发行版，也不是 ChatGPT 正式服务。

## 本地首次准备（Windows 11）

1. 运行 `Start-Gemini.cmd`（位于本目录）。它仅调用 Node.js 启动本地交互控制台，不在系统中注册服务。
2. 如果你的免费 ngrok 账户尚未创建，请在 **ngrok 官方网页** `https://dashboard.ngrok.com/signup` 注册 Free 账号，不选择付费升级。
3. 在官方 Dashboard 的 Domains / Assigned Dev Domain 复制免费分配的固定 `https://...ngrok-free.dev` 地址。**域名不是密码，可提供给 ChatGPT 继续调试。**
4. 进入 `https://dashboard.ngrok.com/get-started/your-authtoken` 查找账号 authtoken。**不要发送给 ChatGPT！** 在本地控制台选择 [2]，粘贴到隐藏输入框（显示星号），用当前 Windows 用户 DPAPI 加密保存。
5. 本机控制台选 [1] 粘贴固定域名。默认从 Restricted + 14 工具开始。选 [3] 启动 OAuth + ngrok；选 [0] / [11] 核对本地 MCP 和真实公网 OAuth 元数据。要在网页授权前先确认公网状态是 verified。
6. 在 Gemini 官方网页版的“自定义应用 → 连接到 MCP 服务器”中输入 `https://<分配的域名>/mcp`，记录页面提供的精确 OAuth 回调 URL。回到本机 [4] 注册这个 Google 回调，[6] **仅在本机屏幕显示** Client ID/Client Secret，复制到 Gemini 客户端 OAuth 参数，不要截图或发送给 ChatGPT。
7. 在本机 [5] 创建一次五分钟有效的 OAuth 预授权，然后在 Gemini 官方网页完成连接，按计划进行测试。若超过五分钟，再执行一次 [5]，不必重新生成客户端。
8. 开启 21 工具或 Full 文件权限前，先 [9] 停止，选 [7] 切换，按提示输入 `ENABLE`；再 [3] 启动并重新完成 Google OAuth 授权。**Restricted 仅限制文件工具，不是终端的 Windows 用户沙箱**。
9. 正常关闭可选 [9]、[Q]。重启后的 ngrok 固定域名不应改变，OAuth 客户端及 refresh grant 由 DPAPI 保存；是否能在 Gemini 官方网页无感恢复尚需实际验收。

## 安全、费用与数据边界

- ngrok 免费套餐存在请求/流量额度和可能的浏览器警告，用户应遵守官方免费套餐规则。C5 **不能保证未经真实测试的 Gemini 兼容**。
- ngrok 可执行文件在本工作区忽略目录 `test-runtime/gemini-personal/bin/ngrok.exe`，经官方 Authenticode 签名验证；不修改系统 PATH、网络代理及 Windows 服务。
- OAuth 令牌、ngrok authtoken 都仅保存在实例独立的 Windows DPAPI 凭据文件中，不写入 Git。控制台 [6] 仅限向 Gemini 的 OAuth 设置填写 Client ID/Secret。
- 免费静态公网入口将使工具能力经 OAuth 可被 Gemini 调用，请勿在共享账号/不受信任设备下启用 Full/terminal。
- 如果公开元数据返回的是 ngrok 浏览器警告 HTML 或其他错误，报告实际状态，不绕过付费/浏览器安全限制。
- 本次版本保持 ChatGPT 正式部署、Core 和 GUI 分支不变。

自动化回归执行：`npm.cmd test`。详细验收、后续联调见 `C5-ACCEPTANCE.md` 与 `C5-HANDOFF.md`。


## C5-U 可选公网提供商（统一接口候选）

C5-U 已在 Gemini 独立分支中增加 TunnelManager。原 ngrok 域名和本地 DPAPI Token 的 [1]/[2]/[3] 流程保留。独立控制台增加 [13] 选择提供商、[14]/[15] 配置或清理 Named 的 DPAPI 凭据；CLI 新增 tunnel.capabilities、tunnel.provider.get/set、tunnel.credential.set/clear。具体配置和安全边界见 C5-U-ARCHITECTURE.md。

- Cloudflare Quick：无需账户和固定域名，启动时自动发现随机 trycloudflare.com 地址，建立发行地址后才能开放 OAuth；进程重建分配的新域名会使旧授权失效，需重新关联 Gemini。此能力仅通过本地真实 OAuth/HTTP + mock Agent 验收，未经新一轮真实公网 L5。Quick Tunnel 不支持 SSE。
- Cloudflare Named（C5-N）：已接入本地受管 Agent，使用固定 HTTPS Issuer、可配置固定回环 localPort（默认 18767）、DPAPI Token、受限 ACL 临时文件和单实例进程所有权；真实公网必须由用户创建独立 Tunnel 与 Published Route 后验收。详见 C5-N-HANDOFF.md 和 C5-N-ACCEPTANCE.md。
- External HTTPS：外部公网转发由用户维护，LDC 只核对 OAuth 资源元数据并提供本地回环 OAuth 端口，不停止不属于自身的进程。
- ngrok：原 C5 适配器保留且经过回归；需账户提供固定免费域名与本人本地输入 authtoken 方可公网验收。

配置切换需要停止实例；当发行地址变化时需明确 RESET，CLI 还要求 revision 及 riskAcknowledged。Restricted/Full、14/21 工具、旧 OAuth 安全边界不因选择公网提供商而变化。Cloudflare Quick 客户端可使用本机 C2 已验证签名的版本，独立运行目录为 test-runtime/gemini-personal/bin/cloudflared.exe，不安装系统服务。


## 2026-11-29 战略调整（当前有效）
C5-L5 本地交付 VERIFIED，官网完整验收 PARTIAL；沿用既有证据，不重复本地/公网回归。GEMINI-GRAD-PLAN.md 定义剩余官网调用 G0 与真实软测作业 G1。G0 待用户免费账户确认、新密钥关联及显式 Full/terminal 授权；G1 待具体作业与隔离目录确认。毕业后按需维护。C6/C7 DEFERRED，保留 COMMON-INTEGRATION.md，不作为毕业门槛。公共 ROADMAP.md 由主线维护，不修改。NEXT_ACTION: G0.1 新密钥关联、官网14工具发现及实际读取。

## 2026-11-29 最新战略调整（覆盖此前毕业条件）
ChatGPT 原生 Free 基础工程能力已由主线实证；用户已订阅 Google AI Pro。Gemini 网页端定位 BETA / MAINTENANCE ONLY（四模式结项后生效）。
G0 仅要求官方网页真实四模式基础验收：Restricted/Files 14 已有有效证据；Restricted/Terminal 21 已有发现、实际命令及边界证据，必要文件写入按缺项补验；Full/Files 14 与 Full/Terminal 21 官网实际调用 PENDING。每模式发现对应工具集、代表性读写及必要文件操作、授权根边界或独立根外夹具访问；终端模式实际命令及返回核验。确认模式切换和实例隔离。取消逐项调用21工具的强制门槛；复用 OAuth、Named Tunnel、恢复及54/54、6/6、40/40有效回归，不重复整套测试。新密钥重新关联仍须完成；Full/Terminal 须显式授权，终端不是 OS 沙箱。
G1 综合工程毕业考试：TRANSFERRED TO ANTIGRAVITY；免费账户专项考试不再是结项门槛。G2：四模式通过后进入 BETA / MAINTENANCE ONLY。C6/C7 DEFERRED，GUI 标记 Beta，不阻塞主线发行。保留适配器、OAuth、Named Tunnel、权限、独立实例及接口；实际需求、平台变化或明确缺陷才恢复，入口为本工作区 AGENTS/STATE/TASKS 与 GEMINI-GRAD-PLAN.md。
最新接管实测：历史 PID 56448 不存在，18767 无监听，OAuth 本地元数据无法连接；实例未运行。HEAD c35ff8f1c7fe7a41e175f3b60100e899d525cbb8。NEXT_ACTION: 恢复已有独立实例（不重建隧道），用户本机查看新密钥并更新官网、一次预授权、新对话；补齐四模式缺项后恢复 Restricted/Files、归档结项。不得修改公共路线图或其他工作区。

## GEMINI-GRAD 当前状态

Gemini 官网四模式基本能力已验收。日常保留 Restricted / Files（14 项）。切换模式后检查白名单是否完整，再重新关联现有应用并开新对话。终端命令以当前 Windows 用户权限执行。[验收及恢复入口](GEMINI-GRAD-PLAN.md)

# Local DC M1：Gemini 双端统一架构与管理契约

## 1. 目标与边界

本契约定义 Local Desktop Commander 在管理协议 v1 下同时管理 **ChatGPT (OpenAI)** 与 **Gemini 网页端** 两个独立 AI 传输通道的架构、进程归属、隔离边界与接口规范。

- **零退化原则**：保留全部既有 OpenAI / `local-dev` 管理操作、配置路径、DPAPI 凭据路径、操作锁与进程校验逻辑不变。
- **能力复用原则**：Gemini 侧复用既有的 `transports/gemini/`（`runner.mjs`、`bridge.mjs`、`gateway.mjs`、`oauth.mjs`、`oauth-gateway.mjs`、`tunnel-manager.mjs`、`cloudflare-named-agent.mjs`、`secret-store.mjs`），不重写 Bridge、OAuth 或 Tunnel。
- **双端隔离原则**：一个 GUI 入口管理两个独立传输槽位；两端拥有独立互斥锁、独立进程、独立凭据、独立文件权限配置、独立工具模式、独立 Revision 与独立脱敏日志。

## 2. 进程与生命周期模型

| 维度 | ChatGPT (OpenAI / local-dev) | Gemini (Detached Host) |
| :--- | :--- | :--- |
| **管理调用方式** | 单请求无状态 PowerShell 5.1 子进程 (`LDC-CLI.ps1`) | 同一单请求无状态 PowerShell 5.1 子进程 (`LDC-CLI.ps1`) |
| **内建可信 Adapter** | `management/LDC-OpenAI.ps1` / `LDC-LocalDev.ps1` | `management/LDC-Gemini.ps1` |
| **后台常驻进程** | `tunnel-client.exe`（托管 `node engine/stdio.mjs --tunnel`） | `node.exe transports/gemini/host.mjs`（托管 `GeminiRunner`、MCP `stdio.mjs`、OAuth Gateway 与 Tunnel 子进程） |
| **操作互斥锁** | `Local\LDC-management-<instanceKey>` | `Local\LDC-management-<instanceKey>-gemini` |
| **运行数据目录** | `engine/runtime/`、`management/runtime/` | `management/runtime/gemini/`（独立隔离，含 `host.json`、`<id>/target.json`、`<id>/tunnel-config.json`、`<id>/credentials/*.dpapi`、`<id>/logs/events.ndjson`） |
| **GUI 关闭后行为** | 服务继续在后台运行，重开 GUI 恢复状态 | 服务继续在后台运行，重开 GUI 恢复状态 |

## 3. Gemini Detached Host (`transports/gemini/host.mjs`) 安全与归属契约

`host.mjs` 是后台常驻宿主，启动后：
1. 在 `127.0.0.1:0`（系统随机回环端口）监听私有控制 HTTP 接口，**绝不绑定非回环地址**。
2. 生成一次性 256-bit 随机本地控制密钥（`controlToken`），仅存于内存与受限控制文件 `host-token.txt`（仅当前用户与 SYSTEM 可读，退出时自动清理）。
3. 原子写入 `host.json`：`{ schema: 1, runtime, instanceId, pid, controlPort, startedUtc, mode }`。
4. `management/LDC-Gemini.ps1` 在执行状态观测、控制调用或停止前，必须核验：
   - `host.json` 路径无重解析点（`Assert-LdcPlainPath`）；
   - PID 对应的进程存在，且 `ExecutablePath` 为 `node.exe`；
   - 进程 `CommandLine` 包含本工作区精确 `transports/gemini/host.mjs` 路径与匹配运行目录；
   - `host.json` 修改时间与进程启动时间（`CreationDate`）一致；
   - `controlPort` 的 TCP 监听者 PID 唯一匹配该 `host.mjs` 进程 PID。
   - 若以上任一校验失败，状态报告为 `unsafe`，拒绝自动停止或向未知进程发送请求。
5. 停止流程优先通过已鉴权的回环 `POST /shutdown` 触发 `runner.stop()` 优雅清理（确保 `cloudflared` 临时 Token 文件与 `owner.lock` 被安全释放），超时后再经 PID + Birth 二次复核执行 `taskkill /PID <pid> /T /F`。

## 4. 管理协议 v1 扩展（向后兼容）

原有 `protocol: 1` 请求/响应格式和所有既有操作保持完全不变。新增 Gemini 命名空间操作与双端描述字段：

### 4.1 发现与总览
- `capabilities`：
  - `transports` 同时返回 `openai`（或 `local-dev`）与 `gemini` 两个内建可执行描述符（`contract: 1`）。
  - `operations` 包含既有全部操作及新增的 `gemini.*` 操作。
- `extensions`：
  - `transports/gemini/manifest.json` 经 `Read-LdcExtensionManifest` 严格校验；当内建可信 `management/LDC-Gemini.ps1` 已注册时标记 `origin: "builtin"`、`executable: true`。
- `state`：
  - 保留原有全部顶层字段（`instance`、`actual`、`configuration`、`fileAccess`、`readiness`、`transports`、`task`）不变。
  - 新增 `gemini` 字段，提供 Gemini 端实时只读状态快照（`state`、`pid`、`birth`、`enginePid`、`port`、`toolCount`、`fileAccess`、`connection`、`tunnelCredentialsConfigured`、`auditHealthy` 等）。

### 4.2 Gemini 专属操作（全部走 `gemini` 独立互斥锁）
| 操作 | 类型 | 参数与行为 |
| :--- | :--- | :--- |
| `gemini.state` | 只读 | 返回 Gemini 完整观测快照（Host 进程归属 + 实时状态或离盘配置状态） |
| `gemini.proxy.get` | 只读 | 读取独立目标 enabled、address、revision。运行值查看 gemini.state 的 host.proxy。 |
| `gemini.proxy.set` | 变更 | confirmed=true、revision、布尔 enabled、回环 HTTP address。关闭可保留地址，false 配合 null 清除。下次启动生效，启用要求 Node 支持 http.setGlobalProxyFromEnv。 |
| `gemini.config.get` | 只读 | 返回 Gemini 目标/实际权限配置、授权根、工具模式与 `revision` |
| `gemini.config.set` | 变更 | 需 `confirmed: true` + `revision`；停止状态下可修改 `accessMode`/`toolMode`/`root`/`tools`；提权（`full` 或 `terminal`）需 `riskAcknowledged: true` |
| `gemini.start` | 变更 | 需 `confirmed: true`；支持 `oauth`、`tunnel`（默认由配置或显式参数决定）；提权模式需 `riskAcknowledged: true`；后台拉起 `host.mjs` 并等待就绪 |
| `gemini.stop` | 变更 | 需 `confirmed: true`；先优雅关闭再校验进程退出；绝不触碰 OpenAI 进程 |
| `gemini.restart` | 变更 | 需 `confirmed: true`；停止后按相同模式重启 |
| `gemini.tunnel.capabilities` | 只读 | 返回支持的 Tunnel 提供商能力矩阵 |
| `gemini.tunnel.provider.get` | 只读 | 返回当前 Tunnel 提供商配置与 `tunnelConfigRevision` |
| `gemini.tunnel.provider.set` | 变更 | 需 `confirmed: true` + `revision`；变更 Issuer 需 `resetAuth: true` 与 `riskAcknowledged: true` |
| `gemini.tunnel.credential.set` / `clear` | 变更 | 需 `confirmed: true`；写入/清除对应提供商 DPAPI 密文（绝不回显明文） |
| `gemini.tunnel.check` | 只读 | 运行中触发公网元数据与 `/mcp` 401 真实探测 |
| `gemini.oauth.status` | 只读 | 返回 OAuth 客户端注册与有效 Grant 数量 |
| `gemini.oauth.register` | 变更 | 需 `confirmed: true` + `callbackUrl`；向运行中 OAuth Gateway 注册 Google 回调 |
| `gemini.oauth.arm` | 变更 | 需 `confirmed: true`；开启一次性 5 分钟预授权窗口 |
| `gemini.oauth.revoke` | 变更 | 需 `confirmed: true`；撤销全部有效 Access/Refresh Grants |
| `gemini.logs` | 只读 | 返回 Gemini 脱敏审计日志摘要与日志路径 |

## 5. 安全边界
- 权限模式：`Restricted` 仅约束文件工具，`Full` 与 `terminal` 必须显式确认；完整终端拥有当前 Windows 用户权限，不视为 OS 沙箱。
- 凭据保护：OAuth 凭据与 Cloudflare/ngrok Tunnel Token 全部使用当前用户 Windows DPAPI 加密，管理 API 响应和日志中绝不输出明文密钥或 Token。
- 权限提升与 Issuer 变更：沿用既有策略，扩大工具/权限或更换公网 Issuer 时失效旧 OAuth 授权。

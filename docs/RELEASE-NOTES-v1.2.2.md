# Local Desktop Commander v1.2.2 — 三端统一与易用性稳定版（2026-12-23）

## 核心更新

- **Claude Remote MCP 正式支持**：通过共享 `transports/remote-mcp/profiles/{gemini,claude}.mjs` 与 `clientProfile` 参数化复用远程传输层，同时保持三端运行期完全隔离（独立互斥锁、独立运行目录 `management/runtime/claude/`、独立默认端口 `18770`、独立授权根与工具模式、独立 DPAPI 凭据、独立进程树）。Claude 专属启用受控 DCR 与回调策略，Gemini 维持原有手动注册与数据目录零破坏。新增 `management/LDC-Claude.ps1`、`LDC-Core/Protocol/Routes` 全面接入，默认冷启动超时提升至 45 秒。
- **GUI「连接与设置」合并与三端面板**：原「连接管理」与「运行设置」合并为单一「连接与设置」导航页，顶部通过 `ChatGPT / Gemini / Claude / 共享与向导` 分段切换；「服务概览」扩展为三端卡片。
- **Gemini / Claude OAuth 凭据受控显隐与安全复制**：新增 `gui/LocalSecretReader.cs`，在 WPF 本地通过 Win32 `CryptUnprotectData` 按需读取当前实例 DPAPI 凭据，**不经过 PowerShell stdout 或通用管理 JSON API**；默认掩码、支持直接复制、15 秒自动重掩码、失焦/切页/最小化/锁屏/重置时立即清除；复制时写入 Windows 剪贴板历史与云同步排除标记，并在 30 秒后通过剪贴板序列号校验安全清理。
- **M2 三端调用观测增强**：`trace.query` 自动聚合 Claude 观测目录，监听 `claude.state` 变化，新增 `Claude` 筛选选项，并在调用详情卡片显式展示脱敏的 **执行者（Actor） / 操作性质 / 被执行对象（Target） / 回传状态（含未知结果语义）**。
- **安装、打包与 CLI 缺陷修复**：
  - `scripts/FirstRun-GUI.ps1` 新增 `Claude` 与 `All` 初始化选项及独立 `management/claude.initialized` 标记。
  - 修复 `scripts/package-b7-rc.ps1` 传入相对 `-OutputDirectory` 时的 `FILES.sha256` 路径截断问题（新增 `tests/v122-package-path.ps1` 7/7 回归）。
  - 修复 `management/LDC-CLI.ps1` 在 UTF-8 控制台下未剥离前导 BOM（`0xFEFF`）导致 `ConvertFrom-Json` 抛出 `INITIALIZATION_OR_PARSE_FAILED` 的缺陷。
  - `scripts/package-b7-rc.ps1` 与 `scripts/Update-LDC-GUI.ps1` 同步白名单与必需组件校验。

## 验收与豁免披露

- **已验证通过**：PowerShell 5.1 AST 34/34、`v122-package-path.ps1` 7/7、`dotnet build -c Release` 0 警告 0 错误、`gui-contract --v121` 5/5；隔离 Node 测试 `claude-oauth.test.mjs` 3/3 与 `oauth.test.mjs` 1/1（含真实原生 MCP `read_file`、DPAPI、重启刷新与撤销拒绝）；DPAPI 跨语言互操作与防穿越隔离 7/7；v1.2.1 → v1.2.2 原位升级（`files=403`，Gemini 配置与 DPAPI 字节级未变）与注入中断回滚；**Claude Desktop 实机验收**（OAuth 2.1/DCR 重新授权、`read_file` 放行、根外拦截、本地 `events.ndjson` 与 M2 `trace.query` 自动聚合核对一致）。
- **经用户批准豁免（未在本版重复实机）**：运行中真实代理切路（D）、写入断链未知结果实机演练（F）、专机 30 分钟压测，以及 ChatGPT / Gemini 重复网页实测（沿用 v1.2.1 实机结论与本次自动化升级/单测结论）。

---

# Local Desktop Commander v1.2.2 — Multi-Client Integration & Usability (2026-12-23)

## Highlights

- **Official Claude Remote MCP Support**: Reuses the shared remote-MCP transport via `transports/remote-mcp/profiles/{gemini,claude}.mjs` and `clientProfile` parameterization while keeping all three providers strictly isolated at runtime (independent mutex, runtime directory `management/runtime/claude/`, default port `18770`, authorized root/tool mode, DPAPI credentials, and process tree). Controlled DCR and Claude callback policies apply only to Claude; Gemini preserves its manual OAuth flow and existing runtime layout. Default Claude startup timeout raised to 45s.
- **Merged Connect & Settings Tab**: Merges "连接管理" and "运行设置" into a single **「连接与设置」** sidebar tab with top-level `ChatGPT / Gemini / Claude / 共享与向导` switching and a 3-provider overview.
- **Controlled OAuth Secret Reveal & Safe Copy**: Adds `gui/LocalSecretReader.cs` using Win32 `CryptUnprotectData` directly inside WPF (never crossing PowerShell stdout or management JSON APIs). Masked by default, direct copy without revealing, 15s auto-remask, immediate clear on blur/switch/minimize/lock/reset, Windows Clipboard History & Cloud Sync exclusion flags, and 30s sequence-checked clearing.
- **M2 Tri-Client Observability**: Auto-aggregates Claude observability directories in `trace.query`, monitors `claude.state` changes, adds a `Claude` filter, and surfaces redacted **Actor / Category / Target / Delivery State** in the detail card.
- **Setup, Packaging & CLI Fixes**: Adds `Claude` and `All` options to `scripts/FirstRun-GUI.ps1` with independent `management/claude.initialized`; fixes relative `-OutputDirectory` slicing in `scripts/package-b7-rc.ps1` (`tests/v122-package-path.ps1` 7/7); fixes leading UTF-8 BOM (`0xFEFF`) handling in `management/LDC-CLI.ps1`; updates package and updater allowlists.

## Verification & Waivers

- **Verified**: PowerShell 5.1 AST 34/34, `v122-package-path.ps1` 7/7, `dotnet build -c Release` 0 warnings/0 errors, `gui-contract --v121` 5/5; isolated Node tests `claude-oauth.test.mjs` 3/3 and `oauth.test.mjs` 1/1; DPAPI interop & isolation 7/7; v1.2.1 → v1.2.2 in-place upgrade (`files=403`, byte-for-byte preservation of Gemini config & DPAPI) and interrupted rollback; **Claude Desktop live acceptance** (OAuth 2.1/DCR re-auth, authorized `read_file`, out-of-root denial, `events.ndjson` and M2 `trace.query` aggregation verified).
- **Waived by user**: Live proxy failover (D), write-disconnect unknown outcome drill (F), 30-min dedicated perf, and repeated live ChatGPT/Gemini web runs (covered by v1.2.1 live evidence plus this release's automated suites).

# Local Desktop Commander v1.2.4 (Stable)

**Release Date**: 2026-12-24  
**Channel**: ChatGPT + Gemini + Claude Stable (Windows x64)

## 中文说明（Chinese）

### 主要更新
- **EXE 直启与单实例保护**：新增按实例目录隔离的单实例互斥锁与前置窗口激活，重复打开时自动唤醒已有窗口；启动前内置检查 `management/LDC-CLI.ps1` 与未完成维护事务（`.ldc-maintenance.json`），支持桌面与开始菜单快捷方式直接指向 `LocalDC.Gui.exe --root <安装目录>`。
- **调用观测性能优化与自动归档**：`trace.query` 新增 `dirsOnly: true` 快速路径用于目录发现，避免高频扫描历史日志；对已退出引擎的旧日志自动非破坏性归档至 `archive/`，并按时间倒序限制初始扫描文件数。
- **Claude 启动管道与一键启动体验**：修复 `claude.start` / `claude.restart` 在分离式子进程保留 stderr 句柄时的退出等待问题；「一键启动」自动跳过尚未初始化或未配置公网 Issuer 的通道，并将共享错误提示文案去硬编码化。
- **统一离线维护核心（`management/LDC-Maintenance.ps1`）**：集中收口维护锁、三端停止检查、用户状态保护快照（配置、初始化标记与 DPAPI 凭据哈希）、依赖安装校验、事务日志、失败回滚（`COMMITTED` 后清理警告不误回滚）、暂存式全新安装与失败重试、按清单精准卸载（`KeepConfig` 保留未登记与用户修改文件）、保留配置卸载后自动恢复安装，以及彻底清理。`Update-LDC-GUI.ps1` 已切换为复用同一核心。
- **启动提速与断电锁文件自愈（Gemini & Claude 双端共享）**：
  - `verifyNamedPublic` 三路公网探针改为 `Promise.all` 并发执行；
  - `saveOwner()` 合并双 PID 的 `Win32_Process` 查询（减少一次冷启 `powershell.exe`），`validateRoot()` 增加进程内目录缓存并在配置变更时失效；
  - `verifyCloudflaredBinary` 在每次 Node 原生校验钉死 SHA-256 后，按「路径 + SHA-256 + mtimeMs + size」缓存 Authenticode 验签结果；
  - `cloudflare-named` 支持两阶段就绪（`asyncPublicProbe: true`）：先返回 `connecting` / `verified: false`，公网探针通过后再异步转 `ready` / `tunnel-public-verified`；拆分 `lastProbeUtc`、`lastVerifiedUtc`（仅成功更新）、`lastFailureUtc`；
  - 关键落盘（`owner.lock`、`.named-owners/*.json`、`cloudflare-named-owner.json`、`state.json`、`*.dpapi`）统一补充 `fsyncSync` + 原子替换以降低异常断电损坏概率；
  - 全 `0x00` 字节损坏的 `owner.lock` / `.named-owners/*.json` / 临时文件在保守确认无存活进程且非未知状态后自动清理重建并记录 `recovered-corrupt-lock` 审计事件（非零损坏 JSON 与归属不明状态仍严格拒绝）；全零损坏的 `oauth-state.dpapi` 返回明确错误码 `OAUTH_STATE_CORRUPTED`。
- **发行包校验与信任边界**：当前正式模式采用「可信 SHA-256 前置校验（`LocalDC-Setup.exe` 解压或执行任何包内代码前先验包）+ `LDC-RELEASE-MANIFEST.json` 逐文件精确集合双向校验」。仓库内置零依赖 `management/release-signature.mjs`（Ed25519），待后续独立发行签名密钥就绪后启用强制签名模式。
- **Windows 图形化安装与维护向导（`LocalDC-Setup.exe`）**：提供单文件 All-in-One WPF 向导，内置完整 v1.2.4 发行包及编译期钉死 SHA-256，无需额外下载或手动解压 ZIP（支持跟随系统 / 浅色 / 深色三态主题、全新安装 / 恢复安装、修复增配、离线升级与安全卸载）。首次安装仍需满足 Node.js 20+ 运行环境与 npm 依赖获取条件。

### 安全与架构边界
- 保持 **Gemini 与 Claude 双隧道独立隔离**（各用独立 Cloudflare Named Tunnel、子域名、DPAPI 凭据与授权根）。
- 在线自动下载与自动更新继续延期至 `v1.2.5`。

---

## English Notes

### Highlights
- **Direct EXE Launch & Single-Instance Guard**: Added a per-instance mutex with foreground window activation and built-in startup preflight checks (`management/LDC-CLI.ps1` and `.ldc-maintenance.json`). Shortcuts can launch `LocalDC.Gui.exe --root <installDir>` directly.
- **Fast Observability & Auto-Archiving**: Added a `dirsOnly: true` fast path to `trace.query` for directory discovery, non-destructive auto-archiving of exited-engine logs to `archive/`, and newest-first file capping on initial scan.
- **Claude Start Pipe & Start-All Polish**: Added `claude.start` / `claude.restart` to the detached-stderr exit-wait fix in `ManagementClient.cs`. `StartAll` skips unconfigured providers cleanly, and shared OAuth/tunnel error messages are now provider-agnostic.
- **Unified Offline Maintenance Core (`management/LDC-Maintenance.ps1`)**: Consolidated maintenance locking across install/repair/upgrade/uninstall, 3-provider stop checks, user-state preservation snapshots (hashing configs, init flags, and DPAPI files without reading plaintext), transactional upgrade/rollback (post-`COMMITTED` cleanup warnings never trigger rollback), staged fresh install with clean retry, manifest-driven `KeepConfig` uninstall (preserving unregistered and user-modified files), automatic Restore Install over preserved configs, and `FullClean` uninstall. `Update-LDC-GUI.ps1` delegates to the same core.
- **Startup Speedup & Power-Loss Lock Self-Healing (Shared Gemini & Claude Transport)**:
  - Concurrent `Promise.all` execution for the 3 `verifyNamedPublic` probes;
  - Batched `Win32_Process` query for `[process.pid, child.pid]` in `saveOwner()` and in-process `validateRoot()` caching (cleared on reconfiguration);
  - Authenticode signature cache keyed by `(path, sha256, mtimeMs, size)` after always verifying pinned SHA-256 natively in Node;
  - Two-phase readiness (`asyncPublicProbe: true`) for `cloudflare-named` tunnels (returns `connecting` / `verified: false` until the async probe succeeds), with distinct `lastProbeUtc`, `lastVerifiedUtc` (success only), and `lastFailureUtc` timestamps;
  - `fsyncSync` + atomic rename for critical lock/state/DPAPI writes to reduce corruption risk on sudden power loss;
  - Conservative self-healing of all-zero `owner.lock`, `.named-owners/*.json`, and transient files only when no owning PID is alive and OS process checks succeed (`recovered-corrupt-lock` audit event; non-zero corrupt JSON and unknown states remain rejected); explicit `OAUTH_STATE_CORRUPTED` error for all-zero `oauth-state.dpapi`.
- **Package Verification & Trust Boundary**: Current releases use trusted SHA-256 pre-verification (`LocalDC-Setup.exe` verifies the ZIP before extracting or running any bundled code) plus strict bidirectional `LDC-RELEASE-MANIFEST.json` file-set verification. The zero-dependency `management/release-signature.mjs` (Ed25519) helper is included for future signed releases once an independent signing key is provisioned.
- **Graphical Installer & Maintenance Wizard (`LocalDC-Setup.exe`)**: Provides a single-file All-in-One WPF wizard bundling the full v1.2.4 release package and its pinned SHA-256 (no separate ZIP download or extraction required), with System/Light/Dark themes covering Fresh/Restore Install, Repair/Add-Provider, Offline Upgrade, and Safe Uninstall (instance-scoped shortcuts). First-time dependency installation still requires Node.js 20+ and npm package availability.

### Boundaries & Deferred Items
- **Dual-tunnel isolation** for Gemini and Claude is intentionally preserved (separate Named Tunnels, subdomains, DPAPI credentials, and authorized roots).
- In-app online auto-download and auto-upgrade remain deferred to `v1.2.5`.

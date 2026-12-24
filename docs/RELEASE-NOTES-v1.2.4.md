# Local Desktop Commander v1.2.4 (Stable)

**Release Date**: 2026-12-24  
**Channel**: ChatGPT + Gemini + Claude Stable (Windows x64)

## 中文说明（Chinese）

### 主要更新
- **EXE 直启与单实例保护**：新增按实例目录隔离的单实例互斥锁与前置窗口激活，重复打开时自动唤醒已有窗口；启动前内置检查 `management/LDC-CLI.ps1` 与未完成维护事务（`.ldc-maintenance.json`），支持桌面与开始菜单快捷方式直接指向 `LocalDC.Gui.exe --root <安装目录>`。
- **调用观测性能优化与自动归档**：`trace.query` 新增 `dirsOnly: true` 快速路径用于目录发现，避免高频扫描历史日志；对已退出引擎的旧日志自动非破坏性归档至 `archive/`，并按时间倒序限制初始扫描文件数。
- **Claude 启动管道与一键启动体验**：修复 `claude.start` / `claude.restart` 在分离式子进程保留 stderr 句柄时的退出等待问题；「一键启动」自动跳过尚未初始化或未配置公网 Issuer 的通道，并将共享错误提示文案去硬编码化。
- **统一离线维护核心（`management/LDC-Maintenance.ps1`）**：集中收口维护锁、三端停止检查、用户状态保护快照（配置、初始化标记与 DPAPI 凭据哈希）、依赖安装校验、事务日志、失败回滚、全新安装、修复增配与安全卸载（保留配置 / 彻底清理）。`Update-LDC-GUI.ps1` 已切换为复用同一核心。
- **启动提速与断电锁文件自愈（Gemini & Claude 双端共享）**：
  - `verifyNamedPublic` 三路公网探针改为 `Promise.all` 并发执行；
  - `saveOwner()` 合并双 PID 的 `Win32_Process` 查询（减少一次冷启 `powershell.exe`），`validateRoot()` 增加进程内目录缓存；
  - `verifyCloudflaredBinary` 在每次 Node 原生校验钉死 SHA-256 后，按「路径 + SHA-256 + mtimeMs + size」缓存 Authenticode 验签结果；
  - `cloudflare-named` 支持两阶段就绪（`asyncPublicProbe: true`）：先返回 `connecting` / `verified: false`，公网探针通过后再异步转 `ready` / `tunnel-public-verified`；
  - 关键落盘（`owner.lock`、`.named-owners/*.json`、`cloudflare-named-owner.json`、`state.json`、`*.dpapi`）统一补充 `fsyncSync` + 原子替换；
  - 全 `0x00` 字节损坏的 `owner.lock` / `.named-owners/*.json` / 临时文件在核实无存活进程后自动清理重建并记录 `recovered-corrupt-lock` 审计事件（非零损坏 JSON 仍严格拒绝）；全零损坏的 `oauth-state.dpapi` 返回明确错误码 `OAUTH_STATE_CORRUPTED`。
- **可信发行清单与 Ed25519 签名验证**：新增零依赖 `management/release-signature.mjs`，支持 Ed25519 密钥生成、清单签名与离线验签；打包脚本在 `LDC-RELEASE-MANIFEST.json` 中内嵌逐文件 SHA-256 清单（`files`）。
- **Windows 图形化安装与维护向导（`LocalDC-Setup.exe`）**：新增单文件自包含 WPF 安装向导，支持全新安装、修复/增配通道、离线事务升级与安全卸载。

### 安全与架构边界
- 保持 **Gemini 与 Claude 双隧道独立隔离**（各用独立 Cloudflare Named Tunnel、子域名、DPAPI 凭据与授权根）。
- 在线自动下载与自动更新继续延期至 `v1.2.5`。

---

## English Notes

### Highlights
- **Direct EXE Launch & Single-Instance Guard**: Added a per-instance mutex with foreground window activation and built-in startup preflight checks (`management/LDC-CLI.ps1` and `.ldc-maintenance.json`). Shortcuts can launch `LocalDC.Gui.exe --root <installDir>` directly.
- **Fast Observability & Auto-Archiving**: Added a `dirsOnly: true` fast path to `trace.query` for directory discovery, non-destructive auto-archiving of exited-engine logs to `archive/`, and newest-first file capping on initial scan.
- **Claude Start Pipe & Start-All Polish**: Added `claude.start` / `claude.restart` to the detached-stderr exit-wait fix in `ManagementClient.cs`. `StartAll` skips unconfigured providers cleanly, and shared OAuth/tunnel error messages are now provider-agnostic.
- **Unified Offline Maintenance Core (`management/LDC-Maintenance.ps1`)**: Consolidated maintenance locking, 3-provider stop checks, user-state preservation snapshots (hashing configs, init flags, and DPAPI files without reading plaintext), transactional upgrade/rollback, fresh install, repair/add-provider, and safe uninstall (`KeepConfig` / `FullClean`). `Update-LDC-GUI.ps1` delegates to the same core.
- **Startup Speedup & Power-Loss Lock Self-Healing (Shared Gemini & Claude Transport)**:
  - Concurrent `Promise.all` execution for the 3 `verifyNamedPublic` probes;
  - Batched `Win32_Process` query for `[process.pid, child.pid]` in `saveOwner()` and in-process `validateRoot()` caching;
  - Authenticode signature cache keyed by `(path, sha256, mtimeMs, size)` after always verifying pinned SHA-256 natively in Node;
  - Two-phase readiness (`asyncPublicProbe: true`) for `cloudflare-named` tunnels (returns `connecting` / `verified: false` until the async probe succeeds);
  - `fsyncSync` + atomic rename for critical lock/state/DPAPI writes;
  - Safe self-healing of all-zero `owner.lock`, `.named-owners/*.json`, and transient files when no owning PID is alive (`recovered-corrupt-lock` audit event; non-zero corrupt JSON remains rejected); explicit `OAUTH_STATE_CORRUPTED` error for all-zero `oauth-state.dpapi`.
- **Trusted Manifest & Ed25519 Verification**: Added zero-dependency `management/release-signature.mjs` for Ed25519 keygen, signing, and offline verification, and embedded an exact per-file SHA-256 map (`files`) in `LDC-RELEASE-MANIFEST.json`.
- **Graphical Installer & Maintenance Wizard (`LocalDC-Setup.exe`)**: Added a single-file self-contained WPF wizard covering Fresh Install, Repair/Add-Provider, Offline Upgrade, and Safe Uninstall.

### Boundaries & Deferred Items
- **Dual-tunnel isolation** for Gemini and Claude is intentionally preserved (separate Named Tunnels, subdomains, DPAPI credentials, and authorized roots).
- In-app online auto-download and auto-upgrade remain deferred to `v1.2.5`.

# Local Desktop Commander v1.2.3 — 三端修补与安全加固版（2026-12-23）

本版本为针对 `v1.2.2` 独立交付评审所确认真实缺陷的快速修补版（未重写或移动 `v1.2.2` 标签）。

## 核心修复

- **P0 修复：「一键启动全部 / 全部停止」纳入 Claude**：`gui/M1GeminiWindow.cs` 补齐 `claude.start` 与 `claude.stop`，确认框列出全部实际目标与高权限提示；逐端 `try/catch` 隔离，单端失败不阻断其他端停止，并在失败时明确汇报具体通道。
- **P1 修复：三端初始化、事件与升级验证一致化**：
  - `management/LDC-Claude.ps1`：`initialized` 改为检查 `management/claude.initialized` 或自身 `target.json`（不再误读 `gemini.initialized` 或共用 SDK）；生命周期事件名统一改为 `claude-start-failed / claude-started / claude-start-timeout / claude-stopped`；新增公网 `issuer` 跨端防冲突检查（`DUPLICATE_PUBLIC_ISSUER`，并在 `LDC-Gemini.ps1` 同步拦截）。
  - `management/LDC-Verify.ps1`：升级后管理探测补齐 `claude.state == 'stopped'` 校验。
  - `scripts/Update-LDC-GUI.ps1`：补齐 `management/claude.initialized` 摘要保护与 Claude-only 依赖修复条件；将 `p6` 状态文案由「双端版」更新为「三端版」。
- **P1 修复：OAuth Secret 安全显示与剪贴板清理加固**：
  - `gui/MainWindow.xaml`：Gemini / Claude `Client Secret` 由可选择复制的只读 `TextBox` 替换为不可选中的 `TextBlock`，防止 `Ctrl+C` 绕过剪贴板保护。
  - `gui/MainWindow.xaml.cs`：关闭窗口时先执行基于剪贴板序列号的安全清理，再停止计时器。
  - `gui/LocalSecretReader.cs`：补齐从安装根到 DPAPI 文件的全部祖先目录重解析点校验、`LocalFree` 前对非托管输出缓冲区显式清零，以及剪贴板占用时的有限重试。
- **P1 修复：Gemini `allowDcr=false` 完整收口**：`transports/gemini/oauth.mjs` 在 `allowDcr=false` 时于 `registerClient()` 入口直接拒绝动态注册，并在 `/.well-known/oauth-authorization-server` 元数据中隐藏 `registration_endpoint`。

## 验收与说明

- 已通过：PowerShell 5.1 AST `34/34`、`v122-package-path.ps1` `7/7`、`dotnet build -c Release` `0` 警告 `0` 错误、`gui-contract --v121` `5/5`、Node 测试 `claude-oauth.test.mjs` `3/3` 与 `oauth.test.mjs` `1/1`、`402/402` 正式包逐文件校验，以及 **`v1.2.0 → v1.2.3` 隔离直升与中断回滚验证**。
- 原计划的共用离线维护核心与图形化 EXE 安装器顺延至 `v1.2.4`，应用内在线升级顺延至 `v1.2.5`。

---

# Local Desktop Commander v1.2.3 — Tri-Client Hotfix & Security Patch (2026-12-23)

This maintenance release addresses real defects confirmed in the independent `v1.2.2` delivery review. The immutable `v1.2.2` tag and release assets remain unchanged.

## Fixes

- **P0 — Include Claude in Start All / Stop All**: `gui/M1GeminiWindow.cs` now dispatches `claude.start` and `claude.stop`, lists every targeted provider (with elevated warnings) in the confirmation dialog, isolates failures per provider so one error never skips stopping the others, and reports partial failures explicitly.
- **P1 — Tri-Client State, Event & Upgrade Consistency**:
  - `management/LDC-Claude.ps1`: checks `management/claude.initialized` or its own `target.json` instead of `gemini.initialized` / shared SDK; renames lifecycle events from `gemini-*` to `claude-*`; guards against configuring identical public `issuer` URLs across Gemini and Claude (`DUPLICATE_PUBLIC_ISSUER`, mirrored in `LDC-Gemini.ps1`).
  - `management/LDC-Verify.ps1`: validates `claude.state == 'stopped'` after upgrade when present.
  - `scripts/Update-LDC-GUI.ps1`: preserves `management/claude.initialized`, triggers remote-MCP dependency repair for Claude-only installs, and updates the `p6` status label to tri-client.
- **P1 — OAuth Secret UI & DPAPI Hardening**:
  - `gui/MainWindow.xaml`: replaces selectable read-only `TextBox` secret fields with non-selectable `TextBlock` inside styled borders so `Ctrl+C` cannot bypass `CopySensitiveText()`.
  - `gui/MainWindow.xaml.cs`: clears unchanged copied secrets via clipboard sequence check on window close before stopping timers.
  - `gui/LocalSecretReader.cs`: checks every ancestor directory from install root to DPAPI file for reparse points, zeroes unmanaged DPAPI output memory before `LocalFree`, and adds bounded retry for transient clipboard locks.
- **P1 — Strict `allowDcr=false` for Gemini**: `transports/gemini/oauth.mjs` rejects `registerClient()` and omits `registration_endpoint` from OAuth metadata when `allowDcr` is `false`.

## Verification & Roadmap Note

- Verified: PowerShell 5.1 AST `34/34`, `v122-package-path.ps1` `7/7`, Release build `0` warnings / `0` errors, `gui-contract --v121` `5/5`, `claude-oauth.test.mjs` `3/3`, `oauth.test.mjs` `1/1`, `402/402` ZIP digest verification, and an isolated **`v1.2.0 → v1.2.3` direct upgrade & rollback drill**.
- The shared offline maintenance helper and EXE installer shift to `v1.2.4`; in-app online upgrades shift to `v1.2.5`.

# Local Desktop Commander v1.2.5 (Stable) — Icon Patch

**Release Date**: 2026-12-26  
**Channel**: ChatGPT + Gemini + Claude Stable (Windows x64)

## 中文说明（Chinese）

### 主要更新（图标补丁 + 3 项体验修复）
- **统一替换为新版凋零风暴像素图标**：将已定稿的 `LDC_WitherStorm_Pixel.ico`（16 / 24 / 32 / 48 / 64 / 128 / 256 七尺寸）与原始透明图像 `LDC_WitherStorm_Pixel.png` 纳入仓库 `assets/icons/`。
- **全面覆盖程序与窗口入口**：统一替换 `LocalDC.Gui.exe` 程序图标、主窗口标题栏与任务栏图标、All-in-One `LocalDC-Setup.exe` 安装器图标及窗口图标。
- **快捷方式图标与 Windows 图标缓存刷新**：新建桌面/开始菜单快捷方式显式绑定 `IconLocation = <安装目录>\GUI\LocalDC.Gui.exe,0`；现有实例升级提交完成后，自动刷新匹配的快捷方式图标并触发 Windows `SHChangeNotify` 刷新图标缓存，减少旧图标残留。
- **调用观测智能归档（`management/LDC-Core.ps1`）**：修复按「固定保留最新 4 个文件」导致频繁启停产生的空会话顶掉历史真实调用的问题。改为优先归档纯启停空会话（仅保留最新 2 个），含工具调用的会话保底保留最新 4 个（7 天内且累计体积 ≤ 4 MiB 时最多保留 12 个），并将首次查询窗口上限放宽至 12 个；存活或状态不明引擎永不归档。
- **检查发行更新网络/代理诊断与重试（`gui/B5VersionState.cs` & `gui/B5Window.cs`）**：启用系统代理与 GZip/Deflate 解压，对瞬态网络错误或超时自动重试 1 次；报错时明确区分 DNS 解析失败、连接拒绝/重置、TLS 握手失败、超时与 GitHub HTTP 频率限制，并提示系统代理检测状态（绝不输出代理凭据）。
- **停止后清理残留启动包装进程（`management/LDC-Core.ps1`）**：停止流程写入短期 `stop-requested.json` 避免包装进程卡在 `Read-Host`，并在确认目标进程退出后兜底回收无业务子进程（仅含空或 `conhost.exe`）的同实例 `LDC.ps1 -Action Launch` 残留包装进程，减少离线升级误报 `INSTALL_RUNNING`。
- **兼容与安全边界不变**：本版不变更任何 MCP 通道协议、权限边界或用户配置；支持常规离线升级事务与回滚。

---

## English Notes

### Highlights (Icon Patch + 3 UX Fixes)
- **Unified Wither Storm Pixel Icon**: Added the finalized `LDC_WitherStorm_Pixel.ico` (7 sizes: 16/24/32/48/64/128/256) and `LDC_WitherStorm_Pixel.png` under `assets/icons/`.
- **Full Coverage**: Applied across `LocalDC.Gui.exe`, the WPF main window/taskbar icon, and the All-in-One `LocalDC-Setup.exe` installer and window icon.
- **Shortcut Icon & Shell Cache Refresh**: Shortcuts explicitly bind `IconLocation = <installDir>\GUI\LocalDC.Gui.exe,0`; post-commit upgrades automatically refresh matching shortcuts and invoke Win32 `SHChangeNotify` to refresh the Windows icon cache.
- **Smart Observability Auto-Archiving (`management/LDC-Core.ps1`)**: Prioritizes archiving exited start/stop-only empty logs (keeping the 2 newest), while always preserving the 4 newest sessions containing tool calls (up to 12 within 7 days and 4 MiB total). Live or unknown engines are never archived.
- **Release Check Diagnostics & Retry (`gui/B5VersionState.cs` & `gui/B5Window.cs`)**: Uses system proxy and GZip/Deflate compression with 1 bounded retry for transient failures; reports clear diagnostics for DNS, refused/reset sockets, TLS handshake, timeout, and GitHub HTTP rate limits without exposing proxy credentials.
- **Stale Launch Wrapper Cleanup (`management/LDC-Core.ps1`)**: Marks intentional stops with a short-lived `stop-requested.json` so wrappers skip `Read-Host`, and safely reaps leftover same-instance `LDC.ps1 -Action Launch` wrappers that have zero non-`conhost.exe` child processes to prevent false `INSTALL_RUNNING` errors during upgrades.
- **Unchanged Compatibility & Security**: No changes to MCP transport protocols, security boundaries, or user configurations. Full transactional upgrade and rollback support are preserved.

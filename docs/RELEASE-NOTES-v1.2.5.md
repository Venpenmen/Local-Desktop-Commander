# Local Desktop Commander v1.2.5 (Stable) — Icon Patch

**Release Date**: 2026-12-26  
**Channel**: ChatGPT + Gemini + Claude Stable (Windows x64)

## 中文说明（Chinese）

### 主要更新（图标补丁 + 3 项体验修复）
- **统一替换为新版凋零风暴像素图标**：将已定稿的 `LDC_WitherStorm_Pixel.ico`（16 / 24 / 32 / 48 / 64 / 128 / 256 七尺寸）与原始透明图像 `LDC_WitherStorm_Pixel.png` 纳入仓库 `assets/icons/`。
- **全面覆盖程序与窗口入口**：统一替换 `LocalDC.Gui.exe` 程序图标、主窗口标题栏与任务栏图标、All-in-One `LocalDC-Setup.exe` 安装器图标及窗口图标。
- **快捷方式图标与 Windows 图标缓存刷新**：新建桌面/开始菜单快捷方式显式绑定 `IconLocation = <安装目录>\GUI\LocalDC.Gui.exe,0`；现有实例升级提交完成后，尝试刷新匹配的快捷方式图标并触发 Windows `SHChangeNotify` 刷新图标缓存，减少旧图标残留。
- **调用观测智能归档与优先查询（`management/LDC-Core.ps1`）**：修复按「固定保留最新 4 个文件」导致频繁启停产生的空会话顶掉历史真实调用的问题。以整个会话为单位（同时识别主日志与 `.1.jsonl` 轮转日志及其合并体积）分级归档：纯启停空会话仅保留最新 2 个，含工具调用会话保底保留最新 4 个（7 天内且累计 ≤ 4 MiB 时最多保留 12 个）；首次查询优先选取存活/未知引擎与含调用会话，确保空会话不挤占历史真实调用名额，并将归档目标目录纳入统一普通路径校验。
- **检查发行更新统一超时、取消与精准重试（`gui/B5VersionState.cs` & `gui/B5Window.cs`）**：启用系统代理与 GZip/Deflate 解压，外层建立覆盖连接、发送、重试等待、响应正文读取与 JSON 解析的统一 18 秒总预算；仅对瞬态网络/5xx 故障在剩余预算充足时自动重试 1 次（排除 TLS 验证失败与 HTTP 403/404/429）；窗口关闭时主动取消查询；按实际尝试次数清晰提示 DNS、连接拒绝/重置、TLS 握手、超时与系统代理状态（绝不输出代理地址或凭据）。
- **停止后按完成证据安全回收残留启动包装进程（`management/LDC-Core.ps1`）**：停止请求按启动 Token 绑定并写入 `stop-requested-<token>.json`，由对应包装进程消费（60 秒过期清理）以避免跳过错误批次或影响立即重启；回收逻辑严格要求存在匹配 Token/PID/创建时间的 `launch-<token>.json` 完成记录、排除有效 `pending.json` 且无非 `conhost.exe` 业务子进程，并在终止前二次复核进程身份。
- **兼容与安全边界不变**：本版不变更任何 MCP 通道协议、权限边界或用户配置；支持常规离线升级事务与回滚。

---

## English Notes

### Highlights (Icon Patch + 3 UX Fixes)
- **Unified Wither Storm Pixel Icon**: Added the finalized `LDC_WitherStorm_Pixel.ico` (7 sizes: 16/24/32/48/64/128/256) and `LDC_WitherStorm_Pixel.png` under `assets/icons/`.
- **Full Coverage**: Applied across `LocalDC.Gui.exe`, the WPF main window/taskbar icon, and the All-in-One `LocalDC-Setup.exe` installer and window icon.
- **Shortcut Icon & Shell Cache Refresh**: Shortcuts explicitly bind `IconLocation = <installDir>\GUI\LocalDC.Gui.exe,0`; post-commit upgrades attempt to refresh matching shortcuts and invoke Win32 `SHChangeNotify` to refresh the Windows icon cache.
- **Smart Observability Auto-Archiving & Query Priority (`management/LDC-Core.ps1`)**: Evaluates each engine session across both the active log and its rotated `.1.jsonl` file (including combined byte size). Exited empty start/stop logs keep the 2 newest files, while sessions with tool calls keep at least the 4 newest (up to 12 within 7 days and 4 MiB total). Initial queries prioritize live/unknown engines and call-bearing sessions so empty sessions never evict historical calls. Archive destinations are verified via `Assert-LdcPlainPath`.
- **Release Check Unified Timeout, Cancellation & Retry (`gui/B5VersionState.cs` & `gui/B5Window.cs`)**: Uses system proxy and GZip/Deflate compression with a unified 18-second total deadline covering connect, send, retry delay, body read, and JSON parse. Performs at most 1 retry for transient network/5xx faults when sufficient budget remains (never retrying TLS failures or HTTP 403/404/429). Cancels in-flight checks on window close and reports accurate attempt counts without exposing proxy URLs or credentials.
- **Evidence-Gated Stale Launch Wrapper Cleanup (`management/LDC-Core.ps1`)**: Binds intentional stop flags per launch token (`stop-requested-<token>.json`) consumed by the matching worker (60s expiry sweep). Cleanup strictly requires a matching `launch-<token>.json` completion record (token/PID/creation-time match), excludes active `pending.json` launches, ensures zero non-`conhost.exe` children, and re-verifies process identity immediately before termination.
- **Unchanged Compatibility & Security**: No changes to MCP transport protocols, security boundaries, or user configurations. Full transactional upgrade and rollback support are preserved.

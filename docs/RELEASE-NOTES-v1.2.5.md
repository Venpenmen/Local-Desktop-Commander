# Local Desktop Commander v1.2.5 (Stable) — Icon Patch

**Release Date**: 2026-12-26  
**Channel**: ChatGPT + Gemini + Claude Stable (Windows x64)

## 中文说明（Chinese）

### 主要更新（仅图标补丁）
- **统一替换为新版凋零风暴像素图标**：将已定稿的 `LDC_WitherStorm_Pixel.ico`（16 / 24 / 32 / 48 / 64 / 128 / 256 七尺寸）与原始透明图像 `LDC_WitherStorm_Pixel.png` 纳入仓库 `assets/icons/`。
- **全面覆盖程序与窗口入口**：统一替换 `LocalDC.Gui.exe` 程序图标、主窗口标题栏与任务栏图标、All-in-One `LocalDC-Setup.exe` 安装器图标及窗口图标。
- **快捷方式图标与 Windows 图标缓存刷新**：新建桌面/开始菜单快捷方式显式绑定 `IconLocation = <安装目录>\GUI\LocalDC.Gui.exe,0`；现有实例升级提交完成后，自动刷新匹配的快捷方式图标并触发 Windows `SHChangeNotify` 刷新图标缓存，减少旧图标残留。
- **零功能与配置改动**：本补丁不变更任何 MCP 通道、运行逻辑、权限边界或用户配置；支持常规升级事务与回滚。

---

## English Notes

### Highlights (Icon Patch Only)
- **Unified Wither Storm Pixel Icon**: Added the finalized `LDC_WitherStorm_Pixel.ico` (7 sizes: 16/24/32/48/64/128/256) and `LDC_WitherStorm_Pixel.png` under `assets/icons/`.
- **Full Coverage**: Applied across `LocalDC.Gui.exe`, the WPF main window/taskbar icon, and the All-in-One `LocalDC-Setup.exe` installer and window icon.
- **Shortcut Icon & Shell Cache Refresh**: Shortcuts explicitly bind `IconLocation = <installDir>\GUI\LocalDC.Gui.exe,0`; post-commit upgrades automatically refresh matching shortcuts and invoke Win32 `SHChangeNotify` to refresh the Windows icon cache.
- **Zero Behavioral Changes**: No changes to MCP transports, runtime logic, security boundaries, or user configurations. Full transactional upgrade and rollback support are preserved.

# Local Desktop Commander v1.1.0 — Discovery Hotfix

> 历史补丁说明：本补丁修复已纳入 v1.1.1 正式发行包。现有 v1.1.1 用户无需单独安装此补丁；本文保留原始 v1.1.0 补丁的适用范围、安装方式和验收记录。

This is a targeted offline hotfix for the official **Windows GUI Stable v1.1.0** release. It does not change the product version.

## What it fixes

When OpenAI hosted / stdio mode does not expose a complete Tunnel tool snapshot, the GUI now queries the same installed MCP engine using a real `initialize` and `tools/list` exchange. It can then show the local engine catalog while explicitly marking remote discovery as unverified. A complete Tunnel snapshot continues to use the existing remote comparison path.

## Download

- `LDC-Hotfix-Discovery-v1.1.0.zip` — patch package and the single updater entrypoint.
- `LDC-Hotfix-Discovery-v1.1.0-SHA256.txt` — SHA-256 for the ZIP itself.
- The ZIP also contains `SHA256SUMS.txt` for its two installed payload files.

## Installation

1. Verify the ZIP against the separately published SHA-256.
2. Close the target Local DC GUI normally. Keep its Tunnel/MCP background services running.
3. Extract the ZIP and run `Update.ps1`.
4. Select the existing v1.1.0 installation root containing `LDC-RELEASE-MANIFEST.json`.
5. Review the preflight summary and type `Y` to confirm.
6. Reopen the GUI after the updater reports success.

Only `GUI/LocalDC.Gui.exe` and `GUI/diagnostics/mcp-inspect.mjs` are replaced. The updater verifies the v1.1.0 baseline, payload hashes and target process state, backs up only replaced files, and attempts rollback if an update fails. It does not stop Tunnel/MCP services or modify credentials, configuration, access roots, engine files, or other instances.

## Validation

- Local discovery regression: 3/3; GUI state contract: 15/15; updater safety and rollback tests: 6/6.
- Formal v1.1.0 installation: both updated file hashes and original backups verified.
- Post-install runtime: all four health endpoints returned HTTP 200; complete remote tool snapshot matched 21/21; a real MCP `read_file` call succeeded.

The GUI state bindings were source-checked; a screenshot-based pixel-level display check was not performed. L4 is an observation of this instance's tool-call audit and does not independently authenticate the official remote client.

**Product version remains v1.1.0.** This patch is not a full software installer.

---

# Local Desktop Commander v1.1.0 — 工具发现热修复

这是面向 **Windows GUI Stable v1.1.0** 的独立离线补丁，不改变软件版本号。

## 修复内容

当 OpenAI hosted / stdio 模式没有提供完整 Tunnel 工具快照时，GUI 会通过同一安装内的 MCP 引擎执行真实的 `initialize` 和 `tools/list`，展示本地引擎工具清单，并明确说明远程发现尚未验证。Tunnel 快照完整时，仍使用原有远程清单比较逻辑。

## 下载文件

- `LDC-Hotfix-Discovery-v1.1.0.zip`：补丁包及唯一更新入口。
- `LDC-Hotfix-Discovery-v1.1.0-SHA256.txt`：补丁 ZIP 的 SHA-256。
- ZIP 内的 `SHA256SUMS.txt`：两个实际安装负载文件的 SHA-256。

## 安装步骤

1. 使用单独发布的 SHA-256 校验 ZIP。
2. 正常关闭目标 Local DC GUI，保持 Tunnel/MCP 后台服务运行。
3. 解压 ZIP 并运行 `Update.ps1`。
4. 选择包含 `LDC-RELEASE-MANIFEST.json` 的 v1.1.0 安装根目录。
5. 检查预检结果，输入 `Y` 确认。
6. 更新成功后重新打开 GUI。

补丁只替换 `GUI/LocalDC.Gui.exe` 与 `GUI/diagnostics/mcp-inspect.mjs`。更新器会核对版本、目标文件和负载哈希，只备份实际替换的文件；失败时尝试回滚。它不会停止 Tunnel/MCP，也不会修改凭据、配置、授权目录、引擎文件或其他实例。

## 验收结果

- 本地发现回归 3/3；GUI 状态契约 15/15；更新器安全与回滚测试 6/6。
- 正式 v1.1.0 安装后，两个目标文件哈希和原始文件备份均核验通过。
- 安装后四个健康端点均 HTTP 200；远程工具快照 21/21；真实 MCP `read_file` 调用成功。

GUI 状态绑定已通过源码核对，但本次未进行截图像素级验收。L4 只记录当前实例观察到的工具调用，不能独立认证具体远程客户端身份。

**软件版本仍为 v1.1.0。该补丁不是完整安装包。**

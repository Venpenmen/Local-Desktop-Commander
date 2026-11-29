# Local Desktop Commander v1.0.1 — 维护候选发行

此版本针对原始 v1.0.0，提供文件权限双模式、启动隔离修复和完整的新用户/老用户部署入口。当前按 **预发布版本（Prerelease）** 提供下载，正式版 v1.0.0 仍保留。

## 首次安装
下载 `LDC-v1.0.1-Windows-x64.zip`、`SHA256SUMS.txt`，校验哈希并解压。双击 `Setup-LDC.cmd`，按 [中文零基础教程](../README.zh-CN.md) 完成 Node.js、OpenAI Secure MCP Tunnel、Runtime Key、ChatGPT 私人插件及首次工具调用。

## 原有 v1.0.0 升级
同时下载 **`Upgrade-LDC.cmd`** 和 **`LDC-v1.0.0-to-v1.0.1-patch.zip`** 到原 LDC 安装目录，直接在 Windows 双击 CMD。升级过程核对固定 SHA256、备份、保护其他实例，并在失败时尝试回滚。支持原始 v1.0.0 和已手工安装 ACCESS/ISOLATION 热修复的 v1.0.0。不适用于 M7/GUI 工作树及其他版本。

## 本次修复
- Restricted / Full 文件权限模式、盘符根访问、路径和安装文件保护。
- 旧版 TUI 权限配置与状态显示。
- 安装目录级启动互斥，避免误拦其他 Local DC 实例。
- 隧道客户端标准输出与标准错误日志捕获。
- 中英文完整 README、新用户首次配置入口、临时离线升级/回滚工具。

## 已完成的本地验收
- TypeScript 构建、PowerShell 解析、权限矩阵 Restricted/Full × Files/Terminal 4/4。
- 旧 MCP 冒烟 10/10，包括真实本地开发代理和文件/终端工具。
- 独立原始 v1.0.0、热补丁 v1.0.0 升级，重复运行识别、注入故障回滚、损坏补丁拒绝。
- **实际 Upgrade-LDC.cmd** 入口升级成功，SHA256 固定核对有效。
- **真实新 ZIP** 解压、锁定生产依赖安装（npm.cmd ci）、首次配置测试通过。
- 发布文件 ZIP/补丁/CMD SHA256 校验，排除本地 profile、授权目录和运行凭据。
- 验收期间已运行的正式实例与 Free 测试实例未被升级或停止。

## 尚待独立验收
- v1.0.1 新发行实例在真实 ChatGPT 托管 Secure MCP Tunnel 中的 L5 调用及生产维护切换。
- 第三方零基础用户在本人账户上从云端 Tunnel 创建到插件真实调用的完整人工验收。
- 真实运行中实例的升级后自动恢复与故障回滚（已完成受控离线夹具的失败恢复验证）。

## 版本策略
本轮不引入 GUI/B5 在线升级功能。GUI 正式发行时将提供另一次旧架构迁移，此后以 GUI/B5 为日常版本管理主入口。main/v1.0.0 不受本候选版本影响。

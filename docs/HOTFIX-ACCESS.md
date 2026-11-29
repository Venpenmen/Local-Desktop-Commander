# HOTFIX-ACCESS：v1.0.0 权限双模式移植候选

- 基线：v1.0.0 / b0c32c51a67d0bc94a2588c1dd61e72a052b73a3。
- 来源：公共权限实现 e2addd05387323b19eb4c97ddf0af125717accc0。
- 独立工作树：LocalDC-HOTFIX-ACCESS，分支 hotfix/access-v1。
- 范围：文件工具 Restricted / Full 双模式、盘符根授权、安装文件保护、旧版 TUI 菜单 6 和权限状态。
- 不引入 M7 GUI、Gemini 或 B5 版本生命周期功能。

## 配置与兼容性

缺少 `engine/access-mode.txt` 时默认 Restricted。配置文件只允许 `restricted` 或 `full`。原有 `engine/allowed-root.txt` 保留，切回 Restricted 仍沿用原目录。菜单 6 提供 Restricted、Full 和修改受限根；修改权限前必须停止所属实例，显式确认后保存，下次启动生效。终端模式本身仍拥有 Windows 用户权限。

Full 仅支持受 Windows ACL 约束的本地盘符，不包含 UNC、映射网络盘、设备路径或特殊流路径。MCP 文件工具不得通过写安装目录配置文件提升自身权限。

## 独立候选验收（2026-11-29）

- 权限矩阵：Restricted/Full × 14/21 四组合 PASS；盘符根与跨盘符读、跨盘符移动、Junction、拒绝写安装文件、非法模式拒绝均通过。证据：`test-runtime/access-matrix.json`。
- 旧版控制台：默认 Restricted、菜单6切 Full 和切回、根目录设置为盘符根、非法模式拒绝、运行时拒绝变更，PASS。
- MCP 冒烟：10/10 PASS，本地代理发现 21/21；证据：`logs/p6-smoke-result.json`。
- PowerShell 5.1 解析及实际 dot-source、Node 语法和 Git diff 检查通过。
- 上游源码直接取已验收 M7 实现。真实 ChatGPT 托管远程调用及正式部署未执行。

## 部署边界

正式目录 `LocalDC` 未改动、未重启、未停止。GUI、Gemini、B5 与 develop 未修改。候选可用于下一个独立维护窗口；部署时应先保留安装及凭据备份，再执行原服务停机、文件切换与真实 ChatGPT 复验。不要把候选误认为已经在正式实例生效。

## v1.0.1 移植结项注记（2026-11-29）

以上为最初从 v1.0.0 派生的独立候选验收记录，历史段落中“未部署”仅描述候选形成时的状态。随后本机正式 v1.0.0 实例经授权安装 HOTFIX-ACCESS / HOTFIX-ISOLATION，ChatGPT MCP 原生文件工具实际读取 C 盘根目录通过。v1.0.1 维护分支已纳入权限补丁及按安装路径派生的隔离互斥，另保留旧实例真实生产切换、远程客户端新发行版 L5 与第三方零基础独立安装作为发行验证项。公共 M7 GUI/Gemini 分支不因此自动合并该维护分支。

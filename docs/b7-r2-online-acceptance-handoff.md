# B7.7-R2 联网验收准备与用户操作指南

> 历史候选验收计划：本文中的 RC ZIP、待执行步骤和“不是 Stable”描述均属于 B7.7-R2 当时的候选阶段。后续 B7.8 验收已完成，v1.1.1 已正式发布；本文仅用于追溯旧候选验收过程，不应作为当前安装包或待办清单。

当前离线候选：`dist/LocalDC-B7-R2-FINAL-Windows-x64-1db71e9.zip`；SHA256 `82558337FA4181B06BEE11422AE4271488A312886D060CE85FCE590EC2E50DEE`；来源提交 `1db71e9d260464c636cb32b65c80466ced717c63`。**这不是 Stable 版本；不得用于正式替换。**

## 一、开始前

- 使用独立的 RC 测试目录和独立 OpenAI Tunnel ID，与已在运行的正式 Local DC、Free Test、Gemini 实例彻底隔离。
- 创建测试 Tunnel 前先核对 OpenAI 平台当时实际的创建入口和权限；不要假定旧文档描述的界面仍一致。
- 准备专用授权工作区目录，先从 `Restricted / Files` 开始；不要指向正式工作区。
- Runtime Key 仅通过 GUI 的 **Runtime Settings → Credentials** 安全隐藏输入入口设置，由本机当前 Windows 用户 DPAPI 保存。**不要**把 Runtime Key 发送到 ChatGPT、命令行、版本库或配置文档，也不要复用正式实例密钥。
- 当前已经验证的合成 Tunnel ID 只属于隔离测试夹具，**不能用于真实联网**；应重新从原 ZIP 解压新的、未配置的测试部署目录，运行 `Setup-LDC-GUI.cmd`，填写用户创建的专用 Tunnel ID、授权目录、默认模式，再在 GUI 设置 Runtime Key。
- 最终冻结候选 ZIP manifest 已实际验证 `sourceTreeDirty=false`；历史旧候选的 `sourceTreeDirty=true` 问题已通过无损归档并从干净工作树重新打包解决。逐文件比对新旧包只有 `B7-RC-MANIFEST.json` 不同，349 个其他文件哈希完全一致，旧包保留供追溯。

## 二、在线 T09 / T10 / T12

1. 确认正式 Local DC 正常运行，记录其实际进程路径、实例键、隧道归属；不停止它。
2. 仅操作独立 RC 测试实例，GUI 配置专用 Runtime Key，检查 HTTPS/控制面、服务 ready 与错误日志；不要用健康检查替代真实工具调用。
3. T09：在 RC 托管服务运行时重复启动 GUI，检查实际 running 状态及工具模式、GUI 不重复、Tunnel 不重复。
4. T10：关闭 RC GUI，确认独立 RC Tunnel、MCP 服务仍在运行且身份未变；重开 GUI 后检查实际状态一致。
5. T12：RC 与正式实例同时在线，核查两个 Tunnel ID、安装路径、PID/启动时间、配置与 DPAPI 存储、端口/锁/操作作用域隔离；禁止借 RC 测试停止正式插件服务。

## 三、ChatGPT 官方客户端 L5

必须在官方 ChatGPT 客户端中安装/连接 **独立的 RC MCP 插件实例**，通过真实远程调用记录四种组合的发现数量、调用结果、权限边界和进程退出：

| 模式 | 预期工具数 | 最低真实验收 |
| --- | --- | --- |
| Restricted / Files | 14 | tools/list、授权目录内读取写入、根外拒绝 |
| Restricted / Terminal | 21 | 14+7 工具发现、PowerShell/进程工具执行与退出、根外文件工具拒绝 |
| Full / Files | 14 | 根外授权功能实际读写、无终端工具 |
| Full / Terminal | 21 | 根外文件读写、终端执行、退出回传 |

每次切换需确保 GUI/CLI 实际状态、控制面、客户端发现与调用结果一致；保存去标识化的请求/响应及本地审计关联证据。若出现连接器要求用户自行确认/安装，则先由用户完成，不绕过权限。严禁将本地 CLI/SDK 探针误报为官方客户端 L5。

## 四、收尾

- 用户另行批准前，不发布 GitHub Release、不切换正式生产实例、不推送 Stable 标签。
- 完成 T09/T10/T12 和四模式后再更新 T01–T12 矩阵，检查最终 ZIP、SHA256SUMS、manifest、license、隐私扫描、文档、回滚及来源。
- 关闭独立测试实例前先保存验证证据，绝不从当前承载插件的正式实例执行 stop。

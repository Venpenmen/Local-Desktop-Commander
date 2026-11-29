# v1.0.1 故障排查

从零安装：参见 [README.zh-CN.md](../README.zh-CN.md) 的「常见问题与排查」。

- **找不到 Node.js 或 npm**：安装 Node.js，重新打开终端；使用 `npm.cmd` 绕过 npm.ps1 执行策略限制，不需要修改全局策略。
- **误下载源码 ZIP**：真正的 Windows Release 包必须包含 `transports/openai/bin/tunnel-client.exe`、编译引擎和 `Setup-LDC.cmd`。
- **HTTPS 预检失败**：先检查自己的代理是否运行，再通过管理菜单11填写真实的 HTTP 代理；菜单14用于连接诊断。
- **HTTP 401**：在未带凭据的 HTTPS 连通性预检中，可表示 API 可达；正式隧道鉴权仍需单独成功。
- **隧道退出码1**：查看菜单8及 `engine/runtime/tunnel.log`、`engine/runtime/tunnel-stderr.log`、`engine/runtime/tunnel-stdout.log`。区分本地启动参数、密钥/组织权限、Workspace/Tunnel ID、代理与网络。不会仅凭退出码断定是 Free 账户权限限制。
- **多实例互相阻塞**：v1.0.1 互斥按规范化安装根目录计算；同一个目录只能运行所属实例，其他目录使用独立锁。不要因为看到其他 LDC 进程就杀进程。
- **插件“已安装”但不可调用**：分别检查本机 healthy/ready、OpenAI Tunnel 鉴权与 Workspace、ChatGPT MCP 发现、实际 read_file 工具调用。
- **越界拒绝**：Restricted 只允许文件工具访问授权目录；Full 可在支持的本地盘符访问，但不支持 UNC/映射网络盘，且仍受 Windows ACL 限制。终端模式不是文件授权的 OS 沙箱。
- **升级脚本报错**：保留输出、升级前备份 `upgrade-backups` 以及原配置。若报 `UPGRADE_ROLLED_BACK`，表示文件恢复已通过校验；若报 `RECOVERY_FAILED`，勿继续反复覆盖，应核对日志和备份。

`Setup-LDC.cmd` 不会自动创建 OpenAI 云端 Tunnel、Runtime Key 或 ChatGPT 插件；这些步骤由用户在自己的账户中完成。

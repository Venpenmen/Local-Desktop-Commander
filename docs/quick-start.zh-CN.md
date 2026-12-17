# LDC 快速入门（Windows v1.2.1）

> 此开发版仅供隔离验收。请核对验收记录中的提交号与 ZIP 摘要。下文的 Latest 链接指向公开稳定版，不能用于取得本验收包。

[English](quick-start.md) · [返回首页](../README.zh-CN.md)

LDC 在电脑上运行，执行 MCP 客户端发出的工具调用。安装软件只是第一步，还需要在对应平台完成连接配置。

## 1. 准备客户端

- ChatGPT：先按 [ChatGPT 接入指南](setup-chatgpt.zh-CN.md) 前两节取得 Tunnel ID 和 Runtime Key。
- Gemini：确认 [自定义应用资格](https://support.google.com/gemini/answer/17209137)，阅读 [Gemini 接入](setup-gemini.zh-CN.md)。选择 Cloudflare Named 时，先准备 [域名与 DNS](setup-domain.zh-CN.md)。
- Setup 选 1 仅 ChatGPT、2 仅 Gemini、3 双端。仅 Gemini 无需 OpenAI Tunnel ID。重新运行 Setup 可增配另一端。

## 2. 下载与安装

1. 从 [Node.js 官方下载页](https://nodejs.org/en/download/) 安装 Windows x64 的受支持 LTS（至少 20）。重新打开 PowerShell，检查 `node --version` 和 `npm.cmd --version`。
2. 从 [GitHub Releases](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest) 下载同版 Windows x64 ZIP 与 SHA256SUMS.txt，不要选择 Source code ZIP。
3. 在下载目录打开 PowerShell，计算哈希（以下以 v1.2.1 为例）：

```powershell
Get-FileHash -LiteralPath ".\LDC-v1.2.1-Windows-x64.zip" -Algorithm SHA256
```

与官方发行校验文件中的摘要核对，必须一致。若不一致，重新下载，不运行包内程序。

4. 解压到普通目录，例如 `D:\LocalDC`，避开 Git 工作区和 Junction。创建一个已存在的测试工作区，例如 `D:\LDC-Workspace`。
5. 双击 Setup-LDC-GUI.cmd，按所选端安装依赖。选择 ChatGPT 时再填写授权目录和 Tunnel ID，默认 Files。

## 3. 选择权限并连接

| 设置 | 选项 | 含义 |
| --- | --- | --- |
| 工具模式 | Files（14） | 文件工具，不提供终端 |
| 工具模式 | Terminal（21） | 增加命令及进程工具 |
| 文件权限 | Restricted | 文件工具限定授权根 |
| 文件权限 | Full | 可跨本机盘符，仍受 Windows ACL 等约束 |

首次推荐 Files + Restricted。Terminal 即使搭配 Restricted，命令也使用当前 Windows 用户权限，并非操作系统沙箱。

打开 GUI 后，按 [ChatGPT](setup-chatgpt.zh-CN.md) 或 [Gemini](setup-gemini.zh-CN.md) 教程配置凭据、启动相应通道。两端的权限根和凭据分别管理。

## 4. 首次调用验收

在授权根内建立空测试子目录。在已关联客户端选择 LDC，发送：

> 请仅在授权工作区的测试子目录中列出文件，新建 ldc-test.txt，写入 Local DC is working，然后读取并返回内容。若文件已存在，请勿覆盖。

核对实际文件、返回内容和 GUI「调用观测」。工具数应与模式一致（14 或 21）；仅本机 ready 不等于远程调用成功。Terminal 模式可另测试 `echo LDC-OK`。

## 5. 日常使用与升级

双击 `Start-LDC-GUI.cmd`。关闭窗口不停止服务；需要停止时使用 GUI。变更权限或工具模式时先停止对应通道，保存并启动，再刷新客户端工具或重新关联。Gemini 可能需要重新授权。

### v1.1.1 升级到 v1.2.1

1. 下载、校验并单独解压新 ZIP。完成正在执行的任务，停止目标通道并关闭 GUI。
2. 从新包根目录运行 `Upgrade-Existing-LDC-GUI.cmd`，填写旧安装路径、原 ZIP 完整路径和可信 SHA-256，确认升级。
3. 更新器检查、备份并替换文件，失败时尝试恢复。保留备份。
4. 在升级后的目标目录运行一次 `Setup-LDC-GUI.cmd`，补齐 Gemini 锁定依赖，再通过 Start 启动。
5. 核对软件版本、原授权根、ChatGPT 凭据状态并实调。Gemini 仍须独立配置。

不要使用 v1.1.1 旧更新器，也不要并行启动两次升级。v1.0.0/v1.0.1 使用新包 `Migrate-LDC-GUI.cmd` 并保留旧目录。兼容离线更新可使用 `Update-LDC-GUI.cmd`；当前 GUI 发行检查不执行整包升级。

详见 [安装迁移指南](b7-installation.md) 和 [故障排查](troubleshooting-user.zh-CN.md)。

## v1.2.1 隔离验收 · 网络自适应

使用标准 Start-LDC-GUI.cmd，打开后启动已配置的通道。ChatGPT 自动模式随内置 p6 Tunnel 启动一个本机中继，无需 Python。优先复验仍属于本端候选的上次成功代理，然后检查 Windows 系统代理、启动环境和本端备用列表。允许回退时最后尝试直连。直连仍可能受 TUN 影响。手动只固定入口，不能固定上游节点。

在网络设置选择“读取 ChatGPT”或“读取 Gemini”，每行填写一个已运行的可信本机 HTTP 地址，例如 localhost:8080，可在空格后添加地区备注。最多六条，备注不验证地理位置。两端分别保存。Gemini 在下次启动应用，Host 代理不代表 Cloudflare 或浏览器出口。更换网络后用“重新检测 ChatGPT 中继”复查。新连接采用已选路径，活动连接不会强制迁移。访问受限时请检查账号及服务资格。

从临时中继迁移前核对旧启动器状态中的端口和所属进程。仅在确认原手动地址为该中继且完成备份后，停止对应实例的 ChatGPT，选择自动并保存，再由标准入口启动。请勿把旧中继自身加入备用列表。其他手动配置原样保留。独立测试勿复用正式 Tunnel 或授权目录。

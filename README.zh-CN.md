# Local Desktop Commander v1.0.1

[English documentation](README.md) · [GitHub Releases](https://github.com/Venpenmen/Local-Desktop-Commander/releases)

LDC 将 Windows 本机文件和终端工具连接到 ChatGPT 等 MCP 客户端。ChatGPT 通过 **OpenAI Secure MCP Tunnel** 访问你电脑上运行的 LDC。本项目基于 Desktop Commander MCP v0.3.4，保留原项目许可及第三方声明。

## 我应该下载什么？

| 用户类型 | 下载文件 | 操作 |
| --- | --- | --- |
| **第一次安装** | `LDC-v1.0.1-Windows-x64.zip` | 解压后双击 `Setup-LDC.cmd` |
| **已经安装 v1.0.0**（原版或已打 ACCESS/ISOLATION 补丁） | `Upgrade-LDC.cmd` 和 `LDC-v1.0.0-to-v1.0.1-patch.zip` | 两个文件放在原安装目录，双击 `Upgrade-LDC.cmd` |
| 已经安装 v1.0.1 | 无需再次升级 | 使用原来的管理入口 |
| 已经安装 M7/GUI 开发版 | 暂不使用上述临时脚本 | 使用该分支自身的版本管理流程 |

**不要下载 GitHub 自动生成的 Source code.zip 作为 Windows 安装包**。源码 ZIP 没有编译好的引擎与 OpenAI 隧道客户端。

## 一、安装前准备

1. Windows 11 x64，普通 Windows 用户账户，PowerShell 5.1（Windows 自带）。
2. 安装 Node.js：[官方下载](https://nodejs.org/en/download)。已验证 Node.js 24.17.0；Node.js 26 曾用于本地安装，但不是本发行版完整验收基线。安装后打开新命令行窗口，可运行 `node -v` 和 `npm.cmd -v`。请使用 `npm.cmd`，无需放开全局 PowerShell 执行策略。
3. 可以登录的 ChatGPT 账户，以及 OpenAI Platform 控制台访问权限。账户需实际显示私人插件/自定义 MCP 与 Tunnel 创建入口。原生 Free 账户在 2026-11-29 的独立实测中支持14/21工具，长期额度及所有账户可用性不作承诺。
4. 能够访问 OpenAI Platform 和 npm 依赖下载服务的网络。使用代理的用户请准备当前可用的本机 HTTP 代理地址，例如 `http://127.0.0.1:7897`（仅示例，不代表所有电脑都使用此端口）。

## 二、新用户从下载到部署（完整流程）

### 第1步：下载安装包并检查完整性

1. 打开本仓库的 [Releases](https://github.com/Venpenmen/Local-Desktop-Commander/releases)，选择 **v1.0.1**。
2. 在 Assets 下载 `LDC-v1.0.1-Windows-x64.zip` 与 `SHA256SUMS.txt`。
3. 如需手动验证：在下载目录打开 PowerShell，输入 `Get-FileHash .\LDC-v1.0.1-Windows-x64.zip -Algorithm SHA256`，确认结果与 SHA256SUMS.txt 的对应行一致。
4. 用 Windows“全部解压”解压至自己拥有读写权限的固定目录，例如 `D:\LDC` 或 `C:\Tools\LocalDC`。避免把运行目录放在受 Windows 管控的 `Program Files`。
5. 解压后应看到 `Setup-LDC.cmd`、`LDC管理入口.bat`、`engine`、`management`、`scripts` 和 `transports`。没有这些文件说明下载或解压有误。

### 第2步：在 OpenAI Platform 创建 Secure MCP Tunnel

1. 登录 [OpenAI Platform](https://platform.openai.com/)。
2. 在控制台寻找 **Secure MCP Tunnel** 相关入口，创建一个新的 Tunnel。
3. 记录新建 Tunnel 的 ID（形如 `tunnel_...`），后面会填入本机配置。**Tunnel ID 不是密钥。**
4. 选择自己能够访问的 Workspace，并按实际用途设置可访问范围；本地私人插件场景一般选择匹配的个人工作区。如界面提供 `Global`、网络限制等选项，确认配置不会阻止当前 ChatGPT Workspace 访问；不确定时先查看页面的权限提示。
5. 不需要把 Tunnel 的 ID、Runtime Key 或个人凭据发送给项目维护者。

### 第3步：创建 Runtime Key

在 OpenAI Platform 的密钥/凭据创建入口生成供该隧道运行的密钥。按控制台实际选项，为 Tunnel 授予必要的 **Read / Use** 权限，并确保所属组织、工作区与上一步相符。仅复制到自己本机的配置界面，不要写进 README、GitHub Issue、公开截图或聊天消息。

Runtime Key 用于本地 LDC 建立隧道；Tunnel ID 用于选定隧道；ChatGPT Workspace 是插件所属空间。三者不能互相替代。是否需付费或可否创建，以平台当前账户实际提示为准。

### 第4步：本机首次配置

1. 双击 `Setup-LDC.cmd`。程序检查 `node`、`npm.cmd`、Tunnel 客户端和编译引擎；缺少依赖时运行锁定依赖安装 `npm.cmd ci`。
2. 提示“Authorized directory”（授权目录）时直接回车使用默认 `engine\workspace`，或输入其他已经存在、自己有权限的本地目录绝对路径。
3. 按提示粘贴上一步的 **Tunnel ID**，然后输入 `Y` 确认。
4. 看到 `SETUP_PASS` 后，打开 `LDC管理入口.bat`。
5. 在管理菜单选择 **12**，把 Runtime Key 粘贴到本机的隐藏输入界面；该密钥由当前 Windows 用户的 DPAPI 加密保存。不要把密钥写进 `profile.local.yaml` 或任何公开文件。
6. 如果走 HTTP 代理，在菜单 **11** 输入真实代理地址。如果网络可以直连，则不用额外配置。
7. 菜单 **1** 启动 LDC，随后菜单 **7** 检查健康、就绪和工具发现。启动窗口与运行中的隧道有关，正常使用时应保持 LDC 服务运行。

**安装完成的判断标准：**本机健康就绪是第一层，ChatGPT 插件实际发现工具并调用成功才算全链路部署完成。只看到“预检通过”不等于 Tunnel 已鉴权成功。

### 第5步：在 ChatGPT 安装私人 MCP 插件

1. 在 ChatGPT 的插件/自定义 MCP 管理入口创建自己的插件（具体入口名称随客户端和账户而变化）。
2. 选择平台提供的 **Secure MCP Tunnel** 方式，关联第2步创建的 Tunnel；不要把本机 `127.0.0.1` 地址直接当成公网 MCP URL。
3. 确保插件使用与你创建 Tunnel 相同的 Workspace、符合其访问权限。隧道型插件如提供身份验证选项，应按平台隧道接入要求设置；此前实测使用无额外认证（None）。
4. 保存并安装插件。打开一个新 ChatGPT 会话，明确选择或引用刚创建的插件。
5. **第一次只读测试：**“请使用 Local Desktop Commander 列出当前授权目录的一级文件与文件夹，并报告实际调用的工具名称、结果。”随后在 `engine\workspace` 内新建一个测试文本文件，让插件读取它。
6. 默认文件模式有 **14** 项工具；完整终端模式有 **21** 项工具。应以当前会话实际暴露工具和真实调用返回为准，不以插件已安装的 UI 单独认定成功。

### 第6步：日常使用和模式切换

管理菜单 **1** 启动、**2** 停止、**7** 查看状态、**8** 查看日志、**11** 配置代理、**12** 配置运行密钥。请以实际菜单显示为准。

文件工具权限（菜单 **6**）与工具模式分开：

| 文件权限 | 文件模式：14项 | 终端模式：21项 |
| --- | --- | --- |
| Restricted（默认） | 文件工具仅访问授权目录 | 文件工具仅访问授权目录；终端拥有 Windows 用户权限 |
| Full | 文件工具访问受支持的本地盘符 | 文件工具访问受支持的本地盘符；终端拥有 Windows 用户权限 |

Full 支持本地盘符，仍受 Windows ACL 约束；不支持 UNC、映射网络盘及设备路径。权限切换前停止所属实例，确认后重新启动才能生效。终端的命令执行范围不受文件工具授权目录沙箱限制。

## 三、已有 v1.0.0 用户：临时离线升级

本轮 v1.0.1 使用 **升级脚本 + 本地补丁 ZIP**，不会下载或安装整个 GUI/B5 版本管理框架。

1. 在 [v1.0.1 Release](https://github.com/Venpenmen/Local-Desktop-Commander/releases) 下载 `Upgrade-LDC.cmd` 与 `LDC-v1.0.0-to-v1.0.1-patch.zip`，放入**已部署的 LDC 安装根目录**，即与 `LDC管理入口.bat` 同级的位置。
2. 保存手头的 ChatGPT 工作，确保不是通过该 LDC 插件调用自己进行升级。请直接在 Windows 文件管理器中双击脚本。
3. 脚本先校验固定包摘要，再识别旧版安装；随后备份受影响文件及版本注册表；仅停止所选安装目录所属的隧道，完成更新和校验后恢复原先运行状态。
4. 整个过程保留 Tunnel ID、当前 Windows 用户 DPAPI 加密 Runtime Key、代理、授权目录、权限模式及工具模式；失败时尝试恢复原文件，明确报告回滚结果。
5. 已安装 ACCESS/ISOLATION 热补丁的 v1.0.0 与原始 v1.0.0 都属于本轮验收目标。**M7、GUI 开发分支、非 v1.0.0 版本不支持使用此临时升级脚本。**

临时脚本只服务 v1.0.0 → v1.0.1。待 GUI 正式发行时再进行一次专用迁移；此后优先使用 GUI 已有的 B5 管理接口，不长期维护两套升级系统。

## 四、常见问题与排查

| 现象 | 检查和处理 |
| --- | --- |
| 找不到 `node` 或 `npm` | 安装 Node.js，重新打开命令行。PowerShell 执行策略拦截 `npm.ps1` 时使用 `npm.cmd`。 |
| 下载的 ZIP 没有 `tunnel-client.exe` | 误下载源码 ZIP，重新下载 Releases 中 Windows 安装包。 |
| `npm.cmd ci` 失败 | 检查 npm 网络、DNS、代理和锁定依赖；不要直接删除 package-lock.json。 |
| Tunnel ID 校验失败 | 检查是否复制了 `tunnel_...`，而不是 API Key 或网页 URL。 |
| OpenAI HTTPS 预检失败 | 在菜单11配置真实可用的代理地址；确认代理程序正在运行。 |
| HTTPS 预检成功但隧道退出码1 | 查看菜单8以及 `engine\runtime\tunnel.log`、`tunnel-stderr.log`；核对 Runtime Key、组织、工作区和 Tunnel ID。 |
| 提示“已有隧道运行” | v1.0.1 按安装目录隔离进程，先核对同一安装目录是否已经启动；不要停止其他实例。 |
| 插件提示访问被拒绝 | 确保本机 LDC 在运行，检查 Tunnel 的 Workspace/授权范围及是否匹配插件。 |
| 插件能看到但读不到文件 | 检查 Restricted 授权目录；默认模式不允许访问目录外文件。 |
| 切换 Full 后还是旧权限 | 停止当前实例，菜单6保存新模式，然后重新启动；新会话再次核对。 |
| 升级校验失败 | 保持旧版本，核对脚本与 ZIP 是否来自同一个 v1.0.1 Release。 |
| 升级提示回滚 | 阅读脚本输出及安装目录 `upgrade-backups`，保留备份供恢复。 |

## 五、隐私、许可和验收范围

- Runtime Key 保存在当前 Windows 用户的 DPAPI 存储中，不随程序发行包发布。不要把 `engine/profile.local.yaml`、`engine/allowed-root.txt`、`management/versions.json` 或本地日志上传公开仓库。
- 原生 ChatGPT Free + Instant 已在独立实机环境完成文件/终端调用和 Node.js StudentScore 工程 16/16 测试（2026-11-29）。不代表免费账户拥有永久固定权限或无限额度；降级账户仍待独立验证。
- v1.0.1 主要新增权限双模式、盘符根支持、独立实例启动互斥及启动诊断。GUI、多版本在线下载、Gemini 网页适配器不属于本次正式发行内容。
- [详细安装技术说明](docs/installation.md) · [配置](docs/configuration.md) · [问题排查](docs/troubleshooting.md) · [安全说明](SECURITY.md) · [许可证](LICENSE) · [第三方许可](THIRD_PARTY_NOTICES.md)。

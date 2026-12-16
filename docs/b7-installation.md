# v1.2.1 开发版维护

从新包解压目录运行 Upgrade-Existing-LDC-GUI.cmd，输入已停止的目标目录、原始 ZIP 和独立核验的摘要。保留原安装备份。程序按安装目录协调维护，暂存依赖后再覆盖。失败后保留 upgrade-backups。异常退出请使用相同新包和摘要重跑外部入口，确认恢复，核对原版本及配置后再决定是否重新升级。RECOVERY_REQUIRED 时不要删除日志或强行启动。尚未通过生产验收。

## 历史操作说明（仅适用于旧版本）

# Windows GUI 安装、迁移与日常启动（v1.2.0 双端发行补充）

**v1.2.0 增量：** 双端版本在原 B7 安装流程之外新增 `transports/gemini` 生产模块，安装/升级后须安装其独立 npm 依赖。以下旧流程作为历史兼容说明。

本文适用于 v1.2.0 Windows GUI 稳定版；以下保留历史版本的兼容及验收信息。真实引擎生命周期、GUI 激活和反向回滚已通过隔离验收。B7.7-R2 的官方 ChatGPT 实测覆盖 Restricted/Files、Restricted/Terminal、Full/Terminal；Full/Files 完整矩阵由用户批准 WAIVED（不标记 PASS）。B7.8 独立 GUI RC 的官方 ChatGPT read_file 调用及审计交叉核对已通过，D-ISSUE-01 关闭。v1.1.1 普通 ChatGPT 完整终端模式另已完成 21 项工具的真实调用验收。旧版 RC 历史测试要求与下面的首次使用流程应区分。

## 入口职责

| 主目录入口 | 用途 |
|---|---|
| `Setup-LDC-GUI.cmd` | 新安装及首次初始化 |
| `Migrate-LDC-GUI.cmd` | 从 v1.0.0/v1.0.1 迁移已有配置 |
| `Start-LDC-GUI.cmd` | 日常打开 GUI，避免重复打开同一安装 |
| `Update-LDC-GUI.cmd` | 已安装版本常规软件更新；**v1.1.1 升级 v1.2.0 不适用旧版更新器** |
| `Upgrade-Existing-LDC-GUI.cmd` | **v1.2.0 新包专用**：从已解压的发行包更新既有 v1.1.1 安装，需提供旧安装路径、原 ZIP 及可信 SHA256 |
| `LDC-Manager.cmd` | GUI 故障时的 TUI 维护入口 |

普通用户不需要直接运行 `scripts/` 内的 PowerShell 实现脚本。

## 新用户首次安装

1. 从可信发行渠道取得 ZIP 和独立发布的 SHA-256，校验后解压到普通目录，不要解压到 Git 工作区或 Junction 目录。
2. 安装 Node.js 20 或更新版本。
3. 双击 `Setup-LDC-GUI.cmd`。程序验证发行文件、Node/npm、版本注册表及安装路径；按需执行锁定的生产依赖安装。
4. 首次配置时，Setup 只检查安装目录的直接同级目录，不递归扫描磁盘。如果恰好发现一个完整的 v1.0.0/v1.0.1 安装，会询问是否迁移；选择 Y 后仅在旧实例已停止时迁移，选择其他键则继续全新安装。发现多个旧安装时不会猜测来源，需手动运行 Migrate。全新安装时选择已存在的授权目录、输入已创建的 OpenAI Tunnel ID，并选择默认 Files（14 项）或 Terminal（21 项）工具模式；文件访问权限默认 Restricted，可在 GUI 中按需调整。配置写入前进行完整校验，使用临时文件写入；目标配置已存在或不完整时拒绝覆盖。
5. Setup 随后打开 GUI；重复运行 Setup 不会覆盖现有配置，也不会为同一安装重复打开 GUI。进入“运行设置 → 传输凭据”，通过专用隐藏输入控制台设置 Runtime Key；凭据由当前 Windows 用户的 DPAPI 保护。代理按需在 GUI 设置。
6. 在 GUI 中启动服务，检查本地就绪状态，并通过实际 ChatGPT 工具调用确认托管连接可用。

若首次配置被取消或失败，Setup 会报告未完成状态。重新运行前先检查目标目录；已有配置不会被自动覆盖。配置文件只生成一部分时，程序拒绝继续并要求明确修复，不会静默重置。

## 已安装用户日常启动

双击 `Start-LDC-GUI.cmd`。它检查 GUI、管理后端、版本注册表、Tunnel profile 和授权目录是否存在；若缺少必要配置，会提示重新运行 Setup 或修复，不会自行重置。若同一安装的 GUI 已运行，则不再打开第二个窗口。后台 MCP 服务由 GUI 管理，关闭 GUI 不会自动停止服务。

## 从 v1.0.0/v1.0.1 迁移

1. 将 v1.2.0 完整正式包解压到独立目录。
2. 通过旧版自己的管理入口停止旧实例；迁移脚本会按旧版 tunnel-client.exe 路径核对运行状态，不会停止其他实例。
3. 双击 `Migrate-LDC-GUI.cmd`，按提示输入旧版安装目录。也可以把旧版目录作为参数传入。迁移入口会先初始化新版空版本注册表和工作目录，并按需安装锁定生产依赖；无需先运行 Setup，也不会要求重新输入 Tunnel ID。
4. 迁移检查旧注册表、Tunnel profile、Tunnel 客户端可执行文件、授权目录、权限模式和目标目录状态；要求旧 profile 中恰有一个格式有效的 Tunnel ID，并拒绝迁移仍在运行的旧实例。验证 DPAPI 加密凭据可由当前 Windows 用户解密后，复制加密凭据到新版独立实例存储。代理配置存在且格式有效时一并迁移。
5. 成功后调用新版 `Start-LDC-GUI.cmd` 完成统一预检并打开 GUI。核对凭据状态和连接，执行实际 ChatGPT 工具调用。
6. 旧版目录及加密凭据源保持不变。确认新版稳定运行后，用户再自行决定何时退役旧版。

若 DPAPI 无法解密，迁移仍会保留其余有效配置并明确标记 credential=needs-reentry；新版 GUI 打开后，用户通过安全凭据入口重新输入 Runtime Key。旧版加密凭据源不会被修改。迁移不包含正在运行的 MCP 会话。新旧实例不可同时使用同一 Tunnel ID/Runtime Key 组合。

## 故障维护

- GUI 无法打开：使用 `LDC-Manager.cmd` 查看实例状态和诊断。
- 配置不完整：重新运行 Setup；若发现部分配置，先备份并按诊断提示修复，禁止直接删除未知配置文件。
- 迁移失败：保留新旧目录和日志，先解决原因再重试；旧版源配置不会被迁移脚本删除。
- Runtime Key 丢失或 DPAPI 不可解密：在 GUI 的凭据入口重新输入，不要编辑 DPAPI 文件。

## 离线整包更新

软件更新与 GUI 内部引擎版本激活是两种操作。正式 v1.1.0 发行包新增 `Update-LDC-GUI.cmd`：在已停止且关闭 GUI 的已安装目录双击，输入从 GitHub Release 下载的完整 ZIP 路径与独立可信 SHA256；更新器继续执行原校验、备份、失败回滚机制，不需要在命令行手写 PowerShell 参数。关闭目标安装的 GUI，并停止该安装对应服务后，使用 `scripts/Update-LDC-GUI.ps1`，传入 `-Target`、`-PackageZip`、`-ExpectedSha256`。对于 v1.1.1→v1.2.0，必须使用下节新包入口。更新器拒绝哈希不符、危险 ZIP 路径、符号链接、Git 工作区及正在运行的目标实例；覆盖前备份文件，失败时回滚。保留备份直至更新后的本地和远程验收完成。


## v1.2.0 从 v1.1.1 升级的新增步骤

1. 获取正式发行 ZIP 和可信 SHA256，先停止**目标安装**的 ChatGPT/Gemini 引擎及 GUI；**解压新发行 ZIP，从新包根目录运行 `Upgrade-Existing-LDC-GUI.cmd`**，输入旧安装路径、原 ZIP 路径与可信 SHA256。v1.1.1 自带的旧 `Update-LDC-GUI.cmd` 会因 Gemini 新增文件而拒绝本次升级，不得用旧更新器尝试覆盖。新入口复用新包内的受控更新器，并检查目标路径对应的 Gemini Host `node.exe`，运行中拒绝覆盖。
2. 发行包增加 Gemini `.mjs` 运行模块、`package.json`、`package-lock.json` 和 `manifest.json`；不打包 `transports/gemini/node_modules`、`management/runtime`、`engine/runtime` 或 DPAPI/OAuth 用户数据。升级只替换登记的公开文件，备份并支持失败恢复。
3. **首次升级后重新运行一次 `Setup-LDC-GUI.cmd`**，此操作在保留现有 ChatGPT 配置、授权根、Tunnel 与 DPAPI 凭据的同时，根据 Gemini 锁定依赖清单安装缺少的 npm 生产模块。缺依赖时 Start 明确拒绝而不启动半完整 GUI。npm 下载并非 ZIP 离线内置；无网络环境须提前准备可信 npm 缓存。
4. 完成 Setup 后通过 Start 打开 GUI，分别验证 ChatGPT/Gemini 的配置状态、Files/Terminal 真实工具和调用观测。Gemini OAuth 及公网隧道凭据独立输入/授权，绝不自动复制 ChatGPT 凭据。
5. R5 单独完成完整 ZIP 首次安装、v1.1.1→v1.2.0 隔离升级、失败注入回滚与双端真实客户端冒烟；R6 独立审批正式安装替换。正式运行中的 v1.1.1 不作为测试靶标。

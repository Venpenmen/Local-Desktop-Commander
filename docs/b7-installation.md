# v1.1.1 Windows GUI 安装、迁移与日常启动

本文适用于 v1.1.1 Windows GUI 稳定版。真实引擎生命周期、GUI 激活和反向回滚已通过隔离验收。B7.7-R2 的官方 ChatGPT 实测覆盖 Restricted/Files、Restricted/Terminal、Full/Terminal；Full/Files 完整矩阵由用户批准 WAIVED（不标记 PASS）。B7.8 独立 GUI RC 的官方 ChatGPT read_file 调用及审计交叉核对已通过，D-ISSUE-01 关闭。v1.1.1 普通 ChatGPT 完整终端模式另已完成 21 项工具的真实调用验收。旧版 RC 历史测试要求与下面的首次使用流程应区分。

## 入口职责

| 主目录入口 | 用途 |
|---|---|
| `Setup-LDC-GUI.cmd` | 新安装及首次初始化 |
| `Migrate-LDC-GUI.cmd` | 从 v1.0.0/v1.0.1 迁移已有配置 |
| `Start-LDC-GUI.cmd` | 日常打开 GUI，避免重复打开同一安装 |
| `Update-LDC-GUI.cmd` | 停止当前安装后，校验可信 ZIP 并离线更新软件 |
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

1. 将 v1.1.1 完整正式包解压到独立目录。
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

软件更新与 GUI 内部引擎版本激活是两种操作。v1.1.1 正式发行包提供 `Update-LDC-GUI.cmd`：在已停止且关闭 GUI 的已安装目录双击，输入从 GitHub Release 下载的完整 ZIP 路径与独立可信 SHA256；更新器继续执行原校验、备份、失败回滚机制，不需要在命令行手写 PowerShell 参数。从 v1.1.0、Discovery Hotfix 或已有本地 HTTPS 修复版本升级到 v1.1.1 时，关闭目标 GUI 并停止该安装对应的 Tunnel，在目标安装目录双击 `Update-LDC-GUI.cmd`，按提示选择完整 ZIP 并输入从发行方独立取得的可信 SHA-256。需要脚本化调用时，可使用 `scripts/Update-LDC-GUI.ps1` 并传入 `-Target`、`-PackageZip`、`-ExpectedSha256`。更新器拒绝哈希不符、危险 ZIP 路径、符号链接、Git 工作区及正在运行的目标实例；覆盖前备份文件，失败时回滚。更新器保留原有 Runtime Key、Tunnel 和运行配置，并处理 p6 标签更新。保留备份直至更新后的本地和远程验收完成。

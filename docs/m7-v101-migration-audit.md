# M7 与 v1.0.1 临时升级机制兼容审查（2026-11-29）

> 历史兼容性审查：本文记录 v1.0.1 过渡期的升级器比较和迁移设计，不是当前 v1.1.1 更新操作说明。当前 GUI 安装、迁移和软件升级流程以 [b7-installation.md](b7-installation.md) 为准。

## 核对来源
- 维护预发行：release/v1.0.1 @331aca5，`scripts/Upgrade-LDC.ps1`、`FirstRun-LDC.ps1`、`Build-v101-Assets.ps1`；主线独立验收 LocalDC-Archive/Releases/v1.0.1-final-candidate/ACCEPTANCE.md。
- M7 集成起点：develop @71b95a0；单请求 PowerShell JSON 管理、每工作区实例密钥、B5 `version.install/verify/activate/remove`。

## 已验证可复用部分
- 外部升级器模式：预先校验可信 ZIP SHA256、逐文件清单 SHA256、拒绝路径穿越/重解析、独立 staging 和 backup、文件替换后语法校验、故障逐文件恢复与恢复结果码。
- 首装前检查 Node、锁定依赖、发行隧道二进制和目标工作区；配置由用户本人输入，运行密钥仅通过现有 DPAPI 入口保存。
- v1.0.1 启动锁与进程归属修复已按 M7 实际结构定向移植；没有复制旧 manager 及全局凭据存储。

## 严格不兼容
- 旧 `Upgrade-LDC.ps1` 明确拒绝 .git 工作树，只接受标签含 v1.0.0 的单 P6 `versions.json` 和单部署目录；不支持 M7 的多实例/配置 revision/B5 管理版本。
- 旧 FirstRun 直接生成 v1.0.1 Profile、按旧安装目录管理 Runtime Key，与 M7 按实例键隔离的配置和凭据不同。
- 旧完整升级脚本会改写 `management/LDC.ps1`、`versions.json` 与其他旧管理器文件，直接用于 M7 会破坏共享 v1 JSON CLI 及 B5 生命周期。
- B5 管理引擎版本不可替代整套 LDC 的 GUI、PowerShell 管理器、适配模块和安装器自身更新。

## B7 阶段的新用户与旧用户路径
1. 新用户使用经发布清单验真的完整 M7/GUI 包，进行依赖、实例、Tunnel、凭据和授权根配置；首次启动须实际调用 MCP。
2. 现有 v1.0.0/v1.0.1 用户使用版本专属 **外部迁移升级器**：先识别真实来源/运行进程，备份数据和权限，迁移为 M7 实例配置；旧文件保留到真实 ChatGPT L5 成功后再决定是否清理。
3. M7 已有用户升级 GUI/管理器时，应由独立外部升级器验证完整软件包/备份/迁移/受控关闭/重启；B5 `version.activate` 继续仅管理已登记引擎版本的受控切换。
4. 正式实例的运行中升级与故障回滚需要单独维护窗口和用户授权。本阶段不执行、也不把此前 v1.0.1 离线夹具通过冒充为 M7 迁移验收。

## 跨平台定位
Gemini Beta 已完成的独立模块可作为 `transports/gemini` 打包模块，仍从独立控制台管理 OAuth、Named Tunnel 和增权授权。公共 `extensions` 仅返回只读 metadata (`executable=false`)；要将真正的 Gemini 启停集成到单请求 v1 管理协议，必须先实现可验收的长期进程所有权/受控 IPC，不能把会随 stdin EOF 退出的 `cli.mjs` 当成公共单请求服务。

# 更新记录

## Unreleased — M7

- Gemini C5-L5 官网 Restricted/Files（14工具）读写与越界拒绝、Restricted/Terminal（21工具）PowerShell 实际执行及服务端审计核验；权限变更后旧对话工具消失、重新关联并新建对话恢复。正式测试实例 Full/Files、Full/Terminal 本地运行及公网元数据检查通过，官网 Full 两模式尚未复验。最终回退 Restricted/Files；定向6/6、全量54/54 PASS。曾暴露的本地 OAuth Client Secret 已轮换，保留 Client ID/回调，需用户在 Gemini 官网更新并重新关联。详情见 `transports/gemini/C5-L5-ACCEPTANCE.md`。

- Gemini C5-N8 正式 Cloudflare Named Tunnel 经真实公网 OAuth PKCE、14 工具发现、隔离文件读取、撤销、连接器异常恢复与 OAuth 刷新持久化验收；修复 Windows signalCode 退出误判和回环反向代理限流警告。官方 Gemini 网页 L5 仍待用户实际授权验收。

- Gemini 独立支线新增 C5-N Cloudflare Named Tunnel 受管连接器：固定回环 OAuth 端口、签名及哈希校验、DPAPI 凭据、临时文件 ACL、独占及有限恢复、公网元数据拒绝验证；正式专属域名/Tunnel 与 Gemini 网页 L5 验收仍待用户接入。

- M7-INT 公共集成候选：定向采纳 v1.0.1 托管 Tunnel 工作区专属互斥锁、执行文件归属限制与独立 stdout/stderr 记录；保留 M7 管理协议及 B5 生命周期，不执行旧发行分支的整体合并。Gemini 原生 Beta 适配器以已提交的模块源码独立保留，官方网页 Full 模式验收另行记录。

- Windows 盘符根兼容，新增独立的受限和完全文件访问模式，并保留 14/21 项工具。
- B5-CORE 公共候选：新增安全离线版本包注册、固定 manifest 和 SHA-256 完整性复核、非活动版本保护删除、受控升级与失败恢复；local-dev 版本专属 MCP 启动入口与进程身份核验。延续 PowerShell 5.1 JSON stdio v1 及原进程、配置互斥。自动在线下载及正式 OpenAI 跨版本升级尚不在此次候选验收范围。
- 完成统一管理后端：PowerShell 5.1、JSON stdio 管理协议 v1、共享管理核心、TUI/CLI 管理接口、OpenAI 传输适配及扩展清单契约。
- 完成独立运行实例隔离：配置、凭据命名空间、操作锁、进程归属、日志、临时目录、文件根及动态回环端口。
- 管理回归 6/6、原 MCP 回归 10/10；双实例并行工具调用、跨实例拒绝、独立停止及合成 DPAPI 凭据测试已通过。未实施 GUI 页面或 Gemini 网页真实连接。
- 补齐公共开发规范、路线图、交接与独立工作区断点初始化机制。

## v1.0.0 — 正式公开发行（2026-11-27）
- 固定 Desktop Commander MCP v0.3.4 上游及依赖，独立 Windows 源码与部署。
- ChatGPT OpenAI Tunnel、标准 stdio、文件/完整终端 14/21 双模式；代理适配、DPAPI、中文管理入口。
- 新部署真实远程双模式工具测试；固定 TUI 状态面板、后台检测、F5、键盘滚动及流式兼容模式。
- 双语文档、生产依赖锁定安装入口、Windows x64 ZIP 和 SHA256 校验；GitHub 正式 Release 已发布，远程附件重新下载校验一致。
- 原创代码采用 MIT，保留上游及第三方许可。历史工程归档，旧即时回滚链退役；未执行的受控重启、跨部署回滚及部分实体窗口复验不列为通过。

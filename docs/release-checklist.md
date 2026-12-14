# Local DC v1.2.0 正式发行检查清单

正式发行：v1.2.0（2026-12-14，R6.3 CLOSED；生产升级 HOLD）
发行提交：`e7d5298d39f83241a341f4523f91e8fb8392492a`；正式 Tag：`v1.2.0`。
正式 ZIP：`LDC-v1.2.0-Windows-x64.zip`，383 文件，72,252,372 字节。
正式 SHA-256：`F621681E82FBD026D7F35C934BBE57A67CA47D3E0F556CD6F9A3788C7D0F2461`。
[GitHub Release](https://github.com/Venpenmen/Local-Desktop-Commander/releases/tag/v1.2.0) 已公开为 Latest Stable；ZIP、SHA256SUMS 与逐文件清单均已远端实际下载并复核哈希。

历史候选：RC3 rev3（2026-12-14，隔离工程验收通过）
RC3 rev3 ZIP：`dist/RC3/rev3/LDC-v1.2.0-Windows-x64.zip`
RC3 rev3 SHA-256：`2D52E0001D2BAF34C4EFFAB06B8DAF4BE6D2B7C63D4A29E5420B3C6D36FC1B96`
逐文件清单：`dist/RC3/rev3/RC3-rev3-FILES.sha256`（383 项）
历史 RC3 rev2 ZIP：`dist/RC3/rev2/LDC-v1.2.0-Windows-x64.zip`
RC3 rev2 SHA-256：`A6CAB9192DE48AE45EDAE94FAD5948FC8D1F33C4E3CB188B2089E692B966DB10`
发行分支：`release/v1.2.0-prep`
基线提交：`97149dad563abac60e62ed5bc6e74f3b82963807`
RC2 ZIP：`dist/LDC-v1.2.0-Windows-x64.zip`
RC2 SHA-256：`FC2A2DF7F7E7577384B4DC710A1C3BF26DF794F615920CE1011205E2109B1A01`

## 已通过

- [x] R5：Windows x64 自包含 GUI 与 383 文件发行 ZIP 构建、清单及 SHA 核验。
- [x] R5：隔离全新安装、v1.1.1→RC2 升级、故障注入回滚及 383/383 文件哈希核验。
- [x] R5：ChatGPT/OpenAI 与 Gemini 本地 MCP 14 工具、授权根外拒绝及升级后 GUI 启动。
- [x] R6：M1 GUI 契约 26/26；Gemini 双端隔离端到端 12/12。
- [x] R6：M2 Package B 路径/隐私/执行体重测 9/9 PASS；首次冷启动新文件写入超时作为观察项保留。
- [x] R6：RC2 GUI 人工视觉验收（用户明确确认 PASS）。
- [x] R6.2：测试配置迁移至 RC2 隔离实例；OpenAI 测试 Tunnel/Runtime Key 已迁移并成功启动，本地 healthz/readyz 均为 HTTP 200。
- [x] R6.2：Gemini OAuth 与 Named Tunnel DPAPI 凭据迁移并可由当前 Windows 用户解密；Gemini Host 本地运行，14 工具，Restricted/Files，独立授权目录。

- [x] R6.2 官方双端功能与隔离验收通过（2026-12-14）。ChatGPT 发现 21/21，Gemini Web 发现 14/14。两端均完成连接、本根目录枚举、探针读取、新文件创建和独立回读。磁盘、GUI 调用观测与服务端 trace 已核对。
- [x] 两端使用相对路径读取对方探针均被拒绝，无对方正文返回。保留早期绝对路径失败记录。Gemini 客户端报告一次，服务端记录两次不同请求，均拒绝，原因未定。
- [x] RC3 rev2 Named 在进程级代理环境中通过连续六轮校验。另有间歇失败及恢复记录，此结果仅适用于观测窗口。

- [x] R6.2-P：Gemini 独立代理默认关闭。读写、修改、清除、关闭后重启直连、回环绕过、Node 能力检查和代理失效测试通过。GUI 与 CLI 共用实例配置。GUI 28/28、M1 双端 14/14、代理专项 3/3、Gemini 关联 17/17。
- [x] RC3 rev3：标准启动入口及 GUI 冷启动通过，配置恢复，Named 公网连续六轮通过。继承 rev2 官方双端功能证据，未重复官方授权。
- [x] 最终候选构建通过，383/383 文件已比对，版本、双端清单、许可、SHA-256 和运行数据排除核验通过。manifest 记录基线和 sourceTreeDirty=true。

## 正式发行门禁（R6.3 已授权）

- [x] R6.3-B：预期修改提交并合入 develop/main；基于干净发行提交重新发布 GUI 与构建 stable ZIP，manifest sourceTreeDirty=false，383/383 文件及来源核验通过；定向升级入口 8/8、隔离更新器 11/11、两个稳定构建保护门禁通过。
- [x] 正式 Tag、GitHub Release、公开资产及实际下载哈希已核对，历史版本保留。
- [x] 用户已明确授权 Git 合并、正式 Tag 与 GitHub Release；实际发行结果以远端资产复核为准。
- [ ] 用户另行明确授权正式 v1.1.1 环境升级；完成备份、回滚演练边界确认及生产验收。

## 发行边界

- 根目录 `LICENSE` 已明确授予 Local DC 原创代码 MIT 许可；`THIRD_PARTY_NOTICES.md` 已按该事实修正。发行包必须包含修正后的声明。
- 正式 v1.1.1 GUI/Tunnel 保持运行且未修改。
- 不得将历史 L5 真机证据、RC2 本地 MCP 测试或本地 health/ready 状态冒称为本轮官方客户端公网验收。
- R6.3 已授权正式合并、Tag 和 GitHub Release；生产替换仍须单独授权。

当前结论：R5 CLOSED，R6.2 与 R6.2-P 工程验收 PASS。R6.3 CLOSED（正式公开发行与下载验收通过）；正式生产操作 HOLD。

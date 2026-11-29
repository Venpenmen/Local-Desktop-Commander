# v1.0.1 发行核验清单

## 交付与来源
- [ ] 确认独立发行分支从 main/v1.0.0 派生，main/tag 未提前修改
- [ ] 仅导入 HOTFIX-ACCESS 与独立实例互斥/诊断修复，未引入 M7 GUI/Gemini
- [ ] 维护所有上游许可、NOTICE 和第三方声明
- [ ] 公开源码不存在用户凭据、profile.local.yaml、allowed-root.txt、运行日志、DPAPI 文件
- [ ] 正式 ZIP 为原始可信 v1.0.0 发布包叠加已审计 v1.0.1 差异；补丁 ZIP 每项 SHA256 与 manifest 匹配
- [ ] 升级 CMD 固定预期压缩包 SHA256，并在解压/运行前核对

## 技术验证
- [ ] Node 构建、PowerShell 5.1 解析及 Node 语法无错误
- [ ] Restricted / Full × Files / Terminal 四组合全部通过
- [ ] 旧版 MCP 冒烟通过，盘符根与隔离越界行为通过
- [ ] 原始 v1.0.0 独立升级、热补丁 v1.0.0 升级、重复升级通过
- [ ] 故障注入回滚，损坏文件拒绝通过
- [ ] 双实例启动互斥只绑定自身安装路径，旧正式与 Free 实例未被干扰
- [ ] 直接执行 Upgrade-LDC.cmd 全链路成功（而非只测试 PowerShell 内核）
- [ ] 新下载完整包在干净目录安装生产依赖并完成本地引擎验证
- [ ] 实际新用户 ChatGPT Secure MCP Tunnel / 插件 L5 调用，按独立人员实测记录，未测不能标已完成
- [ ] 真正有进程运行时的自动停机、重启失败恢复，在独立可运行实例测试；未测不能标已完成

## GitHub
- [ ] 新版本 README 中英文完整，下载链接及资产名称正确
- [ ] 安装包/补丁 ZIP/升级 CMD/SHA256SUMS.txt 哈希重新计算并一致
- [ ] Git diff --check，逐文件 staged 安全审查
- [ ] Git push 后远程 SHA 与本地一致
- [ ] Release 类型按剩余风险选择 stable / prerelease，未满足真实验收门槛不冒称已正式生产验收
- [ ] 不重写旧 v1.0.0 tag、不强推、不碰既有运行实例
- [ ] 本地 STATE/TASKS 与两条支线同步实际事实（不上传私人断点）

本清单与真实测试记录共同作为发行依据；模拟成功不等于真实 ChatGPT L5、生产切换或零基础第三方独立安装成功。

# Local Desktop Commander v1.1.1 · Windows GUI Stable

Windows 维护版，包含 v1.1.0 Discovery Hotfix。

- HTTPS 预检延长首选代理的连接预算，提供一次有限重试，并显示超时、TLS、连接错误和 HTTP 状态诊断。保留证书校验和无认证 HTTP 401 验收条件。
- GUI 自动重检工具清单，拒绝旧实例或旧状态的探测结果。远程发现恢复后可从本地清单状态更新为远程清单一致。
- 统一 v1.1.1 版本显示，保留已有 p6 配置、隧道与凭据。

## 下载与升级

核对 SHA256SUMS.txt 后解压 Windows x64 ZIP。全新安装运行 Setup-LDC-GUI.cmd。升级原始 v1.1.0、Discovery Hotfix 或已有本地 HTTPS 修复的安装时，关闭目标 GUI 并停止其隧道，用新版 scripts/Update-LDC-GUI.ps1 指定 -Target、-PackageZip 和 -ExpectedSha256。相同 ZIP 支持全新安装和升级。

更新器保留原有 Runtime Key、Tunnel 和运行配置，并备份受影响文件。更新失败时自动恢复。升级完成后需要回滚时，先停止目标实例，按 upgrade-backups 下的 backup-manifest.json 核对并还原原文件，仅清理清单标记为本次新增的文件。

## 已知问题与验收

某些网络仍可能出现 Schannel 握手失败。重试有助于恢复，具体网络成因仍待确认。Tunnel 未提供完整远程快照时，GUI 显示本地工具清单和远程未验证提示。

普通 ChatGPT 完整终端模式已通过真实调用验收，发现 21 项工具。发行使用验收过的原 ZIP，包内构建清单保留 release-candidate 标志。GitHub Release 标记为正式稳定版。

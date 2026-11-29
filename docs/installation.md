# 安装及升级

**从未使用过 LDC？** 请阅读根目录 [README.zh-CN.md](../README.zh-CN.md)，其中完整说明了 Windows/Node.js 准备、GitHub Releases 下载、SHA256 校验、`Setup-LDC.cmd`、OpenAI Secure MCP Tunnel、Runtime Key、代理配置、ChatGPT 私人 MCP 插件和首次真实工具调用。

**已有 v1.0.0？** 从 v1.0.1 Release 同时下载 `Upgrade-LDC.cmd` 与 `LDC-v1.0.0-to-v1.0.1-patch.zip` 到原部署目录，双击 CMD。本次是离线本地升级包，不使用 GitHub API、不引入 GUI/B5，原始版本与已安装 ACCESS/ISOLATION 热补丁的 v1.0.0 都在目标兼容范围。运行中的实例应由 Windows 直接打开升级脚本，禁止通过本实例的 MCP 终端升级自身。

开发者在独立**源码工作区**运行 `scripts/install.ps1`、`scripts/build.ps1`、`scripts/deploy.ps1`；这些是构建/部署工具，不是零基础用户的首次安装入口。

v1.0.1 发行资产由 `scripts/Build-v101-Assets.ps1` 基于可信 v1.0.0 正式发行 ZIP 与本工作区编译输出生成，必须先验收，再签发可信 SHA256 和上传 GitHub。

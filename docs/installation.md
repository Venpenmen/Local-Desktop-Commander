# 安装（Legacy 源码部署）

> 本页保留早期源码构建与部署流程，主要对应 v1.0.0/TUI 工作流。当前 v1.1.1 GUI 正式用户应使用根目录 README 和 [GUI 安装、迁移与日常启动指南](b7-installation.md)。

在独立源码目录运行 scripts/install.ps1 和 scripts/build.ps1，再用 scripts/deploy.ps1 指向空目录。部署只安装生产依赖，允许传入已校验的官方 Tunnel 归档。详见根目录 README。

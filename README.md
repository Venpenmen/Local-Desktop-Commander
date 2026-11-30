# Local Desktop Commander GUI candidate

**English** · [简体中文](README.zh-CN.md)

Local Windows file and terminal tools for MCP clients. This Windows GUI candidate adapts Desktop Commander MCP v0.3.4, uses OpenAI Secure MCP Tunnel for ChatGPT, and retains standard stdio.

## Install and use

1. Verify the downloaded ZIP with the publisher's independently obtained SHA-256, then extract it to a normal directory outside Git worktrees.
2. Install Node.js 20 or newer if it is not already installed.
3. **New installation:** double-click `Setup-LDC-GUI.cmd`. It checks the package and runtime, installs locked production dependencies when needed, initializes the instance, and checks only immediate sibling folders for one unambiguous v1.0.0/v1.0.1 installation. If found, it asks whether to migrate; otherwise it guides you through choosing an authorized directory, entering your own Tunnel ID, and selecting Files or Terminal as the default tool mode (file access defaults to Restricted). The GUI then opens.
4. In GUI → Runtime Settings → Credentials, securely enter the Runtime Key. The key is protected with Windows DPAPI for the current Windows account. Start the service from the GUI.
5. **Everyday use:** double-click `Start-LDC-GUI.cmd`. It checks that setup is complete and avoids opening a duplicate GUI for the same installation. Re-running Setup also preserves existing configuration and avoids a second window.
6. **Upgrade from v1.0.0/v1.0.1:** stop only the old instance, then double-click `Migrate-LDC-GUI.cmd` and enter the old installation directory when prompted. The migration entrypoint prepares the new runtime automatically; you do not need to run Setup first or create another Tunnel ID. The old installation and encrypted credential source are retained. Verify the new installation before retiring the old one.

`LDC-Manager.cmd` opens the PowerShell TUI as a recovery/maintenance alternative. Files under `scripts/` are implementation and diagnostic helpers; ordinary users should use the four entrypoints above.

File mode exposes 14 tools. Terminal mode adds seven tools; commands run as the current Windows user. The file-tool directory restriction does not sandbox terminal commands. Do not share Runtime Keys or place them in command-line arguments, archives, or repositories.

## Developer resources

Build and test helpers are under `scripts/`. See [GUI installation and migration](docs/b7-installation.md), [GUI usage](docs/gui-usage.md), [management API v1](docs/management-api.md), [transport contracts](docs/transport-extensions.md), [security](SECURITY.md), and [third-party notices](THIRD_PARTY_NOTICES.md).

LDC original code is MIT-licensed, copyright 2026 Venpenmen. Upstream and third-party notices are retained.

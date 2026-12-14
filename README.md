# Local Desktop Commander v1.2.0 — Dual-Client Windows GUI Stable

**English** · [简体中文](README.zh-CN.md)

## What is Local Desktop Commander?

Local Desktop Commander (LDC) is a self-hosted Windows MCP runtime that lets compatible AI clients work with files and command-line tools on the Windows machine where LDC is installed. It acts as a local execution bridge: tool operations run on the user's computer under the current Windows account, while MCP transports connect the local runtime to supported clients. LDC is not a cloud file-storage service; the files and processes it operates on remain on the host machine.

- **File and terminal tools:** Files mode provides 14 MCP tools for browsing, reading, writing, and managing files. Terminal mode adds seven command-execution tools, for 21 tools in total. Restricted file access confines file tools to a configured authorized directory; Full file access can reach local drives subject to Windows permissions. Terminal commands always run with the current Windows user's permissions and are not sandboxed by the file-root restriction.
- **Two independently managed AI channels:** v1.2.0 brings ChatGPT through the OpenAI Tunnel and Gemini Web MCP into one Windows GUI. Each channel keeps its own runtime state, authorized root, tool and file-access modes, and connection credentials. Standard MCP stdio remains available.
- **Flexible connectivity:** The OpenAI channel uses its existing tunnel integration. Gemini can use a configured Cloudflare Named, Cloudflare Quick, ngrok, or external HTTPS transport. Gemini also supports an optional per-instance local HTTP proxy for outbound requests.
- **Local operations and diagnostics:** The WPF management GUI and shared management core handle setup, start/stop/restart, configuration, credentials, upgrades, and recovery. The read-only activity view presents redacted tool-call metadata and background execution status across channels; it does not expose file contents, credentials, or hidden model reasoning.

LDC is intended for users who want AI-assisted work against their own Windows environment while retaining control of the local runtime, permissions, and client connections.
Local Windows file and terminal tools for MCP clients. **v1.2.0 is the dual-client stable release**. It integrates ChatGPT over the OpenAI Tunnel, Gemini Web MCP support, and a unified read-only WPF activity timeline. Both channels retain independent configuration and workspace permissions; stdio remains supported.

## Install and use

1. Verify the downloaded ZIP with the publisher's independently obtained SHA-256, then extract it to a normal directory outside Git worktrees.
2. Install Node.js 20 or newer if it is not already installed.
3. **New installation:** double-click `Setup-LDC-GUI.cmd`. It checks the package and runtime, installs locked production dependencies when needed, initializes the instance, and checks only immediate sibling folders for one unambiguous v1.0.0/v1.0.1 installation. If found, it asks whether to migrate; otherwise it guides you through choosing an authorized directory, entering your own Tunnel ID, and selecting Files or Terminal as the default tool mode (file access defaults to Restricted). The GUI then opens.
4. In GUI → Runtime Settings → Credentials, securely enter the Runtime Key. The key is protected with Windows DPAPI for the current Windows account. Start the service from the GUI.
5. **Everyday use:** double-click `Start-LDC-GUI.cmd`. It checks that setup is complete and avoids opening a duplicate GUI for the same installation. Re-running Setup also preserves existing configuration and avoids a second window.
6. **Upgrade from v1.0.0/v1.0.1:** stop only the old instance, then double-click `Migrate-LDC-GUI.cmd` and enter the old installation directory when prompted. The migration entrypoint prepares the new runtime automatically; you do not need to run Setup first or create another Tunnel ID. The old installation and encrypted credential source are retained. Verify the new installation before retiring the old one.

**The software version is 1.2.0**, distinct from the preserved MCP engine registry ID `p6`.

**Upgrading an existing v1.1.1 installation:** Its original `Update-LDC-GUI.cmd` does not accept the new Gemini transport files. Stop both channels and close the target GUI, verify the v1.2.0 release ZIP using the independently published SHA-256, extract the new package, and run **`Upgrade-Existing-LDC-GUI.cmd` from the new package root**. Supply the old installation folder, original ZIP, and trusted hash. The new updater preserves runtime configuration and backups. **Run `Setup-LDC-GUI.cmd` in the upgraded target once** to install Gemini's locked npm production dependencies, then start normally. Software upgrade is separate from B5 managed engine activation.

Configure Gemini's independent authorized root, tool/access modes, OAuth, and selected public tunnel in the GUI; this does not reuse the ChatGPT Runtime Key or grant Gemini access automatically. Gemini's optional local HTTP proxy is saved per instance and loaded on restart. It requires Node.js with `http.setGlobalProxyFromEnv`; update the setting and restart Gemini after a proxy port change. Automatic proxy discovery is not included. The read-only activity page shows a redacted multi-provider timeline or cards, not hidden reasoning. See the [v1.2.0 release notes](docs/RELEASE-NOTES-v1.2.0.md).

`LDC-Manager.cmd` opens the PowerShell TUI as a recovery/maintenance alternative. Files under `scripts/` are implementation and diagnostic helpers; ordinary users should use the five normal entrypoints above; upgrades from v1.1.1 additionally use the new package's `Upgrade-Existing-LDC-GUI.cmd`.

File mode exposes 14 tools. Terminal mode adds seven tools; commands run as the current Windows user. The file-tool directory restriction does not sandbox terminal commands. Do not share Runtime Keys or place them in command-line arguments, archives, or repositories.

## Known limitations

Network conditions can cause transient HTTPS failures. Local health or a local tool catalog is not proof of a successful official-client call. Gemini proxy changes require updating its saved setting and restarting Gemini; automatic discovery and TUN adaptation are planned separately.

## Developer resources

Build and test helpers are under `scripts/`. See [GUI installation and migration](docs/b7-installation.md), [GUI usage](docs/gui-usage.md), [management API v1](docs/management-api.md), [transport contracts](docs/transport-extensions.md), [security](SECURITY.md), and [third-party notices](THIRD_PARTY_NOTICES.md).

LDC original code is MIT-licensed, copyright 2026 Venpenmen. Upstream and third-party notices are retained.

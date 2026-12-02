# Local Desktop Commander v1.1.1 — Windows GUI Stable

**English** · [简体中文](README.zh-CN.md)

Local Windows file and terminal tools for MCP clients. The v1.1.1 Windows GUI Stable maintenance release adapts Desktop Commander MCP v0.3.4, uses OpenAI Secure MCP Tunnel for ChatGPT, and retains standard stdio. It includes the v1.1.0 Discovery Hotfix.

## What's new in v1.1.1

- Extends the HTTPS preflight connection budget for the preferred proxy, allows one bounded retry, and reports sanitized timeout, TLS, connection, and HTTP-status diagnostics. Certificate validation remains enabled.
- Automatically rechecks the tool catalog and rejects probe results tied to an invalidated instance or stale state. After remote discovery recovers, the GUI can move from a local-catalog-only state to a matching remote catalog state.
- Aligns the displayed software version at v1.1.1 while preserving the existing p6 engine registration, Tunnel, credentials, and runtime configuration during upgrade.

## Install and use

1. Verify the downloaded Windows x64 ZIP against the SHA-256 in the accompanying `SHA256SUMS.txt`, then extract it to a normal directory outside Git worktrees.
2. Install Node.js 20 or newer if it is not already installed.
3. **New installation:** double-click `Setup-LDC-GUI.cmd`. It checks the package and runtime, installs locked production dependencies when needed, initializes the instance, and checks only immediate sibling folders for one unambiguous v1.0.0/v1.0.1 installation. If found, it asks whether to migrate; otherwise it guides you through choosing an authorized directory, entering your own Tunnel ID, and selecting Files or Terminal as the default tool mode (file access defaults to Restricted). The GUI then opens.
4. In GUI → Runtime Settings → Credentials, securely enter the Runtime Key. The key is protected with Windows DPAPI for the current Windows account. Start the service from the GUI.
5. **Everyday use:** double-click `Start-LDC-GUI.cmd`. It checks that setup is complete and avoids opening a duplicate GUI for the same installation.
6. **Upgrade from v1.1.0, the Discovery Hotfix, or the earlier local HTTPS repair:** close the target GUI and stop that installation's Tunnel, then run `Update-LDC-GUI.cmd` from the target installation directory. Select the official v1.1.1 ZIP and provide its independently published SHA-256. The updater backs up affected files, preserves runtime configuration and credentials, and restores the previous files if the update fails.
7. **Migration from v1.0.0/v1.0.1:** use `Migrate-LDC-GUI.cmd` and select the old installation directory. Stop only the old instance first. The migration entrypoint retains the old installation and encrypted credential source; verify the new installation before retiring the old one.

**Software version 1.1.1 is distinct from the bundled MCP engine registry entry `p6` (historically labeled v1.0.0).** The p6 identifier is retained for engine and configuration compatibility; it is not the software release version.

`LDC-Manager.cmd` opens the PowerShell TUI as a recovery and maintenance alternative. Ordinary use should start with the GUI entrypoints above. Files under `scripts/` are implementation and diagnostic helpers.

File mode exposes 14 tools. Terminal mode adds seven tools; commands run as the current Windows user. The file-tool directory restriction does not sandbox terminal commands. Do not share Runtime Keys or place them in command-line arguments, archives, or repositories.

## Known limitations

Some networks may still encounter Schannel handshake failures during HTTPS preflight. The bounded retry can recover from transient failures, but the underlying cause is not established. If the Tunnel does not provide a complete remote snapshot, the GUI displays the local tool catalog and marks remote discovery as unverified; local health or catalog data is not proof of a successful remote client call.

## Developer resources

Build and test helpers are under `scripts/`. See [GUI installation and migration](docs/b7-installation.md), [GUI usage](docs/gui-usage.md), [management API v1](docs/management-api.md), [transport contracts](docs/transport-extensions.md), [security](SECURITY.md), and [third-party notices](THIRD_PARTY_NOTICES.md).

LDC original code is MIT-licensed, copyright 2026 Venpenmen. Upstream and third-party notices are retained.

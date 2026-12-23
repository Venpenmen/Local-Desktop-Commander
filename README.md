# Local Desktop Commander v1.2.3 — Windows GUI Stable

**English** · [简体中文](README.zh-CN.md)

Local Desktop Commander (LDC) connects **ChatGPT, Gemini, and Claude** to Windows file and terminal tools through MCP (Model Context Protocol). Read projects, edit files, run commands and tests from AI conversations, and inspect tool activity in the GUI. Tools execute on your computer; requested file contents and command results are returned to the AI client.

## Features

- **File and terminal tools:** Files mode exposes 14 tools. Terminal adds seven command and process tools, for 21 in total.
- **Independent permissions and strict isolation:** Restricted limits file tools to an authorized directory; Full allows access across local drives subject to Windows permissions. Each provider keeps its own mutex, runtime directory, default port (Gemini `18767`, Claude `18770`), authorized root, tool mode, DPAPI credentials, and process tree.
- **Three clients, one GUI (Connect & Settings):** The WPF GUI manages ChatGPT (OpenAI Secure MCP Tunnel), Gemini Web MCP, and Claude Remote MCP. The former Connection and Settings tabs are merged into a single **Connect & Settings** (`连接与设置`) view with top-level provider switching. Standard MCP stdio remains available.
- **Controlled OAuth secret reveal and safe copy:** Gemini and Claude manual OAuth `Client ID / Client Secret` are read on demand locally inside WPF via DPAPI (never crossing PowerShell stdout or management JSON APIs). Masked by default, direct copy without revealing, 15s auto-remask, immediate clear on blur/tab switch/minimize/lock/reset, Windows Clipboard History & Cloud Sync exclusion flags, and 30s sequence-checked clearing.
- **Connectivity:** ChatGPT uses the official OpenAI tunnel with the built-in `p6` auto relay. Gemini and Claude share the parameterized `remote-mcp` profile transport (Cloudflare Named, ngrok, Cloudflare Quick, and External HTTPS); controlled DCR and 5-minute local preapproval are enabled exclusively for Claude.
- **M2 tri-client observability:** Read-only redacted timeline and cards that automatically aggregate ChatGPT, Gemini, and Claude observability directories, add a `Claude` filter, and surface **Actor / Category / Target / Delivery State** in the detail panel without hidden model reasoning.

## Quick start

Download the [latest stable Windows x64 release](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest). You need Windows x64, [Node.js](https://nodejs.org/en/download/) 20 or newer (prefer a supported LTS), npm dependency access, and an AI account eligible for custom MCP apps. The self-contained GUI requires no separate .NET runtime.

| Client or requirement | What to prepare | Guide |
| --- | --- | --- |
| ChatGPT | OpenAI Tunnel ID and Runtime Key; no public domain | [ChatGPT setup](docs/setup-chatgpt.md) |
| Gemini | Public HTTPS endpoint, tunnel credentials and OAuth | [Gemini setup](docs/setup-gemini.md) |
| Claude | Public HTTPS endpoint, Cloudflare Named tunnel, and 5-min preapproval / DCR | Configure under `Connect & Settings → Claude` in the GUI |
| Fixed Gemini / Claude hostname | A domain manageable in Cloudflare | [Domains, DNS and subdomains](docs/setup-domain.md) |

Setup options: `1` ChatGPT, `2` Gemini, `3` Claude, `4` ChatGPT + Gemini, `5` All three. Gemini-only and Claude-only require no OpenAI Tunnel ID. Run Setup again to add another provider.

1. Follow the [quick-start guide](docs/quick-start.md) to prepare a workspace, verify the ZIP, and extract it outside Git worktrees.
2. Run `Setup-LDC-GUI.cmd`. Choose your providers, authorized folder, and tool mode.
3. Follow the client guide to configure credentials, start its channel, and connect the app.
4. Verify actual file operations. Run `Start-LDC-GUI.cmd` for daily use; closing the GUI leaves services running.

Start with Files + Restricted. **Terminal commands run as the current Windows user, not within a file-root sandbox.** Enter secrets only in the local credential field; never send them to AI conversations or commit them.

## Migration and upgrades

- **v1.0.0 / v1.0.1:** Stop the old instance and run the new package's `Migrate-LDC-GUI.cmd`. The old installation and encrypted credential source are retained.
- **v1.1.1 / v1.2.0 / v1.2.1 / v1.2.2 → v1.2.3:** Stop the target channels and GUI, verify and extract the new ZIP, then run `Upgrade-Existing-LDC-GUI.cmd` from the **new package**. Supply the old directory, original ZIP, and trusted SHA-256. Existing Gemini settings and DPAPI OAuth credentials are preserved; run `Setup-LDC-GUI.cmd` in the upgraded target if adding Claude. Do not use the v1.1.1 updater for cross-version upgrades.
- **Maintenance:** `LDC-Manager.cmd` is the fallback TUI; `Update-LDC-GUI.cmd` handles compatible offline updates. The application version is distinct from the built-in engine ID `p6`. GUI release checking is read-only.

See [quick start](docs/quick-start.md) and the [technical installation guide](docs/b7-installation.md).

## Documentation

| Guide | Contents |
| --- | --- |
| [Quick start](docs/quick-start.md) | Installation, permissions, first call, upgrades |
| [ChatGPT setup](docs/setup-chatgpt.md) | Platform access, Tunnel ID, Runtime Key, plugin |
| [Domains and DNS](docs/setup-domain.md) | Free-domain registration, nameservers, Cloudflare |
| [Gemini setup](docs/setup-gemini.md) | Named Tunnel, connector, OAuth, proxy and alternatives |
| [Troubleshooting](docs/troubleshooting-user.md) | Installation, networks, discovery, authorization and upgrades |
| [GUI usage (Chinese)](docs/gui-usage.md) | Controls and technical background |

## Adaptive routing & proxies

ChatGPT Auto starts one loopback relay (`management/relay.mjs`) with the bundled `p6` Tunnel — no Python needed. It checks the last eligible proxy, Windows system proxy, launch environment, and provider-specific local HTTP backups (up to 6 per provider, never shared), with optional direct fallback. Direct may still use a system VPN/TUN. Manual mode pins an endpoint, not an exit region. Gemini and Claude proxy settings apply on next Host start and do not alter Cloudflare or browser traffic.

## Known limitations

Client eligibility depends on account and workspace. Network changes can disrupt HTTPS or tunnel connectivity. Optional Gemini / Claude HTTP proxies require Node.js with `http.setGlobalProxyFromEnv`; update the address and restart the provider after a port change. Cloudflare Quick hostnames change and do not support SSE. Shared offline maintenance helper and EXE installer (v1.2.4) and in-app online updates (v1.2.5) are planned in the [roadmap](ROADMAP.md), not delivered in v1.2.3.

## Development and license

See [release notes](docs/RELEASE-NOTES-v1.2.3.md), [tool catalog](docs/tools.md), [management API](docs/management-api.md), [transport contracts](docs/transport-extensions.md), [security](SECURITY.md), and [third-party notices](THIRD_PARTY_NOTICES.md). Build and test helpers are in `scripts/`.

LDC original code is MIT-licensed, copyright 2026 Venpenmen. Upstream and third-party notices are retained.

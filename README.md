# Local Desktop Commander v1.2.1 — Development build

> For isolated testing only. Verify the commit and ZIP digest against the acceptance record. Latest links below refer to the public stable release, which differs from this build.

**English** · [简体中文](README.zh-CN.md)

Local Desktop Commander (LDC) connects ChatGPT and Gemini to Windows file and terminal tools through MCP (Model Context Protocol). Read projects, edit files, run commands and tests from AI conversations, and inspect tool activity in the GUI. Tools execute on your computer; requested file contents and command results are returned to the AI client.

## Features

- **File and terminal tools:** Files mode exposes 14 tools. Terminal adds seven command and process tools, for 21 in total.
- **Independent permissions:** Restricted limits file tools to an authorized directory; Full allows access across local drives subject to Windows permissions.
- **Two clients, one GUI:** Manage ChatGPT (OpenAI Secure MCP Tunnel) and Gemini Web MCP with independent roots, tool modes, credentials, proxies and runtime states. Standard MCP stdio remains available.
- **Connectivity:** ChatGPT uses the official OpenAI tunnel. Gemini supports Cloudflare Named, ngrok, Cloudflare Quick and External HTTPS.
- **Management and activity:** The WPF GUI provides lifecycle controls, configuration, diagnostics and a read-only redacted activity timeline or cards, without hidden model reasoning.

## Quick start

Download the [latest stable Windows x64 release](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest). You need Windows x64, [Node.js](https://nodejs.org/en/download/) 20 or newer (prefer a supported LTS), npm dependency access and an AI account eligible for custom MCP apps. The self-contained GUI requires no separate .NET runtime.

| Client or requirement | What to prepare | Guide |
| --- | --- | --- |
| ChatGPT | OpenAI Tunnel ID and Runtime Key; no public domain | [ChatGPT setup](docs/setup-chatgpt.md) |
| Gemini | Public HTTPS endpoint, tunnel credentials and OAuth | [Gemini setup](docs/setup-gemini.md) |
| Fixed Gemini hostname | A domain manageable in Cloudflare | [Domains, DNS and subdomains](docs/setup-domain.md) |

Choose 1 for ChatGPT, 2 for Gemini, or 3 for both. Gemini alone requires no OpenAI Tunnel ID. Run Setup again to add another channel.

1. Follow the [quick-start guide](docs/quick-start.md) to prepare a workspace, verify the ZIP and extract it outside Git worktrees.
2. Run `Setup-LDC-GUI.cmd`. Choose an authorized folder, enter the Tunnel ID and select a tool mode.
3. Follow the client guide to configure credentials, start its channel and connect the app.
4. Verify actual file operations. Run `Start-LDC-GUI.cmd` for daily use; closing the GUI leaves services running.

Start with Files + Restricted. **Terminal commands run as the current Windows user, not within a file-root sandbox.** Enter secrets only in the local credential field; never send them to AI conversations or commit them.

## Migration and upgrades

- **v1.0.0/v1.0.1:** Stop the old instance and run the new package's `Migrate-LDC-GUI.cmd`. The old installation and encrypted credential source are retained.
- **v1.1.1 → v1.2.1:** Stop the target channels and GUI, verify and extract the new ZIP, then run `Upgrade-Existing-LDC-GUI.cmd` from the new package. Supply the old directory, original ZIP and trusted SHA-256. Run `Setup-LDC-GUI.cmd` once in the upgraded target to install locked Gemini dependencies, then start. Do not use the v1.1.1 updater for this transition.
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

## Known limitations

Client eligibility depends on account and workspace. Network changes can disrupt HTTPS or tunnel connectivity. Gemini's optional HTTP proxy requires Node.js with `http.setGlobalProxyFromEnv`; update its address and restart Gemini after a port change. Cloudflare Quick hostnames change and do not support SSE. In-app updates, TUN/Fake-IP adaptation are planned in the [roadmap](ROADMAP.md), not delivered in v1.2.1.

## Development and license

See [release notes](docs/RELEASE-NOTES-v1.2.1.md), [tool catalog](docs/tools.md), [management API](docs/management-api.md), [transport contracts](docs/transport-extensions.md), [security](SECURITY.md) and [third-party notices](THIRD_PARTY_NOTICES.md). Build and test helpers are in `scripts/`.

LDC original code is MIT-licensed, copyright 2026 Venpenmen. Upstream and third-party notices are retained.

## v1.2.1 isolated testing · adaptive routes

Open Start-LDC-GUI.cmd and start the configured channel. ChatGPT Auto starts one loopback relay with the bundled p6 Tunnel. No Python is needed. The last eligible proxy, Windows settings, launch environment and provider-specific backups are checked in order. Direct fallback is configurable and may still use a system VPN. Manual pins an endpoint, not an exit region.

Load each provider separately in Network. Enter up to six trusted, running local HTTP endpoints, one per line (e.g. localhost:8080 Japan). Labels do not verify geography. Gemini applies settings at next Host start and does not impose them on Cloudflare or browsers. Recheck the ChatGPT relay after a change. Existing connections are not moved. Check account eligibility on access restrictions.

For an external beta relay, verify its process and address first. Back up settings, stop that installation's ChatGPT channel, save Auto and restart normally. Never add the old relay as its own backup. Leave unrelated manual settings unchanged. Use separate test credentials and roots.

# Local Desktop Commander v1.2.5 — Windows GUI Stable

**English** · [简体中文](README.zh-CN.md)

Local Desktop Commander (LDC) connects **ChatGPT, Gemini, and Claude** to Windows file and terminal tools through MCP (Model Context Protocol). Read projects, edit files, run commands and tests from AI conversations, and inspect tool activity in the GUI. Tools execute on your computer; requested file contents and command results are returned to the AI client.

## Highlights in v1.2.5

- **Unified Wither Storm Pixel Icon:** Finalized 7-size `LDC_WitherStorm_Pixel.ico` applied across `LocalDC.Gui.exe`, window/taskbar icons, All-in-One `LocalDC-Setup.exe`, and Desktop/Start Menu shortcuts with post-upgrade Windows `SHChangeNotify` icon-cache refresh.
- **Smart Observability Auto-Archiving:** Exited empty start/stop logs keep only the 2 newest files while sessions with tool calls keep at least the 4 newest (up to 12 within 7 days / 4 MiB).
- **Release Check Diagnostics & Retry:** System-proxy aware GitHub release checks with 1 transient retry and clear DNS/TLS/timeout/rate-limit diagnostics.
- **Stale Launch Wrapper Cleanup:** Stops skip `Read-Host` pauses and safely reap leftover same-instance `LDC.ps1 -Action Launch` wrappers with zero business child processes.

## Highlights in v1.2.4

- **All-in-One Graphical Installer (`LocalDC-Setup-v1.2.4-x64.exe`):** Single-file WPF wizard bundling the full v1.2.4 release package and its pinned SHA-256 (no separate ZIP download or manual extraction required), with System/Light/Dark themes covering Fresh/Restore Install, Repair/Add-Provider, Offline Upgrade, and Safe Uninstall (instance-scoped shortcuts). First-time dependency installation still requires Node.js 20+ and npm package availability.
- **Direct EXE Launch & Single-Instance Guard:** Desktop and Start Menu shortcuts launch `LocalDC.Gui.exe --root <installDir>` directly without `.cmd` windows. Includes a per-instance mutex, exact-binary foreground window activation, and startup preflight checks (`management/LDC-CLI.ps1` and `.ldc-maintenance.json`).
- **Unified Offline Maintenance Core (`management/LDC-Maintenance.ps1`):** Consolidated maintenance locking across install/repair/upgrade/uninstall, same-volume staging with complete commit rollback, manifest-driven `KeepConfig` uninstall (preserving unregistered and user-modified files), automatic Restore Install verifying unified `RequiredFiles`, post-`COMMITTED` safe cleanup, and strict bidirectional `LDC-RELEASE-MANIFEST.json` file-set verification (`release-signature.mjs` Ed25519 helper included for future signed releases).
- **Startup Speedup & Power-Loss Lock Self-Healing (Shared Gemini & Claude Transport):** Concurrent `Promise.all` probes for `verifyNamedPublic`, batched `Win32_Process` queries, `validateRoot()` caching (cleared on reconfiguration), Authenticode signature caching after native SHA-256 verification, two-phase readiness (`asyncPublicProbe: true`) with distinct `lastProbeUtc` / `lastVerifiedUtc` / `lastFailureUtc` timestamps, `fsyncSync` atomic writes, conservative self-healing of all-zero locks (`recovered-corrupt-lock`), and explicit `OAUTH_STATE_CORRUPTED` errors for all-zero `oauth-state.dpapi`.
- **Fast Observability & Start-All Polish:** `trace.query` supports `dirsOnly: true` for fast directory discovery and non-destructive auto-archiving of exited-engine logs into `archive/`. Fixed detached-stderr wait on `claude.start` / `claude.restart`; `StartAll` skips unconfigured providers cleanly.

## Features

- **File and terminal tools:** Files mode exposes 14 tools. Terminal adds seven command and process tools, for 21 in total.
- **Independent permissions and strict isolation:** Restricted limits file tools to an authorized directory; Full allows access across local drives subject to Windows permissions. Each provider keeps its own mutex, runtime directory, default port (Gemini `18767`, Claude `18770`), authorized root, tool mode, DPAPI credentials, and process tree. **Gemini and Claude keep dual-tunnel independent isolation.**
- **Three clients, one GUI (Connect & Settings):** Single WPF GUI managing ChatGPT (OpenAI Secure MCP Tunnel), Gemini Web MCP, and Claude Remote MCP with controlled local DPAPI OAuth secret reveal/copy and Windows Clipboard History/Cloud Sync exclusion flags.
- **M2 tri-client observability:** Read-only redacted timeline and cards aggregating ChatGPT, Gemini, and Claude observability directories without hidden model reasoning.

## Quick start

Download from the [latest stable Windows x64 release](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest):
- **Recommended for new users:** `LocalDC-Setup-v1.2.5-x64.exe` (All-in-One graphical installer; includes the full release package).
- **Portable / offline upgrade:** `LDC-v1.2.5-Windows-x64.zip`.

Requirements: Windows x64, [Node.js](https://nodejs.org/en/download/) 20 or newer (prefer a supported LTS), npm dependency access, and an AI account eligible for custom MCP apps. The GUI and Setup wizard are self-contained (no separate .NET runtime required).

| Client or requirement | What to prepare | Guide |
| --- | --- | --- |
| ChatGPT | OpenAI Tunnel ID and Runtime Key; no public domain | [ChatGPT setup](docs/setup-chatgpt.md) |
| Gemini | Public HTTPS endpoint, tunnel credentials and OAuth | [Gemini setup](docs/setup-gemini.md) |
| Claude | Public HTTPS endpoint, Cloudflare Named tunnel, and 5-min preapproval / DCR | Configure under `Connect & Settings → Claude` in the GUI |
| Fixed Gemini / Claude hostname | A domain manageable in Cloudflare | [Domains, DNS and subdomains](docs/setup-domain.md) |

Start with Files + Restricted. **Terminal commands run as the current Windows user, not within a file-root sandbox.** Enter secrets only in the local credential field; never send them to AI conversations or commit them.

## Migration and upgrades

- **v1.0.0 / v1.0.1:** Stop the old instance and run the new package's `Migrate-LDC-GUI.cmd`.
- **v1.1.1 / v1.2.0 / v1.2.1 / v1.2.2 / v1.2.3 / v1.2.4 → v1.2.5:** Stop all channels and the GUI, then upgrade using either `LocalDC-Setup-v1.2.5-x64.exe` (**Offline Upgrade** tab, built-in package enabled by default) or `Upgrade-Existing-LDC-GUI.cmd` from the extracted ZIP with its trusted SHA-256. Existing provider configs and DPAPI credentials are preserved.
- **Maintenance:** `LDC-Manager.cmd` is the fallback TUI; `Update-LDC-GUI.cmd` handles compatible offline updates. The application version is distinct from the built-in engine ID `p6`. GUI release checking is read-only.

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

ChatGPT Auto starts one loopback relay (`management/relay.mjs`) with the bundled `p6` Tunnel — no Python needed. It checks the last eligible proxy, Windows system proxy, launch environment, and provider-specific local HTTP backups (up to 6 per provider, never shared), with optional direct fallback. Gemini and Claude proxy settings apply on next Host start and do not alter Cloudflare or browser traffic.

## Known limitations

Client eligibility depends on account and workspace. Network changes can disrupt HTTPS or tunnel connectivity. Optional Gemini / Claude HTTP proxies require Node.js with `http.setGlobalProxyFromEnv`. Cloudflare Quick hostnames change and do not support SSE. In-app online auto-download and auto-upgrade are planned for `v1.2.6` in the [roadmap](ROADMAP.md).

## Development and license

See [release notes](docs/RELEASE-NOTES-v1.2.5.md), [tool catalog](docs/tools.md), [management API](docs/management-api.md), [transport contracts](docs/transport-extensions.md), [security](SECURITY.md), and [third-party notices](THIRD_PARTY_NOTICES.md). Build and test helpers are in `scripts/`.

LDC original code is MIT-licensed, copyright 2026 Venpenmen. Upstream and third-party notices are retained.

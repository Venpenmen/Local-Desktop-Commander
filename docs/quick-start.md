# Quick start (Windows v1.2.1)

> For isolated testing only. Verify the commit and ZIP digest against the acceptance record. Latest links below refer to the public stable release, which differs from this build.

[简体中文](quick-start.zh-CN.md) · [Home](../README.md)

LDC executes MCP requests on your computer. Installation alone does not establish a remote connection: prepare the credentials and configure the chosen client.

## 1. Prepare your client

- ChatGPT: obtain a Tunnel ID and Runtime Key in the first two sections of [ChatGPT setup](setup-chatgpt.md).
- Gemini: check [custom-app eligibility](https://support.google.com/gemini/answer/17209137) and read [Gemini setup](setup-gemini.md). For Cloudflare Named, prepare [a domain and DNS](setup-domain.md).
- Choose 1 for ChatGPT, 2 for Gemini, or 3 for both. Gemini alone requires no OpenAI Tunnel ID. Run Setup again to add another channel.

## 2. Download and install

1. Install a supported Windows x64 LTS (20 or newer) from [Node.js](https://nodejs.org/en/download/). Open a new PowerShell window and check `node --version` and `npm.cmd --version`.
2. Download the Windows x64 ZIP and SHA256SUMS.txt for the same version from [GitHub Releases](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest), not the source-code archive.
3. Open PowerShell in the download directory (v1.2.1 example):

```powershell
Get-FileHash -LiteralPath ".\LDC-v1.2.1-Windows-x64.zip" -Algorithm SHA256
```

Compare against the independently published release checksum. If different, obtain a fresh copy before executing anything.

4. Extract into a normal directory, e.g. `D:\LocalDC`, outside Git worktrees and junctions. Create a test workspace such as `D:\LDC-Workspace`.
5. Run Setup-LDC-GUI.cmd. Supply the authorized directory and Tunnel ID only when adding ChatGPT. Files is the default.

## 3. Choose permissions and connect

| Setting | Option | Behavior |
| --- | --- | --- |
| Tool mode | Files (14) | File tools only |
| Tool mode | Terminal (21) | Adds command and process tools |
| File access | Restricted | File tools stay within the authorized root |
| File access | Full | Local drives subject to Windows ACLs and other checks |

Start with Files + Restricted. Terminal runs as the current Windows user even in Restricted mode; this is not an OS sandbox.

Follow [ChatGPT](setup-chatgpt.md) or [Gemini](setup-gemini.md) to configure credentials and start the channel. Roots and credentials are separate.

## 4. Verify a real call

Create an empty test subfolder in the authorized root. Select LDC in the connected client and ask:

> List files only in the test subfolder of the authorized workspace. Create ldc-test.txt containing Local DC is working, then read it back. Do not overwrite an existing file.

Check the actual file, returned content and GUI activity. Expect 14 or 21 tools depending on mode. Local readiness alone does not prove remote calls work. Terminal mode can also be checked with `echo LDC-OK`.

## 5. Daily operation and upgrades

Run `Start-LDC-GUI.cmd`. Closing the window leaves services running; stop the intended channel from the GUI. For permission or mode changes, stop it, save, restart and refresh or reconnect the client. Gemini may require renewed OAuth authorization.

### v1.1.1 to v1.2.1

1. Verify and separately extract the new ZIP. Finish active work, stop target channels and close the GUI.
2. Run `Upgrade-Existing-LDC-GUI.cmd` from the new package. Supply the old directory, original ZIP path and trusted SHA-256, then confirm.
3. The updater checks process state, backs up and replaces files, attempting recovery on failure. Keep the backup.
4. Run `Setup-LDC-GUI.cmd` once in the upgraded target to install locked Gemini dependencies, then Start.
5. Check the application version, old authorized root and ChatGPT credential state, and make a real call. Configure Gemini separately.

Do not use the v1.1.1 updater or run two upgrades concurrently. For v1.0.0/v1.0.1, use the new `Migrate-LDC-GUI.cmd` after stopping the old instance; keep the old directory. Compatible offline updates use `Update-LDC-GUI.cmd`. The GUI release checker does not install software in this version.

See [technical installation](b7-installation.md) and [troubleshooting](troubleshooting-user.md).

## v1.2.1 isolated testing · adaptive routes

Open Start-LDC-GUI.cmd and start the configured channel. ChatGPT Auto starts one loopback relay with the bundled p6 Tunnel. No Python is needed. The last eligible proxy, Windows settings, launch environment and provider-specific backups are checked in order. Direct fallback is configurable and may still use a system VPN. Manual pins an endpoint, not an exit region.

Load each provider separately in Network. Enter up to six trusted, running local HTTP endpoints, one per line (e.g. localhost:8080 Japan). Labels do not verify geography. Gemini applies settings at next Host start and does not impose them on Cloudflare or browsers. Recheck the ChatGPT relay after a change. Existing connections are not moved. Check account eligibility on access restrictions.

For an external beta relay, verify its process and address first. Back up settings, stop that installation's ChatGPT channel, save Auto and restart normally. Never add the old relay as its own backup. Leave unrelated manual settings unchanged. Use separate test credentials and roots.

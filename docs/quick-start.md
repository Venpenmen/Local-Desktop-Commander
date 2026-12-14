# Quick start (Windows v1.2.0)

[简体中文](quick-start.zh-CN.md) · [Home](../README.md)

LDC executes MCP requests on your computer. Installation alone does not establish a remote connection: prepare the credentials and configure the chosen client.

## 1. Prepare your client

- ChatGPT: obtain a Tunnel ID and Runtime Key in the first two sections of [ChatGPT setup](setup-chatgpt.md).
- Gemini: check [custom-app eligibility](https://support.google.com/gemini/answer/17209137) and read [Gemini setup](setup-gemini.md). For Cloudflare Named, prepare [a domain and DNS](setup-domain.md).
- v1.2.0 limitation: initial Setup requires an existing OpenAI Tunnel ID (`tunnel_…`). There is no separate Gemini-only initialization path. Do not invent an ID. An initialized installation can run Gemini without starting ChatGPT.

## 2. Download and install

1. Install a supported Windows x64 LTS (20 or newer) from [Node.js](https://nodejs.org/en/download/). Open a new PowerShell window and check `node --version` and `npm.cmd --version`.
2. Download the Windows x64 ZIP and SHA256SUMS.txt for the same version from [GitHub Releases](https://github.com/Venpenmen/Local-Desktop-Commander/releases/latest), not the source-code archive.
3. Open PowerShell in the download directory (v1.2.0 example):

```powershell
Get-FileHash -LiteralPath ".\LDC-v1.2.0-Windows-x64.zip" -Algorithm SHA256
```

Compare against the independently published release checksum. If different, obtain a fresh copy before executing anything.

4. Extract into a normal directory, e.g. `D:\LocalDC`, outside Git worktrees and junctions. Create a test workspace such as `D:\LDC-Workspace`.
5. Run `Setup-LDC-GUI.cmd`. It checks the environment and installs locked npm dependencies (network or trusted cache required). Enter the existing root and Tunnel ID, choose Files (F) or Terminal (T), and confirm Y. Accept a migration prompt only if intended.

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

### v1.1.1 to v1.2.0

1. Verify and separately extract the new ZIP. Finish active work, stop target channels and close the GUI.
2. Run `Upgrade-Existing-LDC-GUI.cmd` from the new package. Supply the old directory, original ZIP path and trusted SHA-256, then confirm.
3. The updater checks process state, backs up and replaces files, attempting recovery on failure. Keep the backup.
4. Run `Setup-LDC-GUI.cmd` once in the upgraded target to install locked Gemini dependencies, then Start.
5. Check the application version, old authorized root and ChatGPT credential state, and make a real call. Configure Gemini separately.

Do not use the v1.1.1 updater or run two upgrades concurrently. For v1.0.0/v1.0.1, use the new `Migrate-LDC-GUI.cmd` after stopping the old instance; keep the old directory. Compatible offline updates use `Update-LDC-GUI.cmd`. The GUI release checker does not install software in this version.

See [technical installation](b7-installation.md) and [troubleshooting](troubleshooting-user.md).

# Local Desktop Commander v1.0.1

[完整中文零基础安装指南](README.zh-CN.md) · [GitHub Releases](https://github.com/Venpenmen/Local-Desktop-Commander/releases)

Local Desktop Commander (LDC) provides local Windows file and terminal tools to ChatGPT through OpenAI Secure MCP Tunnel. Built on Desktop Commander MCP v0.3.4, with upstream notices and licenses retained.

## Choose a download

| You are... | Download | Next step |
| --- | --- | --- |
| New user | `LDC-v1.0.1-Windows-x64.zip` | Extract and double-click `Setup-LDC.cmd` |
| Existing v1.0.0 user (including locally patched copies) | `Upgrade-LDC.cmd` + `LDC-v1.0.0-to-v1.0.1-patch.zip` | Place both next to your existing `LDC管理入口.bat` and double-click Upgrade-LDC.cmd |
| v1.0.1 user | Nothing | Keep using your installation |
| M7 / GUI development-build user | Do **not** use this patch | Follow the relevant development branch's upgrade procedure |

The GitHub-generated **Source code.zip** is *not* the Windows application bundle; it lacks prebuilt engine files and the tunnel client.

## New-user installation, end to end

### 1. Prepare Windows and Node.js

Use Windows 11 x64, PowerShell 5.1 (preinstalled), and Node.js. The tested baseline is Node.js 24.17.0; a newer Node.js 26 environment has been used during setup troubleshooting, but is not the full release qualification baseline. Obtain Node.js from [nodejs.org](https://nodejs.org/en/download).

In a new Command Prompt or PowerShell, verify `node -v` and `npm.cmd -v`. Use **npm.cmd** if PowerShell blocks npm.ps1; you do not need to change the global execution policy.

Have access to your ChatGPT account and OpenAI Platform. Access to private plugins and Secure MCP Tunnels depends on the actual UI and account permissions. A native Free account successfully used file/terminal tools in a November 29, 2026 real-device test; this does not guarantee all accounts or future usage limits.

### 2. Download and extract the correct ZIP

Open the [v1.0.1 release](https://github.com/Venpenmen/Local-Desktop-Commander/releases), download `LDC-v1.0.1-Windows-x64.zip` and `SHA256SUMS.txt`, and compare `Get-FileHash .\LDC-v1.0.1-Windows-x64.zip -Algorithm SHA256` with the release checksum.

Extract into a writable fixed directory such as `D:\LDC` or `C:\Tools\LocalDC` (not Program Files). You should see `Setup-LDC.cmd`, `LDC管理入口.bat`, `engine`, `management`, `scripts`, and `transports`.

### 3. Create an OpenAI Secure MCP Tunnel

Sign in to [OpenAI Platform](https://platform.openai.com/), find Secure MCP Tunnel, create a new Tunnel, and copy its ID beginning with `tunnel_`. Select a Workspace accessible to your ChatGPT plugin; review Global/workspace/network access settings if the UI offers them.

The **Tunnel ID** identifies the connection; it is not a secret key. Do not substitute a public URL, ChatGPT plugin name, or API key in its place.

### 4. Create a Runtime Key

In the OpenAI Platform credential interface, create a Runtime Key authorized to **Read / Use** the relevant Tunnel, using the appropriate organization and workspace. Keep this key private. Store it only in your own LDC credential input; do not post it in issues, screenshots, or chats. Platform labels and entitlements can change; use the current controls shown in your account.

### 5. Configure LDC

1. Double-click `Setup-LDC.cmd`. It checks Node.js, npm.cmd, the tunnel executable and compiled engine, and installs locked runtime dependencies using npm.cmd when required.
2. At the authorized-directory prompt, press Enter for the default isolated `engine\workspace`, or enter a local absolute directory that you control.
3. Enter the Tunnel ID from step 3, and confirm with `Y`. Wait for `SETUP_PASS`.
4. Open `LDC管理入口.bat`. Use **menu 12** to securely enter the Runtime Key, protected using current-Windows-user DPAPI.
5. If you use a local HTTP proxy, configure the actual proxy URL in **menu 11** (for example, `http://127.0.0.1:7897` is illustrative only).
6. Use **menu 1** to start; inspect **menu 7** for health, readiness, and tool discovery. Keep the local tunnel process running while using ChatGPT.

HTTPS preflight success alone does not prove the tunnel has authenticated. The final end-to-end check is an actual tool invocation from ChatGPT.

### 6. Add a private MCP plugin in ChatGPT

Open ChatGPT's plugin/custom MCP management UI; create or install your private plugin and select the Secure MCP Tunnel you just created. Use the matching Workspace and tunnel authentication settings. In the previously tested tunnel flow, no additional plugin authentication was required (None).

Open a new ChatGPT chat with the plugin enabled. Try:

> Use Local Desktop Commander to list the first level of the currently authorized directory. Report the exact tool called and its real output.

Create a harmless test file inside `engine\workspace` and ask the plugin to read it. Default **Files** mode exposes 14 tools. Explicitly enabling **Terminal** mode exposes 21. Verify both the advertised tools and actual responses; an “installed” badge is not proof of connectivity.

### 7. Daily operation and permissions

| File permission | Files toolset (14) | Terminal toolset (21) |
| --- | --- | --- |
| Restricted (default) | File tools only within selected allowed root | File tools constrained; terminal commands execute with current Windows user privileges |
| Full | File tools across supported local drives subject to Windows ACLs | Same file scope; terminal commands execute as Windows user |

Menu **6** changes file access; stop the target instance and restart to apply the new mode. Full excludes UNC paths, mapped network drives and device paths. Restricted limits file tools, not the terminal's operating-system privileges.

Common management menu entries: 1 Start, 2 Stop, 7 Status, 8 Logs, 11 Proxy, 12 Runtime Key. Follow the actual visible menu in your installed build.

## Offline upgrade for existing v1.0.0 installations

For the temporary maintenance release, download **both** `Upgrade-LDC.cmd` and `LDC-v1.0.0-to-v1.0.1-patch.zip` and put them in the deployed installation root, alongside `LDC管理入口.bat`.

Launch the CMD file **directly from Windows**, not through the LDC tool session being upgraded. It verifies a pinned patch SHA-256, identifies the installation, preserves the DPAPI key/Tunnel ID/proxy/authorized directory/selected modes, takes file backups, updates the runtime and management files, and verifies the result. If the target instance was running, it stops only that installation's tunnel and attempts to restore its running state. On failure it attempts rollback and separately reports recovery success or failure.

The temporary script does not install M7, GUI, or Gemini. It must not be used on M7/GUI worktrees. It is a bridge from the original v1.0.0 (or known access/isolation hotfix) to v1.0.1. The next GUI release will have a separate one-time migration; later GUI releases will use the B5 shared version-management APIs.

## Troubleshooting

| Symptom | Action |
| --- | --- |
| Node.js/npm not found | Install Node.js, open a new terminal; use `npm.cmd` to avoid npm.ps1 restrictions. |
| ZIP missing tunnel-client.exe | Download the Windows release asset, not GitHub Source code.zip. |
| npm ci fails | Check DNS, proxy and npm connectivity; keep package-lock.json unchanged. |
| Invalid Tunnel ID | Use `tunnel_...`, not a Runtime Key or URL. |
| HTTPS preflight fails | Check proxy configuration in menu 11 and whether the proxy program is running. |
| Preflight passes but tunnel exits | Review menu 8 and `engine\runtime\tunnel.log` / `tunnel-stderr.log`; verify key, organization, workspace and Tunnel ID. |
| “Another tunnel already running” | v1.0.1 has per-installation instance locks. Check only the same installation; do not terminate other LDC instances. |
| Plugin rejects access | Ensure LDC is running and the plugin uses the correct Tunnel/Workspace and access settings. |
| File tool denies a path | Check the Restricted authorized directory; Full requires a stop/configure/restart sequence. |
| Offline upgrade fails | Keep the original installation and its `upgrade-backups`. Confirm script and archive belong to the same release. |

## Scope, privacy and license

v1.0.1 contains Restricted/Full file access, drive-root support, per-installation startup isolation, and startup error-log capture. GUI version management, unattended online downloads and Gemini web integration are out of scope.

The Runtime Key is stored using Windows DPAPI. Never commit `engine/profile.local.yaml`, `engine/allowed-root.txt`, `management/versions.json`, private logs, test credentials or local user data.

[Installation details](docs/installation.md) · [Configuration](docs/configuration.md) · [Troubleshooting](docs/troubleshooting.md) · [Security](SECURITY.md) · [License](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md).

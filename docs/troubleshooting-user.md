# Troubleshooting

[简体中文](troubleshooting-user.zh-CN.md) · [Home](../README.md)

Start in the GUI's Overview, Connection Management, Tool Management and Log Center. Identify whether the problem is installation, local startup, public connectivity, client authorization or a real call before reinstalling.

| Symptom | Check |
| --- | --- |
| Setup reports missing Node/npm or dependencies | Open a new PowerShell window, check `node --version` and `npm.cmd --version`, verify npm access, then rerun Setup |
| Setup asks for a Tunnel ID but you only want Gemini | Initial v1.2.0 setup still requires an OpenAI tunnel; see [quick start](quick-start.md). Do not invent an ID |
| ChatGPT tunnel is missing or access is denied | Check organization, workspace association, runtime key and [Platform permissions](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels) |
| Gemini host or connector fails | Check the [Gemini guide](setup-gemini.md), connector path, signature and local port |
| Cloudflare zone stays Pending | Verify delegation using [Cloudflare troubleshooting](https://developers.cloudflare.com/dns/zone-setups/troubleshooting/pending-nameservers/) |
| Gemini public verification fails | Check tunnel, route, hostname, issuer and local port; confirm connector outbound access |
| HTTPS timeouts or degraded after switching proxies | Check actual local HTTP proxy and restart the relevant channel. Distinguish host from connector connectivity; TUN/Fake-IP can affect DNS and tunnels |
| Gemini authorization denied or preapproval expired | Check exact callback, manual credentials and issuer; re-arm and reconnect |
| Incorrect 14/21 tool count | Check actual mode, refresh the app and test in a new conversation |
| Restricted path rejected | Place the test file within that channel's authorized root; do not broaden permissions merely to diagnose |
| GUI will not open | Check Setup, then use `LDC-Manager.cmd` for status and diagnostics |
| Upgrade failed | Retain the window, logs and upgrade-backups; establish recovery status before retrying. Do not run a second updater concurrently or delete the old directory |

The Gemini HTTP proxy affects host HTTP/HTTPS requests, not necessarily the cloudflared network path. v1.2.0 does not automatically follow proxy-port changes. Avoid changing global DNS, firewall or proxy configuration without identifying the cause.

## Report an issue

Use [GitHub Issues](https://github.com/Venpenmen/Local-Desktop-Commander/issues). Include LDC, Windows and Node.js versions, client, tool/access mode, tunnel provider, error and redacted diagnostic summary. Distinguish local readiness, public verification, client discovery and actual calls. Do not upload Runtime Keys, tunnel tokens, OAuth secrets, DPAPI files or raw user files. Legacy TUI instructions are in the [maintenance notes (Chinese)](troubleshooting.md).

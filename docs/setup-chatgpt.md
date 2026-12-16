# Connect ChatGPT from scratch

Choose 1 for ChatGPT, 2 for Gemini, or 3 for both. Gemini alone requires no OpenAI Tunnel ID. Run Setup again to add another channel.

[简体中文](setup-chatgpt.zh-CN.md) · [Quick start](quick-start.md)

OpenAI Secure MCP Tunnel connects ChatGPT to LDC through outbound HTTPS. No public domain, server or inbound port forwarding is needed. LDC includes the tunnel client and manages it directly; do not initialize a second upstream client.

## 1. Create a tunnel

1. Sign in to [OpenAI Platform](https://platform.openai.com/), select the intended organization and identify the target ChatGPT workspace.
2. Open [Tunnels](https://platform.openai.com/settings/organization/tunnels), create a tunnel named LDC, and associate the appropriate Platform organization and ChatGPT workspace. Reuse an appropriate existing tunnel if available; do not run two LDC instances against it simultaneously.
3. Copy its Tunnel ID, starting with `tunnel_`, for Setup.

Platform tunnel access and ChatGPT custom MCP access are separate:

| Action | Required tunnel permission |
| --- | --- |
| View and create or edit a tunnel | Tunnels Read + Manage |
| Run a tunnel or select it in ChatGPT | Tunnels Read + Use |

If permissions are missing, review [organization roles](https://platform.openai.com/settings/organization/people/roles) and [groups](https://platform.openai.com/settings/organization/people/groups) with the organization administrator. Check [ChatGPT developer-mode eligibility](https://help.openai.com/en/articles/12584461-developer-mode-apps-and-full-mcp-connectors-in-chatgpt-beta) separately. A subscription alone does not guarantee either capability.

## 2. Create a Runtime Key

Open [organization-level Runtime API Keys](https://platform.openai.com/settings/organization/api-keys). Create a runtime key whose principal has Read + Use on the target tunnel; follow [OpenAI onboarding](https://github.com/openai/tunnel-client/blob/master/docs/onboarding.md). Do not substitute a long-lived Admin API Key.

The Tunnel ID identifies the connection; the Runtime Key authenticates it. Store the secret securely and paste it only into LDC's local credential field, never into AI conversations.

## 3. Install, configure and start

1. Follow [quick start](quick-start.md) to download, verify and run `Setup-LDC-GUI.cmd`.
2. Enter an existing authorized root and Tunnel ID. Start with Files + Restricted.
3. In Runtime Settings → Credentials, paste and save the OpenAI Runtime Key. Windows DPAPI protects the stored secret for the current user.
4. If needed, set the OpenAI network proxy to automatic or the actual local HTTP address, for example `http://127.0.0.1:7890`. Save and restart that channel.
5. Start ChatGPT in the GUI and inspect local readiness, control-plane and tool status in Connection Management.

## 4. Connect the ChatGPT app

Open [ChatGPT Plugins](https://chatgpt.com/plugins) and create a custom MCP server. If the interface differs, follow the [official Secure MCP Tunnel guide](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels).

Choose Tunnel, select your tunnel or enter its ID when offered, name the app LDC. The LDC ChatGPT stdio channel does not have separate OAuth: if prompted for app authentication, choose No authentication. The Runtime Key still authenticates the tunnel. Complete the prompted confirmation. If the tunnel is missing, check workspace association and Read + Use access.

Keep the channel running, select LDC in a new conversation and perform the [first-call test](quick-start.md#4-verify-a-real-call). Refresh tool discovery after mode changes.

## 5. Common issues

- Tunnel management is unavailable: check organization and feature access; see [permissions](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels#permissions-and-access).
- Runtime Key fails: check organization-level runtime permissions and proxy; never print the secret in a command or chat.
- Local ready but no tools: check app association and remote discovery, refresh and try a new conversation.
- Secure MCP Tunnel supports private connections, not public plugin submission.

See [troubleshooting](troubleshooting-user.md).

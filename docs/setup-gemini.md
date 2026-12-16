# Connect Gemini Web to LDC

Choose 1 for ChatGPT, 2 for Gemini, or 3 for both. Gemini alone requires no OpenAI Tunnel ID. Run Setup again to add another channel.

[简体中文](setup-gemini.zh-CN.md) · [Quick start](quick-start.md)

Gemini reaches LDC over public HTTPS and uses OAuth / PKCE for authorization. A fixed Cloudflare Named Tunnel is recommended. This guide assumes a v1.2.1 GUI installation initialized via [Setup](quick-start.md). Gemini configuration is independent of ChatGPT.

## 1. Check eligibility and choose a provider

Open [Gemini Web](https://gemini.google.com/) and confirm custom MCP apps are available. Review [Google's eligibility and setup guidance](https://support.google.com/gemini/answer/17209137); the help page currently lists Gemini Spark eligibility, US availability, age 18+, a personal Google Account and Keep Activity enabled. Check the actual entry in your account before paying for domains or services.

| Provider | Typical use |
| --- | --- |
| Cloudflare Named | Fixed domain and long-term use |
| ngrok | Provider-assigned fixed domain, subject to plan limits |
| Cloudflare Quick | Temporary random address; reauthorization after changes, no SSE |
| External HTTPS | User-managed HTTPS forwarding |

## 2. Prepare Cloudflare Named Tunnel

Follow [domains and DNS](setup-domain.md) until the zone is Active.

1. Open [Cloudflare Tunnels](https://dash.cloudflare.com/?to=%2F%3Aaccount%2Ftunnels) or go through the [dashboard](https://dash.cloudflare.com/) to Networking → Tunnels. Create a remotely managed tunnel, for example ldc-gemini.
2. Obtain the Tunnel Token from the connector instructions (copy only the token from the installation command if needed). **Do not install a Windows system service.** LDC manages its own connector.
3. Add a Published application route under Routes. If the dashboard requires a connected agent first, complete the local setup below and return to add the route.

| Field | Example |
| --- | --- |
| Subdomain | gemini |
| Domain | example.dpdns.org |
| Path | Leave empty |
| Type | HTTP |
| Service URL | `http://127.0.0.1:18767` |

The example origin is `https://gemini.example.dpdns.org`; substitute your own domain. See [Cloudflare's official guide](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/get-started/create-remote-tunnel/). The route must cover OAuth metadata, authorization and MCP paths, not just /mcp. Do not place an unverified Cloudflare Access sign-in screen in front of it.

## 3. Install the connector and configure LDC

The release ZIP **does not include cloudflared.exe or ngrok.exe**. Download the Windows x64 cloudflared executable from [Cloudflare downloads](https://developers.cloudflare.com/tunnel/downloads/); verify its origin and Windows digital signature. Name it `cloudflared.exe` and place it under the current installation (create the directory if needed):

```text
management\runtime\gemini\bin\cloudflared.exe
```

No system PATH change or Windows service is required. The Named Agent checks the Cloudflare signature; obtain a trusted binary if validation fails.

Open an initialized LDC and stop Gemini if running. In Runtime Settings, choose the Gemini authorized root, Restricted and Files; save permissions and mode. Then configure:

| Field | Example |
| --- | --- |
| Tunnel provider | Cloudflare Named |
| Fixed HTTPS issuer | `https://gemini.example.dpdns.org` (no /mcp) |
| Local loopback port | 18767 |
| Start OAuth gateway / public tunnel | Both enabled |

Save tunnel configuration, paste your Cloudflare token into the local password field and save it. DPAPI protects the credential. Start Gemini and run public verification. If needed, finish the route first. Update the Cloudflare service URL if you change the local port. Expect a running local host and successful public verification.

## 4. Complete OAuth in Gemini

1. In [Gemini Web](https://gemini.google.com/), follow [custom-app setup](https://support.google.com/gemini/answer/17209137) to Connected Apps / Custom apps. Enter `https://your-actual-hostname/mcp`. Open advanced OAuth settings and copy the exact Google callback URL provided by Gemini.
2. In LDC's Connection Management → OAuth / PKCE authorization panel, paste the callback and register it. LDC generates a local client ID and secret. Use the actual supported Google HTTPS callback.
3. **The v1.2.1 GUI does not expose a Client Secret display button.** On your own Windows computer, open a local PowerShell window in the installed LDC root and run this read-only command to display the two manual-client credentials for the default hosted installation. It uses the project's DPAPI reader without changing authorization or starting another host. Do not run it via AI tools, record its output, redirect it or share it. If state is missing, confirm the callback was registered and the directory is correct.

```powershell
node --input-type=module -e "import { createSecretStore } from './transports/gemini/secret-store.mjs'; import { existsSync } from 'node:fs'; const p='./management/runtime/gemini/gemini-hosted'; if(!existsSync(p+'/credentials/oauth-state.dpapi')) throw Error('OAuth state not found'); const m=createSecretStore(p).read().manual; if(!m) throw Error('Register callback first'); console.log('Client ID: '+m.client_id); console.log('Client Secret: '+m.client_secret);"
```

4. Paste the Client ID and Client Secret into Gemini's corresponding advanced OAuth fields. Close the local credential window. Arm LDC's five-minute preapproval and complete browser authorization before it expires; re-arm if needed.
5. Select the app in a new conversation and perform the [first-call test](quick-start.md#4-verify-a-real-call). Confirm the actual file and tool activity. Callback registration, public verification, OAuth and real calls are distinct checks.

Issuer changes require authorization reset; changes to permissions or mode can invalidate grants. Reconnect and test. Cloudflare Token, OAuth Client Secret and OpenAI Runtime Key are different credentials.

## 5. Other providers

- **ngrok:** obtain a fixed HTTPS domain in the [ngrok dashboard](https://dashboard.ngrok.com/) and your [authtoken](https://dashboard.ngrok.com/get-started/your-authtoken). Download the Windows x64 connector from [ngrok](https://ngrok.com/download), name it `ngrok.exe` and place it under `management/runtime/gemini/bin/`. Select ngrok, enter the origin without /mcp, save token and start. Check plan restrictions or warning pages if public verification fails; do not bypass provider restrictions.
- **Cloudflare Quick:** use cloudflared and choose Quick. Use the actual assigned origin after startup. Changed temporary hostnames invalidate previous authorization; SSE is not supported.
- **External HTTPS:** maintain your own public HTTPS forwarding to the loopback OAuth gateway. Set fixed issuer and local port; LDC does not manage the external forwarding process.

## 6. Proxy and network

Gemini's independent HTTP proxy is disabled by default. If needed, enter the actual loopback HTTP address (e.g. `localhost:8080`), enable, save and restart Gemini. This affects host outbound HTTP/HTTPS, not loopback or global proxy settings, and does not guarantee cloudflared connectivity. Check `node -p "typeof require('node:http').setGlobalProxyFromEnv"`; it must return function. Update a changed port manually and restart. See [troubleshooting](troubleshooting-user.md).

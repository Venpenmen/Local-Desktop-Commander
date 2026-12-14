# Fixed domains, DNS and subdomains for Gemini

[简体中文](setup-domain.zh-CN.md) · [Gemini setup](setup-gemini.md)

Use this guide for Cloudflare Named Tunnel. ChatGPT's OpenAI tunnel does not require a domain; ngrok can use a provider-assigned hostname.

## 1. Understand the names

Suppose your registered domain is `example.dpdns.org` and the subdomain is `gemini.example.dpdns.org`. Authoritative nameservers manage DNS records. Cloudflare Tunnel forwards requests for the public hostname to LDC's local OAuth gateway. No public IP or private CIDR route is required. These hostnames are examples only.

If you already own a suitable domain, skip registration. DigitalPlat FreeDomain is one option; availability, verification, quotas, costs and renewal terms depend on current provider policies.

## 2. Register a domain

1. Sign in to the [DigitalPlat dashboard](https://dash.domain.digitalplat.org/). If the dashboard is unavailable, check the [official DigitalPlat project](https://github.com/DigitalPlatDev/FreeDomain) for its current entry and notices. Read the [registration guide](https://github.com/DigitalPlatDev/FreeDomain/blob/main/documents/tutorial/platform/index.md), then check the desired name and suffix.
2. If registration requires nameservers, first add the full intended domain to [Cloudflare](https://dash.cloudflare.com/), select an appropriate plan and copy every assigned nameserver.
3. Return to DigitalPlat, enter the name, suffix and assigned nameservers, review any charge or quota, then submit. Check domain status and expiration.

If Cloudflare cannot accept the name as a manageable DNS zone, use a supported domain or ngrok. Do not reuse nameservers assigned to a different zone.

## 3. Delegate DNS

For an existing domain, add it in the [Cloudflare dashboard](https://dash.cloudflare.com/) and follow [DNS delegation](https://developers.cloudflare.com/dns/zone-setups/full-setup/setup/). Set assigned nameservers at the registrar or parent-domain provider. Preserve existing DNS records and handle DNSSEC as instructed before switching.

Nameservers are hostnames, not IP or proxy addresses. DigitalPlat handles registration and delegation; Cloudflare manages DNS records. Wait until the zone is Active. If it remains Pending, check the assigned nameservers and the [official troubleshooting guide](https://developers.cloudflare.com/dns/zone-setups/troubleshooting/pending-nameservers/).

## 4. Continue to the tunnel

You do not need an A record pointing to your home public IP. Follow [Gemini setup](setup-gemini.md) to create a Named Tunnel and published application route for the local OAuth gateway. Keep the issuer hostname stable.

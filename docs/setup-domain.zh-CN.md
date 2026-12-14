# Gemini 固定域名、DNS 与子域名

[English](setup-domain.md) · [Gemini 接入](setup-gemini.zh-CN.md)

本指南用于 Cloudflare Named Tunnel。ChatGPT 的 OpenAI Tunnel 不需要这一步；ngrok 也可以使用服务商分配的域名。

## 1. 理解名称

以 `example.dpdns.org` 为注册域名，`gemini.example.dpdns.org` 为子域名。Nameserver（权威 DNS 服务器）负责管理域名记录；Cloudflare Tunnel 将子域名的访问转发至本机 LDC OAuth 网关。这里不需要公网 IP 或 CIDR 子网。示例地址须替换为自己的域名。

已有可管理域名时跳过申请。没有域名可考虑 DigitalPlat FreeDomain；后缀、验证、名额、收费和续期政策以服务商当期页面为准。

## 2. 申请域名

1. 打开 [DigitalPlat 管理后台](https://dash.domain.digitalplat.org/) 注册或登录。若后台无法访问，可从 [DigitalPlat 官方项目](https://github.com/DigitalPlatDev/FreeDomain) 查看最新入口和通知。先阅读 [官方申请指南](https://github.com/DigitalPlatDev/FreeDomain/blob/main/documents/tutorial/platform/index.md)，检查目标名称及后缀是否可用。
2. 如果注册需要 Nameserver，先在 [Cloudflare 后台](https://dash.cloudflare.com/) 添加完整拟申请域名，选择合适套餐，复制 Cloudflare 分配的全部 Nameserver。
3. 返回 DigitalPlat 注册页面，填写名称、后缀及分配的 Nameserver，确认费用或名额要求后提交。核对域名状态和有效期。

若 Cloudflare 不接受该名称为可管理 DNS 区域，选择其他受支持的域名或改用 ngrok，不要填入其他域名的 Nameserver。

## 3. 委派 DNS

已有域名时，在 [Cloudflare 后台](https://dash.cloudflare.com/) 添加域名，按 [DNS 委派教程](https://developers.cloudflare.com/dns/zone-setups/full-setup/setup/) 操作，在域名注册商或上级域管理页面设置 Cloudflare 分配的 Nameserver。若有原网站或 DNSSEC，按官方指南保留原记录并处理 DNSSEC 后再切换。

Nameserver 是主机名，不是本机 IP 或代理地址。DigitalPlat 完成域名注册与 NS 委派；DNS 记录在 Cloudflare 管理。等待域名状态变为 Active。长期 Pending 时检查全部 Nameserver，参阅 [官方排查](https://developers.cloudflare.com/dns/zone-setups/troubleshooting/pending-nameservers/)。

## 4. 下一步

无需提前创建指向家用公网 IP 的 A 记录。按 [Gemini 接入指南](setup-gemini.zh-CN.md) 创建 Named Tunnel 和 Published application route，将子域名转发到本机网关。固定域名用于 Issuer 和 MCP URL，避免频繁更换。

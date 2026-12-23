# Local Desktop Commander v1.2.1 (Stable)

Release date: 2026-12-23  
Channel: `ChatGPT + Gemini Stable` (Windows x64)

## Highlights

- **Built-in ChatGPT Auto Relay & Provider-Specific Adaptive Routing**: Auto mode launches a native Node loopback relay (`management/relay.mjs`) with the bundled `p6` Tunnel (no Python or external beta relay required). Checks the last eligible proxy, Windows system proxy, launch environment, per-provider local HTTP backups (up to 6 per provider, never shared between ChatGPT and Gemini), and optional direct fallback. Guards recovery behind continuous control-plane failure, re-verified route health, and two consecutive idle confirmations; write operations are never auto-replayed. Gemini Host proxy settings apply only to the next Host start and do not alter Cloudflare or browser proxy settings.
- **Per-Provider Setup & Offline Upgrade Hardening**: Setup supports choosing ChatGPT, Gemini, or both (plus incremental add-on), with lockfile/Node/SDK checks, disk-space and offline cache gates, updater allowlist support for `management/relay.mjs`, adaptive component verification, and interrupted upgrade/rollback recovery.
- **Observability & Idle Efficiency**: Fixes JSON `null` parsing and event merging in call observability, and reduces polling frequency when the GUI window is minimized.

## Upgrading from v1.1.1 / v1.2.0

1. Stop the existing installation before upgrading.
2. Verify the ZIP against `LDC-v1.2.1-Windows-x64-SHA256SUMS.txt` and `LDC-v1.2.1-Windows-x64-FILES.sha256`.
3. Extract the new package to a separate directory and run `Upgrade-Existing-LDC-GUI.cmd` from the **new package** (do not overwrite a live installation manually).
4. If migrating from an external beta relay, verify its process and address first, back up settings, stop the ChatGPT channel, save Auto mode, and restart normally. Never add the old relay as its own backup.

## Usage Notes · Adaptive Routes

- Load each provider separately in Network. Enter up to six trusted, running local HTTP endpoints, one per line (e.g. `localhost:8080 Japan`). Labels do not verify exit geography.
- Direct fallback is configurable and may still traverse a system VPN/TUN. Manual pins an endpoint and never silently falls back.

## Verification & Known Limitations (Disclosed)

- **Verified (automated & local gates)**: Unit/regression suites, 300s isolated relay resource check, simulated upstream TLS-timeout route failover, paired local stdio latency comparison, per-provider Setup & add-on, v1.1.1 and v1.2.0 upgrade/rollback/interrupted recovery drills, and 398-file package integrity checks.
- **Verified (live dual-client isolated acceptance, 2026-12-23)**: ChatGPT (built-in Auto relay, no external beta script) and Gemini (independent Cloudflare Named Tunnel + OAuth) both passed discovery/read (**A**), write/read-back/move and bidirectional cross-root rejection (**B**), and keep-alive after closing GUI plus clean shutdown of backend processes (**G**), tested in `Restricted + Terminal` (21 tools) mode.
- **Waived / Not live-tested in this release**: Live mid-session proxy failover (**D**, covered by local fault-injection simulation only), dedicated Terminal command trace item (**C**), TUN toggle/disconnect/sleep-wake (**E**), write-disconnect unknown-outcome drill (**F**), upgrade with live production credentials (**H**), 30-minute dedicated performance matrix, cross-account DPAPI, physical power loss, and non-Named public tunnel providers (Quick / ngrok / External).

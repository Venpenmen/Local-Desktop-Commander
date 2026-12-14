# M7 development handoff

> 历史交接文档：本文记录 M7 初期两条开发线的启动条件和初始状态，不代表当前进度。当前 M7-A、M7-B 已完成；Gemini 网页端四模式真实验收已通过，状态为 BETA / MAINTENANCE ONLY。当前正式版本为 v1.1.1，最新状态以根目录 [ROADMAP](../ROADMAP.md)、[README](../README.md) 及各专项验收记录为准。

Use the shared management API v1 as the starting point for both branches. Read [the management API](management-api.md), [transport contracts](transport-extensions.md) and [management operations](management.md). Use independent worktrees and an isolated profile, runtime and LOCALAPPDATA. Run `node tests/m7-management.mjs` for the management contract and `powershell -ExecutionPolicy Bypass -File scripts/verify.ps1` for isolated engine smoke tests after building. Preserve the release deployment and its process, secrets, Git branch and tag.

## GUI line

Start from `feature/management-gui`. Bind actual and target state separately. Use the JSON child process for all state and mutations, with separate children for polling. Keep the TUI available for credential prompts and recovery. Include launch-in-progress, local readiness, stale configuration, lock conflict and interrupted task states. Never kill an engine merely because the GUI exits.

## Gemini web line

Start from `feature/gemini-web`. First verify the web client's actual integration, authentication, supported transports and security model. Reuse MCP stdio and the public descriptor and settings contracts. Keep connectivity and credentials in a dedicated adapter. Start with an isolated fixture. No Gemini connection is implemented by M7-A.

Both development lines use separate loopback instances. Follow [instance isolation](instance-isolation.md) for setup, verification and shared changes.


## Local checkpoints and shared rules
Read AGENTS.md first. STATE.md and TASKS.md are per-worktree local records, intentionally excluded from public Git; initialize missing copies from the actual branch, current evidence and the relevant GUI/Gemini handoff. Never copy another branch's progress as verified. Keep local snapshots current at every meaningful checkpoint. Shared ROADMAP and CHANGELOG are maintained through develop. New feature worktrees must receive their own checkpoint files before development.

File access is a separate management field. Read [the access handoff](file-access.md) before integrating access controls.

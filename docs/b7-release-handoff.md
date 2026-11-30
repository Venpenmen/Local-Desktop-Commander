# B7 GUI release candidate handoff (2026-11-30)

## Status and lineage

- GUI branch: feature/management-gui, commit 9e1f8c8095dce0737ecf8f15b5964bd6f9055ec7, pushed and local/remote SHA aligned.
- Windows x64 candidate: dist/LocalDC-B7-RC5-Windows-x64.zip, SHA-256 47353B4914864EB4B0DD9A6C13F0D1102EBBC3BA22841B74B76A830BEF095B5D; SHA256SUMS checked. 347 payload files, manifest sourceTreeDirty=false, originCommit matches commit. No release tag or production deployment.
- Package includes WPF GUI, shared management API, engine, OpenAI adapter, first-run / GUI / TUI / migration launchers and offline trusted-hash update script.

## Verified evidence

- RC2 independent complete ZIP extraction and legacy v1.0.0 / v1.0.1 synthetic config migration: test-runtime/b7-acceptance/install-migration-evidence.json, 7/7 including encrypted DPAPI blob transfer, restored modes/roots, injected rollback and untouched old installation.
- RC1 -> RC2 whole-software update: test-runtime/b7-acceptance/b7-update-evidence.json, 8/8. Fixed backslash ZIP directory entry normalization; wrong hash refusal, injected rollback, old executable/config conservation, trustworthy hash update, 346-file real copy and backups.
- RC5 independent extract, read-only FirstRun-GUI.ps1 -CheckOnly full file hash snapshot PASS; management CLI state ok=true/stopped on isolated hosted instance. RC4 isolated npm ci offline installed 533 packages; FirstRun NoGui and repeat preserved config. Manager read-only state/versions/extensions/logs/events/diagnose all PASS.
- GUI Release build 0 errors/0 warnings. GUI E2E 17/17 on isolated local-dev (shared TUI/CLI, real local MCP detection, mode switch, start/stop/restart, close/open). Historical visual 69/69 and MCP 21 relevant to existing local-dev scope, not official RC5 hosted.
- RC5 ZIP hash, required entries, sensitive path scan and source provenance checked. Development scripts committed/pushed on GUI branch; formal/Free/Gemini instances untouched.

## Additional B7.4 real dual-engine acceptance (2026-11-30)

- The existing local v1.0.0 and v1.0.1 release ZIP payloads differ in two upstream built tool files, filesystem.js and edit.js, among 301 dist entries. Both use upstream Desktop Commander 0.3.4; their local-release provenance is known, but not independently attested by an external publisher.
- Converted into managed B5 real engine packages in an isolated fixture: install/verify passed, then real v1.0.0 files 14 → v1.0.1 terminal 21 activation passed with actual MCP calls and reverse version activation passed. Missing SDK failure recovered via UPGRADE_ROLLED_BACK once the real discovery probe completed; an earlier timeout gave RECOVERY_FAILED and was retained as failed evidence.
- Offscreen real GUI version page selected and verified v1.0.1, activated it, verified and rolled back to v1.0.0, and reflected actual state: B7_GUI_REAL_B5_ACTIVATE_ROLLBACK_PASS. Active deletion was refused. The isolated fixture was stopped, returned to p6 and both unused versions removed via original management API after removing regenerable test node_modules, without modifying safety limits. Actual details remain in ignored test-runtime/b7-real-managed-final-20261130.md.

## Unverified mandatory gates

- RC5 hosted four combinations Restricted/Full x Files/Terminal with real transport, actual ChatGPT official L5 tool invocation. Local management and health are not L5.
- End-user GUI onboarding with real Tunnel ID / Runtime Key and production instance migration require user-controlled credentials and explicit maintenance authorization. No real credential changes made.
- B6.5 historical charts, Gemini C6/C7 and automatic online GitHub updating remain deferred by scope, not marked pass.

## NEXT_ACTION

B7.4 isolated real dual-engine lifecycle and GUI activation/rollback are now verified for existing local release sources. Next, validate hosted RC5 independently with real ChatGPT L5 and four access/mode combinations when separately authorized test credentials are available; finish the secure first-run user flow and sign off Stable. Do not retag or modify official installations without authorization. STATE, TASKS and test-runtime remain local and excluded from public Git.

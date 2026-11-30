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

## Unverified mandatory gates

- Genuine second independent trusted real MCP engine artifact with B5 manifest, installation, verify, activate, actual tool call, rollback and removal. Existing v1.0.1 ZIP is not automatically a B5 managed engine package.
- RC5 hosted four combinations Restricted/Full x Files/Terminal with real transport, actual ChatGPT official L5 tool invocation. Local management and health are not L5.
- End-user GUI onboarding with real Tunnel ID / Runtime Key and production instance migration require user-controlled credentials and explicit maintenance authorization. No real credential changes made.
- B6.5 historical charts, Gemini C6/C7 and automatic online GitHub updating remain deferred by scope, not marked pass.

## NEXT_ACTION

Build or acquire independently trusted distinct engine release artifact and run isolated B5 actual lifecycle. Validate hosted RC5 independently with real ChatGPT L5 and four access/mode combinations when authorized credentials are available. Then sign off stable release; do not retag or modify official installations without authorization. STATE, TASKS and test-runtime local only, excluded from public Git.

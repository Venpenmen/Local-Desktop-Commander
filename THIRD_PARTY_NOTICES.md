# Third-party notices

- **Local DC original code:** MIT License, copyright 2026 Venpenmen. The authoritative license text is in the repository-root `LICENSE`.
- **Desktop Commander MCP v0.3.4 / 9a101b17e44577f0baefa4c7120f087881c5cc56:** MIT; original text retained at `engine/upstream/LICENSE`. Local P6 patches are under `engine/patches`.
- **OpenAI tunnel-client v0.0.21:** Apache-2.0; retain `transports/openai/LICENSE`, `NOTICE` and the upstream dependency license report. The installer verifies the official archive SHA-256.
- **@vscode/ripgrep-win32-x64 1.18.0:** license text retained in `engine/ripgrep-LICENSE`; deployment verifies the pinned binary SHA-256.
- **Node/npm production dependencies:** versions are pinned by `engine/upstream/package-lock.json` and `transports/gemini/package-lock.json`. The Windows ZIP does not bundle `node_modules`; dependencies are installed locally from the lockfiles during setup. Their upstream license files remain with the installed packages and are not represented as separately redistributed binaries in this ZIP.

The release archive retains the applicable upstream license and notice files. Local DC's original-code MIT license is not pending; see the root `LICENSE`. Release archives must include this notice and be verified against their published SHA-256.

# B7 Windows GUI candidate installation, migration and update

Release candidate only. The real dual-engine lifecycle, managed activation and GUI reverse rollback have passed isolated local testing. Stable release still requires hosted RC6 official ChatGPT L5 and four access/mode combinations.

## Fresh Windows x64 install
1. Obtain the candidate ZIP and its SHA256SUMS from the same release, verify SHA-256 against the independently trusted publisher's digest, then extract to an ordinary directory outside any Git worktree.
2. Install Node.js 20 or newer. Double-click Setup-LDC-GUI.cmd; dependency installation uses locked production packages. Configure your own authorized directory and existing Tunnel ID. Set the Runtime Key using the secure credential entry inside the GUI, stored under Windows DPAPI for the current account. Do not place secrets in a ZIP or repository.
3. Start-LDC-GUI.cmd starts the WPF GUI. LDC-Manager.cmd retains the PowerShell TUI for recovery, and both manage the same instance. Verify local readiness and perform an actual ChatGPT tool call before treating a hosted installation as operational.
4. FirstRun-GUI.ps1 -CheckOnly performs a strictly read-only preflight and reports if the Node SDK dependencies still need installation. FirstRun-GUI.ps1 -NoGui does initialization without opening the GUI. Reinstall does not replace existing profile or version settings.

## Migrate old v1.0.0/v1.0.1
Stop only the old target installation through its own manager, after identifying ownership. Preserve its backup. On a separate extracted GUI installation, use Migrate-LDC-GUI.cmd "C:\path\to\old\LocalDC". The migration script checks the old registry/instance and copies existing config and encrypted key into a new per-installation scope without deleting the old installation; rejects preconfigured target, symlinks and a running source. It does not migrate live sessions. Complete actual ChatGPT L5 before retiring the previous installation.

## Offline whole-software update
Keep software update distinct from GUI engine-version activation. Stop the specific target instance and close only that target GUI, protect other instances. Run scripts/Update-LDC-GUI.ps1 -Target <absolute-installed-folder> -PackageZip <absolute-new-complete-zip> -ExpectedSha256 <independently-trusted-64-hex-digest> -Accept. Rejects changed ZIP hashes, unsafe ZIP entries, Git worktrees and running target. Stores verified copies of overwritten files under target/upgrade-backups and restores on failure. Keep backup until the new instance has passed local and remote validation. The update script is shipped inside the complete candidate under scripts/.

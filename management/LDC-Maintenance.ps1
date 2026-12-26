#Requires -Version 5.1
Set-StrictMode -Version 2
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Assert-LdcMaintPlainPath([string]$Path) {
    for ($cursor = [IO.Path]::GetFullPath($Path); $cursor; $cursor = Split-Path -Parent $cursor) {
        $entry = Get-Item -LiteralPath $cursor -Force -ErrorAction SilentlyContinue
        if ($entry -and ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'REPARSE_PATH' }
        $prev = Split-Path -Parent $cursor
        if ($prev -eq $cursor) { break }
    }
}

function Get-LdcFileSha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Resolve-LdcSafeRelativePath([string]$Base, [string]$Relative) {
    if ($Relative -cnotmatch '^[A-Za-z0-9._/-]{1,255}$' -or $Relative -match '(^|/)\.\.?(/|$)|//|^[./]' -or $Relative.Contains('\')) {
        throw 'UNSAFE_ZIP_PATH'
    }
    $abs = [IO.Path]::GetFullPath((Join-Path $Base $Relative.Replace('/', [IO.Path]::DirectorySeparatorChar)))
    $prefix = [IO.Path]::GetFullPath($Base).TrimEnd([char]92) + [IO.Path]::DirectorySeparatorChar
    if (!$abs.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'PATH_ESCAPE' }
    Assert-LdcMaintPlainPath $abs
    return $abs
}

function Get-LdcReleaseSpec {
    @{
        PrivatePathRegex = '(?i)(^|/)(?:runtime|node_modules|credentials|test-runtime|\.git)(/|$)|(?i)(^|/)(?:gemini\.initialized|claude\.initialized|profile\.local\.yaml|allowed-root\.txt|access-mode\.txt|versions\.json|instance\.local\.json|.*\.dpapi|.*\.env)$'
        AllowedPathRegex = '^(?:GUI/|engine/(?:upstream/|ripgrep/|ripgrep-LICENSE$|stdio\.mjs$|LocalDC\.ps1$)|management/(?:relay\.mjs$|release-signature\.mjs$|release-signing-pub\.pem$|[A-Za-z0-9.-]+\.ps1$|versions\.example\.json$)|transports/openai/|transports/gemini/(?:[A-Za-z0-9_-]+\.mjs|(?:package|package-lock|manifest)\.json)|transports/remote-mcp/profiles/[A-Za-z0-9_-]+\.mjs$|transports/claude/manifest\.json$|scripts/|docs/|README(?:\.zh-CN)?\.md$|LICENSE$|SECURITY\.md$|THIRD_PARTY_NOTICES\.md$|(?:B7-RC-MANIFEST|LDC-RELEASE-MANIFEST(?:\.sig)?)\.json$|(?:Setup|Start|Migrate|Update|Upgrade-Existing|LDC-Manager)[A-Za-z0-9-]*\.cmd$)'
        RequiredFiles    = @(
            'GUI/LocalDC.Gui.exe',
            'management/LDC-CLI.ps1',
            'management/LDC-Maintenance.ps1',
            'management/release-signature.mjs',
            'management/relay.mjs',
            'management/LDC-Routes.ps1',
            'management/LDC-RouteControl.ps1',
            'management/LDC-Core.ps1',
            'management/LDC-Protocol.ps1',
            'management/LDC-Claude.ps1',
            'management/LDC-Installation.ps1',
            'management/LDC-Verify.ps1',
            'engine/stdio.mjs',
            'engine/upstream/dist/index.js',
            'transports/gemini/host.mjs',
            'transports/remote-mcp/profiles/gemini.mjs',
            'transports/remote-mcp/profiles/claude.mjs',
            'transports/claude/manifest.json',
            'scripts/FirstRun-GUI.ps1'
        )
        RetiredFiles     = @(
            @{ path = 'docs/RELEASE-NOTES-v1.1.1.md'; sha256 = '71E1BBEC724774AE697BC5E520B13D776E5B20267CCAF2EAE918298A8C9DA664' },
            @{ path = 'docs/RELEASE-NOTES-v1.2.0.md'; sha256 = '6F79398DCD41D74F4FD1EA484D076E740F46ABC9A685C1175E47C8A486C00EDA' },
            @{ path = 'docs/RELEASE-NOTES-v1.2.1.md'; sha256 = 'AECD9C0138634FA88B4B8E4792C1DBE8E56D4BFBB1303856DD97377CA17FC61B' },
            @{ path = 'docs/RELEASE-NOTES-v1.2.2.md'; sha256 = '03AD21D0AA7F5E6BE9E529373807F5B74F01581E69E3C92C8804B50B57131F17' },
            @{ path = 'docs/RELEASE-NOTES-v1.2.3.md'; sha256 = '0E56901DFD9604D154E675150C9F156A3AC1570A639D66E198D065C4D0FA754E' },
            @{ path = 'docs/RELEASE-NOTES-v1.2.4.md'; sha256 = '6C33A1440DA677EA8CF7FF269D55A6DB9DF9698DEE89324B612E73B8DC760E5B' }
        )
    }
}

function Assert-LdcInstallStopped([string]$Target) {
    $norm = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    $exe = Join-Path $norm 'transports/openai/bin/tunnel-client.exe'
    $gui = Join-Path $norm 'GUI/LocalDC.Gui.exe'
    $geminiHost = Join-Path $norm 'transports/gemini/host.mjs'
    $manager = Join-Path $norm 'management/LDC.ps1'

    $live = @(Get-CimInstance Win32_Process | Where-Object {
        $_.ExecutablePath -eq $exe -or $_.ExecutablePath -eq $gui -or
        ($_.Name -eq 'node.exe' -and $_.CommandLine -and $_.CommandLine.IndexOf($geminiHost, [StringComparison]::OrdinalIgnoreCase) -ge 0)
    })
    $workers = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object {
        $_.CommandLine -and $_.CommandLine.IndexOf($manager, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and $_.CommandLine -match '(?i)-Action\s+"?Launch'
    })
    if ($live.Count -or $workers.Count) { throw 'INSTALL_RUNNING' }
}

function Get-LdcUserStateSnapshot([string]$Target) {
    $snapshot = @{}
    $fixedFiles = @(
        'engine/allowed-root.txt',
        'engine/profile.local.yaml',
        'engine/access-mode.txt',
        'management/gemini.initialized',
        'management/claude.initialized',
        'management/runtime/selection.json'
    )
    foreach ($rel in $fixedFiles) {
        $abs = Resolve-LdcSafeRelativePath $Target $rel
        if ([IO.File]::Exists($abs)) {
            $fi = Get-Item -LiteralPath $abs -Force
            $snapshot[$rel] = @{ length = [long]$fi.Length; sha256 = (Get-LdcFileSha256 $abs) }
        }
    }
    $targetRoot = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    $prefixLen = $targetRoot.Length + 1
    foreach ($prov in @('gemini', 'claude')) {
        $provDir = Join-Path $targetRoot "management/runtime/$prov"
        if (!(Test-Path -LiteralPath $provDir -PathType Container)) { continue }
        foreach ($item in (Get-ChildItem -LiteralPath $provDir -File -Recurse -Force -ErrorAction SilentlyContinue)) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($item.Name -match '(?i)(\.dpapi$|^target\.json$|^proxy\.json$|^tunnel\.json$)') {
                $relKey = $item.FullName.Substring($prefixLen).Replace('\', '/')
                $snapshot[$relKey] = @{ length = [long]$item.Length; sha256 = (Get-LdcFileSha256 $item.FullName) }
            }
        }
    }
    return $snapshot
}

function Assert-LdcUserStatePreserved([string]$Target, [hashtable]$Snapshot) {
    $targetRoot = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    foreach ($rel in $Snapshot.Keys) {
        $abs = [IO.Path]::GetFullPath((Join-Path $targetRoot $rel.Replace('/', [IO.Path]::DirectorySeparatorChar)))
        if (![IO.File]::Exists($abs)) { throw ('USER_CONFIG_LOST: ' + $rel) }
        $fi = Get-Item -LiteralPath $abs -Force
        if ([long]$fi.Length -ne $Snapshot[$rel].length -or (Get-LdcFileSha256 $abs) -cne $Snapshot[$rel].sha256) {
            throw ('USER_CONFIG_CHANGED: ' + $rel)
        }
    }
}

function Test-LdcManifestSignature {
    param(
        [Parameter(Mandatory = $true)][string]$StageDir,
        [string]$PublicKeyPath,
        [switch]$RequireSignature,
        [switch]$RequireFilesMap
    )
    $manifestPath = Join-Path $StageDir 'LDC-RELEASE-MANIFEST.json'
    $sigPath = Join-Path $StageDir 'LDC-RELEASE-MANIFEST.sig.json'
    $hasSig = [IO.File]::Exists($sigPath)
    if ($RequireSignature -and !$hasSig) { throw 'MANIFEST_SIGNATURE_MISSING' }
    if ($RequireFilesMap -and ![IO.File]::Exists($manifestPath)) { throw 'MANIFEST_MISSING' }

    if ($hasSig) {
        if (!$PublicKeyPath) {
            $candidatePub = Join-Path $StageDir 'management/release-signing-pub.pem'
            if ([IO.File]::Exists($candidatePub)) { $PublicKeyPath = $candidatePub }
        }
        if (!$PublicKeyPath -or ![IO.File]::Exists($PublicKeyPath)) { throw 'SIGNING_PUBLIC_KEY_MISSING' }
        $helper = Join-Path $StageDir 'management/release-signature.mjs'
        if (![IO.File]::Exists($helper)) {
            $helper = Join-Path $PSScriptRoot 'release-signature.mjs'
        }
        $node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
        $out = & $node $helper --verify $manifestPath --sig $sigPath --pub $PublicKeyPath
        if ($LASTEXITCODE -ne 0 -or ($out -join "`n") -notmatch 'SIGNATURE_VALID') {
            throw 'MANIFEST_SIGNATURE_INVALID'
        }
    }

    if ([IO.File]::Exists($manifestPath)) {
        $manifest = [IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json
        if ($manifest.PSObject.Properties['files'] -and $manifest.files) {
            $registered = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
            foreach ($prop in $manifest.files.PSObject.Properties) {
                $rel = [string]$prop.Name
                $null = $registered.Add($rel)
                $expectedHash = ([string]$prop.Value).ToLowerInvariant()
                $filePath = Resolve-LdcSafeRelativePath $StageDir $rel
                if (![IO.File]::Exists($filePath)) { throw ('MANIFEST_FILE_MISSING: ' + $rel) }
                if ((Get-LdcFileSha256 $filePath) -cne $expectedHash) { throw ('MANIFEST_FILE_HASH_MISMATCH: ' + $rel) }
            }
            if ($RequireFilesMap -and $registered.Count -eq 0) { throw 'MANIFEST_FILES_MISSING' }
            $stageRoot = [IO.Path]::GetFullPath($StageDir).TrimEnd([char]92)
            $prefixLen = $stageRoot.Length + 1
            foreach ($item in (Get-ChildItem -LiteralPath $stageRoot -File -Recurse -Force)) {
                $rel = $item.FullName.Substring($prefixLen).Replace('\', '/')
                if ($rel -in 'LDC-RELEASE-MANIFEST.json', 'LDC-RELEASE-MANIFEST.sig.json') { continue }
                if ($rel -match '(?i)(^|/)node_modules(/|$)') { continue }
                if (!$registered.Contains($rel)) {
                    throw ('UNREGISTERED_MANIFEST_FILE: ' + $rel)
                }
            }
        } elseif ($RequireFilesMap) {
            throw 'MANIFEST_FILES_MISSING'
        }
    }
}

function Read-LdcValidatedZipEntries([string]$ZipPath, [string]$BaseForSafetyCheck) {
    $spec = Get-LdcReleaseSpec
    $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    $entries = @()
    try {
        if ($archive.Entries.Count -lt 25 -or $archive.Entries.Count -gt 2000) { throw 'INVALID_PACKAGE' }
        $seen = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $bytes = [long]0
        foreach ($e in $archive.Entries) {
            $rel = $e.FullName.Replace('\', '/')
            if ($rel.EndsWith('/')) { continue }
            if ($rel -match $spec.PrivatePathRegex) { throw 'PRIVATE_PATH_IN_UPDATE' }
            if ($rel -notmatch $spec.AllowedPathRegex) { throw ('UNEXPECTED_UPDATE_PATH: ' + $rel) }
            if (!$seen.Add($rel)) { throw 'DUPLICATE_ENTRY' }
            if ((($e.ExternalAttributes -shr 16) -band 0xF000) -eq 0xA000) { throw 'SYMLINK_NOT_ALLOWED' }
            $bytes += [long]$e.Length
            if ($bytes -gt 4294967296L -or ([long]$e.CompressedLength -gt 0 -and [long]$e.Length -gt 1500L * [long]$e.CompressedLength)) {
                throw 'PACKAGE_TOO_LARGE'
            }
            $null = Resolve-LdcSafeRelativePath $BaseForSafetyCheck $rel
            $entries += [pscustomobject]@{ entry = $e; rel = $rel; sha256 = $null }
        }
        return [pscustomobject]@{
            Archive = $archive
            Entries = $entries
            Seen    = $seen
            Bytes   = $bytes
        }
    } catch {
        $archive.Dispose()
        throw
    }
}

function Get-LdcShortcutRoot([string]$Arguments) {
    if ([string]::IsNullOrWhiteSpace($Arguments)) { return $null }
    $raw = $null
    if ($Arguments -match '(?i)--root\s+"([^"]+)"') { $raw = $Matches[1] }
    elseif ($Arguments -match '(?i)--root\s+(\S+)') { $raw = $Matches[1] }
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    try { return [IO.Path]::GetFullPath($raw).TrimEnd([char]92) } catch { return $null }
}

function Test-LdcShortcutMatchesTarget($Shortcut, [string]$TargetRoot) {
    $norm = [IO.Path]::GetFullPath($TargetRoot).TrimEnd([char]92)
    $expectedExe = Join-Path $norm 'GUI\LocalDC.Gui.exe'
    $t = [string]$Shortcut.TargetPath
    $argRoot = Get-LdcShortcutRoot ([string]$Shortcut.Arguments)
    $matchesExe = ($t -and [string]::Equals([IO.Path]::GetFullPath($t), $expectedExe, [StringComparison]::OrdinalIgnoreCase))
    $matchesRoot = ($argRoot -and [string]::Equals($argRoot, $norm, [StringComparison]::OrdinalIgnoreCase))
    return ($matchesExe -or $matchesRoot)
}

function Invoke-LdcShellIconRefresh {
    try {
        if (-not ('LdcShellNotify' -as [type])) {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class LdcShellNotify {
    [DllImport("shell32.dll")]
    public static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
}
"@ -ErrorAction Stop
        }
        [LdcShellNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)
    } catch {
        # Best-effort Explorer icon cache refresh; never fail maintenance.
    }
}

function Update-LdcExistingShortcutIcons {
    param([Parameter(Mandatory = $true)][string]$Target)
    $norm = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    $guiExe = Join-Path $norm 'GUI\LocalDC.Gui.exe'
    $shell = New-Object -ComObject WScript.Shell
    $desktopDir = [Environment]::GetFolderPath('Desktop')
    $startDir = Join-Path ([Environment]::GetFolderPath('Programs')) 'Local Desktop Commander'
    $candidates = @()
    if (Test-Path -LiteralPath $desktopDir -PathType Container) {
        $candidates += @(Get-ChildItem -LiteralPath $desktopDir -Filter 'Local Desktop Commander*.lnk' -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
    }
    if (Test-Path -LiteralPath $startDir -PathType Container) {
        $candidates += @(Get-ChildItem -LiteralPath $startDir -Filter 'Local Desktop Commander*.lnk' -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
    }
    $updated = 0
    foreach ($lnkPath in $candidates) {
        if (!(Test-Path -LiteralPath $lnkPath -PathType Leaf)) { continue }
        try {
            $s = $shell.CreateShortcut($lnkPath)
            if (Test-LdcShortcutMatchesTarget $s $norm) {
                $s.IconLocation = "$guiExe,0"
                $s.Save()
                $updated++
                Write-Output ('SHORTCUT_ICON_REFRESHED ' + $lnkPath)
            }
        } catch {
            Write-Warning ('SHORTCUT_ICON_REFRESH_FAILED: ' + $lnkPath)
        }
    }
    Invoke-LdcShellIconRefresh
    if ($updated -gt 0) { Write-Output ('SHORTCUT_ICONS_REFRESHED count=' + $updated) }
}

function Set-LdcShortcuts {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [switch]$Desktop,
        [switch]$StartMenu
    )
    $norm = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    $leaf = Split-Path -Leaf $norm
    $guiExe = Join-Path $norm 'GUI\LocalDC.Gui.exe'
    $argsStr = '--root "' + $norm + '"'
    $shell = New-Object -ComObject WScript.Shell
    $targets = @()
    if ($Desktop) { $targets += [pscustomobject]@{ Dir = [Environment]::GetFolderPath('Desktop'); Base = 'Local Desktop Commander' } }
    if ($StartMenu) {
        $dir = Join-Path ([Environment]::GetFolderPath('Programs')) 'Local Desktop Commander'
        $null = [IO.Directory]::CreateDirectory($dir)
        $targets += [pscustomobject]@{ Dir = $dir; Base = 'Local Desktop Commander' }
    }
    foreach ($entry in $targets) {
        $lnkPath = Join-Path $entry.Dir ($entry.Base + '.lnk')
        if (Test-Path -LiteralPath $lnkPath -PathType Leaf) {
            $existing = $shell.CreateShortcut($lnkPath)
            if (!(Test-LdcShortcutMatchesTarget $existing $norm)) {
                $lnkPath = Join-Path $entry.Dir ($entry.Base + ' (' + $leaf + ').lnk')
                Write-Output ('SHORTCUT_DISAMBIGUATED ' + $lnkPath)
            }
        }
        $s = $shell.CreateShortcut($lnkPath)
        $s.TargetPath = $guiExe
        $s.Arguments = $argsStr
        $s.WorkingDirectory = $norm
        $s.IconLocation = "$guiExe,0"
        $s.Description = 'Local Desktop Commander (' + $leaf + ')'
        $s.Save()
        Write-Output ('SHORTCUT_CREATED ' + $lnkPath)
    }
    Invoke-LdcShellIconRefresh
}

function Remove-LdcShortcuts {
    param([Parameter(Mandatory = $true)][string]$Target)
    $norm = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    $shell = New-Object -ComObject WScript.Shell
    $desktopDir = [Environment]::GetFolderPath('Desktop')
    $startDir = Join-Path ([Environment]::GetFolderPath('Programs')) 'Local Desktop Commander'
    $candidates = @()
    if (Test-Path -LiteralPath $desktopDir -PathType Container) {
        $candidates += @(Get-ChildItem -LiteralPath $desktopDir -Filter 'Local Desktop Commander*.lnk' -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
    }
    if (Test-Path -LiteralPath $startDir -PathType Container) {
        $candidates += @(Get-ChildItem -LiteralPath $startDir -Filter 'Local Desktop Commander*.lnk' -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
    }
    foreach ($lnkPath in $candidates) {
        if (!(Test-Path -LiteralPath $lnkPath -PathType Leaf)) { continue }
        try {
            $s = $shell.CreateShortcut($lnkPath)
            if (Test-LdcShortcutMatchesTarget $s $norm) {
                Remove-Item -LiteralPath $lnkPath -Force -ErrorAction SilentlyContinue
                Write-Output ('SHORTCUT_REMOVED ' + $lnkPath)
            } else {
                Write-Output ('SHORTCUT_PRESERVED_OTHER_INSTANCE ' + $lnkPath)
            }
        } catch {
            Write-Warning ('SHORTCUT_CHECK_FAILED: ' + $lnkPath)
        }
    }
    if ((Test-Path -LiteralPath $startDir -PathType Container) -and @(Get-ChildItem -LiteralPath $startDir -Force -ErrorAction SilentlyContinue).Count -eq 0) {
        Remove-Item -LiteralPath $startDir -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-LdcOfflineUpgrade {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [Parameter(Mandatory = $true)][string]$PackageZip,
        [Parameter(Mandatory = $true)][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ExpectedSha256,
        [switch]$Accept,
        [switch]$RequireSignature,
        [string]$PublicKeyPath,
        [int]$TestFailAfterFiles = 0
    )
    $spec = Get-LdcReleaseSpec
    $targetRoot = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    $zipPath = [IO.Path]::GetFullPath($PackageZip)
    Assert-LdcMaintPlainPath $targetRoot
    Assert-LdcMaintPlainPath $zipPath

    $installHelper = Join-Path $PSScriptRoot 'LDC-Installation.ps1'
    . $installHelper
    $guard = Enter-LdcMaintenance $targetRoot
    try {
        $journal = Join-Path $targetRoot '.ldc-maintenance.json'
        Assert-LdcMaintPlainPath $journal
        $name = ''
        $backup = ''
        function Save-Phase([string]$phase) {
            $tmp = $journal + '.' + [guid]::NewGuid().ToString('N')
            $data = @{ id = $name; phase = $phase; package = $ExpectedSha256 } | ConvertTo-Json
            [IO.File]::WriteAllText($tmp, $data)
            if ([IO.File]::Exists($journal)) {
                [IO.File]::Replace($tmp, $journal, ($tmp + '.prev'))
                [IO.File]::Delete($tmp + '.prev')
            } else {
                [IO.File]::Move($tmp, $journal)
            }
        }
        function Restore-Install {
            Save-Phase 'ROLLING_BACK'
            try {
                $list = Resolve-LdcSafeRelativePath $backup 'backup-manifest.json'
                foreach ($row in ([IO.File]::ReadAllText($list) | ConvertFrom-Json)) {
                    $dest = Resolve-LdcSafeRelativePath $targetRoot $row.rel
                    $old = Resolve-LdcSafeRelativePath $backup $row.rel
                    if ($row.modules) {
                        if ($row.rel -notin 'engine/upstream/node_modules', 'transports/gemini/node_modules') { throw 'INVALID_MODULE_PATH' }
                        if ([IO.Directory]::Exists($old) -or !$row.existed) {
                            if ([IO.Directory]::Exists($dest)) { [IO.Directory]::Move($dest, ($dest + '.failed-' + [guid]::NewGuid().ToString('N'))) }
                            if ($row.existed) { [IO.Directory]::Move($old, $dest) }
                        }
                    } elseif ($row.existed) {
                        if ($row.PSObject.Properties['retired'] -and [IO.File]::Exists($dest)) { continue }
                        if ((Get-LdcFileSha256 $old) -cne $row.oldSha) { throw 'INVALID_BACKUP' }
                        if (![IO.File]::Exists($dest) -or (Get-LdcFileSha256 $dest) -cne $row.oldSha) { [IO.File]::Copy($old, $dest, $true) }
                        if ((Get-LdcFileSha256 $dest) -cne $row.oldSha) { throw 'RESTORE_SHA_MISMATCH' }
                    } elseif ([IO.File]::Exists($dest)) {
                        [IO.File]::Delete($dest)
                    }
                }
                [IO.File]::Delete($journal)
            } catch {
                Save-Phase 'RECOVERY_REQUIRED'
                throw "RECOVERY_FAILED: $_"
            }
        }

        if (!(Test-Path -LiteralPath $targetRoot -PathType Container) -or
            (Test-Path -LiteralPath (Join-Path $targetRoot '.git')) -or
            (Test-Path -LiteralPath (Join-Path $targetRoot 'management/instance.local.json')) -or
            !(Test-Path -LiteralPath (Join-Path $targetRoot 'GUI/LocalDC.Gui.exe')) -or
            !(Test-Path -LiteralPath (Join-Path $targetRoot 'management/LDC-CLI.ps1'))) {
            throw 'UNSUPPORTED_INSTALL'
        }
        if (!(Test-Path -LiteralPath $zipPath -PathType Leaf) -or (Get-Item -LiteralPath $zipPath).Length -gt 2147483648L -or
            (Get-LdcFileSha256 $zipPath) -cne $ExpectedSha256.ToLowerInvariant()) {
            throw 'PACKAGE_SHA_MISMATCH'
        }
        Assert-LdcInstallStopped $targetRoot

        if ([IO.File]::Exists($journal)) {
            $pending = [IO.File]::ReadAllText($journal) | ConvertFrom-Json
            if ($pending.id -cnotmatch '^[a-f0-9]{32}$' -or $pending.package -ne $ExpectedSha256) { throw 'ORIGINAL_UPDATE_PACKAGE_REQUIRED' }
            $name = $pending.id
            $backup = Join-Path $targetRoot ('upgrade-backups/b7-' + $name)
            Assert-LdcMaintPlainPath $backup
            if (!$Accept -and (Read-Host 'Recover interrupted update? Type Y') -cne 'Y') { throw 'RECOVERY_CANCELLED' }
            if ($pending.phase -in 'APPLYING', 'VERIFYING', 'ROLLING_BACK', 'RECOVERY_REQUIRED') { Restore-Install }
            elseif ($pending.phase -in 'PRECHECK', 'STAGED', 'BACKED_UP', 'COMMITTED') { [IO.File]::Delete($journal) }
            else { throw 'INVALID_TRANSACTION' }
            Write-Output 'RECOVERY_COMPLETE: check installed version before attempting another update'
            return
        }

        $pkg = Read-LdcValidatedZipEntries $zipPath $targetRoot
        $entries = $pkg.Entries
        $seen = $pkg.Seen
        $bytes = $pkg.Bytes
        try {
            if (!$seen.Contains('GUI/LocalDC.Gui.exe') -or !$seen.Contains('management/LDC-CLI.ps1')) { throw 'REQUIRED_FILE_MISSING' }
            if (!$Accept -and (Read-Host 'Confirm stopped installation upgrade? Type Y') -cne 'Y') {
                Write-Output 'UPGRADE_CANCELLED'
                return
            }
            $name = [guid]::NewGuid().ToString('N')
            $stage = Join-Path $targetRoot ('.ldc-stage-' + $name.Substring(0, 12))
            $backup = Join-Path $targetRoot ('upgrade-backups/b7-' + $name)
            Assert-LdcMaintPlainPath $stage
            Assert-LdcMaintPlainPath $backup
            $null = [IO.Directory]::CreateDirectory($stage)
            $null = [IO.Directory]::CreateDirectory($backup)
            $records = New-Object 'Collections.Generic.List[object]'
            $changed = $false
            try {
                if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($targetRoot)).AvailableFreeSpace -lt (2 * $bytes + 512MB)) {
                    throw 'INSUFFICIENT_SPACE'
                }
                Save-Phase 'PRECHECK'
                foreach ($row in $entries) {
                    $tmp = Resolve-LdcSafeRelativePath $stage $row.rel
                    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $tmp))
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($row.entry, $tmp, $false)
                    $row.sha256 = Get-LdcFileSha256 $tmp
                }
                Test-LdcManifestSignature -StageDir $stage -PublicKeyPath $PublicKeyPath -RequireSignature:$RequireSignature -RequireFilesMap
                $publicManifest = Join-Path $stage 'LDC-RELEASE-MANIFEST.json'
                $releaseVersion = if (Test-Path -LiteralPath $publicManifest) {
                    [string](([IO.File]::ReadAllText($publicManifest) | ConvertFrom-Json).version)
                } else { '' }
                $guiStage = Join-Path $stage 'GUI/LocalDC.Gui.exe'
                if ($releaseVersion -notmatch '^\d+\.\d+\.\d+$' -or [Diagnostics.FileVersionInfo]::GetVersionInfo($guiStage).FileVersion -ne ($releaseVersion + '.0')) {
                    throw 'UNSUPPORTED_TARGET_VERSION'
                }
                $release = [IO.File]::ReadAllText($publicManifest) | ConvertFrom-Json
                foreach ($required in $spec.RequiredFiles) {
                    if (!$seen.Contains($required)) { throw ('INCOMPLETE_RELEASE_PACKAGE: ' + $required) }
                }
                if ($release.product -ne 'Local Desktop Commander' -or $release.GUI -ne 'win-x64/self-contained') {
                    throw 'UNSUPPORTED_PACKAGE'
                }
                $existingManifest = Resolve-LdcSafeRelativePath $targetRoot 'LDC-RELEASE-MANIFEST.json'
                if ([IO.File]::Exists($existingManifest)) {
                    $installed = [IO.File]::ReadAllText($existingManifest) | ConvertFrom-Json
                    if ([version]$installed.version -gt [version]$releaseVersion) { throw 'DOWNGRADE_REFUSED' }
                }
                $dirs = @('engine/upstream')
                $preserve = Get-LdcUserStateSnapshot $targetRoot
                if ((Test-Path -LiteralPath (Join-Path $targetRoot 'management/gemini.initialized')) -or
                    (Test-Path -LiteralPath (Join-Path $targetRoot 'management/claude.initialized')) -or
                    (Test-Path -LiteralPath (Join-Path $targetRoot 'transports/gemini/node_modules'))) {
                    $dirs += 'transports/gemini'
                }
                foreach ($d in $dirs) { Install-LdcModules (Resolve-LdcSafeRelativePath $stage $d) }
                Save-Phase 'STAGED'

                $relReg = 'management/versions.json'
                $registry = Resolve-LdcSafeRelativePath $targetRoot $relReg
                if (!(Test-Path -LiteralPath $registry -PathType Leaf)) { throw 'VERSION_REGISTRY_MISSING' }
                $settings = [IO.File]::ReadAllText($registry) | ConvertFrom-Json
                $p6 = @($settings.versions | Where-Object { $_.id -eq 'p6' })
                if ($p6.Count -ne 1 -or $p6[0].directory -ne 'engine' -or $p6[0].launcher -ne 'LocalDC.ps1') {
                    throw 'UNSUPPORTED_VERSION_REGISTRY'
                }
                $p6[0].label = 'Local DC v' + $releaseVersion
                $p6[0].status = 'Windows GUI 三端版'
                $tmpReg = Resolve-LdcSafeRelativePath $stage $relReg
                [IO.File]::WriteAllText($tmpReg, ($settings | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
                $entries += [pscustomobject]@{ entry = $null; rel = $relReg; sha256 = (Get-LdcFileSha256 $tmpReg) }

                $retiring = @()
                if ($release.PSObject.Properties['retiredFiles']) {
                    foreach ($item in $release.retiredFiles) {
                        $rel = [string]$item.path
                        if ($rel -cnotmatch '^docs/RELEASE-NOTES-v[0-9]+\.[0-9]+\.[0-9]+\.md$' -or $seen.Contains($rel)) { throw 'INVALID_RETIREMENT' }
                        $dest = Resolve-LdcSafeRelativePath $targetRoot $rel
                        if (![IO.File]::Exists($dest)) { continue }
                        if ((Get-LdcFileSha256 $dest) -ne $item.sha256.ToLowerInvariant()) {
                            Write-Warning 'Preserving locally changed historical release notes'
                            continue
                        }
                        $prior = Resolve-LdcSafeRelativePath $backup $rel
                        $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $prior))
                        [IO.File]::Copy($dest, $prior, $false)
                        if ((Get-LdcFileSha256 $prior) -ne $item.sha256.ToLowerInvariant()) { throw 'RETIREMENT_BACKUP_FAILED' }
                        $records.Add([pscustomobject]@{ rel = $rel; modules = $false; existed = $true; oldSha = $item.sha256.ToLowerInvariant(); retired = $true })
                        $retiring += $item
                    }
                }

                $written = 0
                foreach ($row in $entries) {
                    $dest = Resolve-LdcSafeRelativePath $targetRoot $row.rel
                    $prior = Resolve-LdcSafeRelativePath $backup $row.rel
                    $exists = Test-Path -LiteralPath $dest -PathType Leaf
                    if ($exists) {
                        $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $prior))
                        [IO.File]::Copy($dest, $prior, $false)
                        $oldHash = Get-LdcFileSha256 $dest
                        if ((Get-LdcFileSha256 $prior) -cne $oldHash) { throw 'BACKUP_HASH_MISMATCH' }
                    } else { $oldHash = $null }
                    $records.Add([pscustomobject]@{ rel = $row.rel; modules = $false; existed = $exists; oldSha = $oldHash })
                }
                foreach ($d in $dirs) {
                    $rel = $d + '/node_modules'
                    $dest = Resolve-LdcSafeRelativePath $targetRoot $rel
                    $records.Add([pscustomobject]@{ rel = $rel; modules = $true; existed = [IO.Directory]::Exists($dest) })
                }
                $recordPath = Join-Path $backup 'backup-manifest.json'
                [IO.File]::WriteAllText($recordPath, ($records | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
                Save-Phase 'BACKED_UP'

                Assert-LdcInstallStopped $targetRoot
                Save-Phase 'APPLYING'
                $changed = $true
                foreach ($row in $entries) {
                    $dest = Resolve-LdcSafeRelativePath $targetRoot $row.rel
                    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $dest))
                    [IO.File]::Copy((Resolve-LdcSafeRelativePath $stage $row.rel), $dest, $true)
                    if ((Get-LdcFileSha256 $dest) -cne $row.sha256) { throw 'UPDATED_FILE_HASH_MISMATCH' }
                    $written++
                    if ($TestFailAfterFiles -gt 0 -and $written -ge $TestFailAfterFiles) { throw 'INJECTED_UPDATE_FAILURE' }
                }
                foreach ($d in $dirs) {
                    $rel = $d + '/node_modules'
                    $dest = Resolve-LdcSafeRelativePath $targetRoot $rel
                    $old = Resolve-LdcSafeRelativePath $backup $rel
                    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $old))
                    if ([IO.Directory]::Exists($dest)) { [IO.Directory]::Move($dest, $old) }
                    [IO.Directory]::Move((Resolve-LdcSafeRelativePath $stage $rel), $dest)
                }
                foreach ($item in $retiring) {
                    $dest = Resolve-LdcSafeRelativePath $targetRoot $item.path
                    if ((Get-LdcFileSha256 $dest) -ne $item.sha256.ToLowerInvariant()) { throw 'RETIREMENT_CHANGED' }
                    [IO.File]::Delete($dest)
                }

                Save-Phase 'VERIFYING'
                foreach ($d in $dirs) { if (!(Test-LdcModules (Resolve-LdcSafeRelativePath $targetRoot $d))) { throw 'MODULE_VERIFY_FAILED' } }
                $gui = Join-Path $targetRoot 'GUI/LocalDC.Gui.exe'
                if ([Diagnostics.FileVersionInfo]::GetVersionInfo($gui).FileVersion -ne ($releaseVersion + '.0')) { throw 'VERSION_MISMATCH' }
                . (Join-Path $PSScriptRoot 'LDC-Verify.ps1')
                Invoke-LdcManagementVerification $targetRoot (Resolve-LdcSafeRelativePath $backup 'verification.jsonl')
                Assert-LdcUserStatePreserved $targetRoot $preserve
                Save-Phase 'COMMITTED'
                $changed = $false
                try {
                    if ([IO.File]::Exists($journal)) { [IO.File]::Delete($journal) }
                } catch {
                    Write-Warning ('POST_COMMIT_CLEANUP_WARNING: ' + $_)
                }
                try {
                    if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
                } catch {
                    Write-Warning ('POST_COMMIT_CLEANUP_WARNING: ' + $_)
                }
                try {
                    Update-LdcExistingShortcutIcons -Target $targetRoot
                } catch {
                    Write-Warning ('POST_COMMIT_ICON_REFRESH_WARNING: ' + $_)
                }
                Write-Output ('B7_SOFTWARE_UPDATE_PASS files=' + $written + ' version=' + $releaseVersion)
            } catch {
                if ($changed) {
                    try { Restore-Install } catch { Write-Warning $_ }
                } else {
                    if ([IO.File]::Exists($journal)) { [IO.File]::Delete($journal) }
                }
                if ([IO.Directory]::Exists($stage)) { try { [IO.Directory]::Delete($stage, $true) } catch { } }
                throw
            }
        } finally {
            $pkg.Archive.Dispose()
        }
    } finally {
        $guard.ReleaseMutex()
        $guard.Dispose()
    }
}

function Invoke-LdcFreshInstall {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [Parameter(Mandatory = $true)][string]$PackageZip,
        [string]$ExpectedSha256,
        [string[]]$Providers = @('chatgpt', 'gemini', 'claude'),
        [switch]$CreateDesktopShortcut,
        [switch]$CreateStartMenuShortcut,
        [switch]$SkipDependencyInstall,
        [switch]$TestFailDuringCommit
    )
    $targetRoot = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    $zipPath = [IO.Path]::GetFullPath($PackageZip)
    Assert-LdcMaintPlainPath $targetRoot
    Assert-LdcMaintPlainPath $zipPath

    if ((Test-Path -LiteralPath (Join-Path $targetRoot '.git'))) { throw 'REFUSE_GIT_WORKTREE' }
    if (!(Test-Path -LiteralPath $zipPath -PathType Leaf)) { throw 'PACKAGE_NOT_FOUND' }
    if ($ExpectedSha256 -and (Get-LdcFileSha256 $zipPath) -cne $ExpectedSha256.ToLowerInvariant()) { throw 'PACKAGE_SHA_MISMATCH' }

    $node = Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $ver = & $node.Source --version
    if ($LASTEXITCODE -ne 0 -or $ver -notmatch '^v(\d+)\.' -or [int]$Matches[1] -lt 20) { throw 'NODE_VERSION_UNSUPPORTED' }

    . (Join-Path $PSScriptRoot 'LDC-Installation.ps1')
    $guard = Enter-LdcMaintenance $targetRoot
    try {
        $isRestore = $false
        $targetExists = Test-Path -LiteralPath $targetRoot -PathType Container
        $targetItems = if ($targetExists) { @(Get-ChildItem -LiteralPath $targetRoot -Force -ErrorAction SilentlyContinue) } else { @() }
        if (@($targetItems).Count -gt 0) {
            $hasGui = Test-Path -LiteralPath (Join-Path $targetRoot 'GUI/LocalDC.Gui.exe') -PathType Leaf
            $hasCli = Test-Path -LiteralPath (Join-Path $targetRoot 'management/LDC-CLI.ps1') -PathType Leaf
            $hasLdcMarker = (Test-Path -LiteralPath (Join-Path $targetRoot 'management/versions.json')) -or
                            (Test-Path -LiteralPath (Join-Path $targetRoot 'engine/allowed-root.txt')) -or
                            (Test-Path -LiteralPath (Join-Path $targetRoot 'management/runtime')) -or
                            (Test-Path -LiteralPath (Join-Path $targetRoot 'management/gemini.initialized')) -or
                            (Test-Path -LiteralPath (Join-Path $targetRoot 'management/claude.initialized'))
            if (!$hasGui -and !$hasCli -and $hasLdcMarker) {
                $isRestore = $true
            } else {
                throw 'TARGET_NOT_EMPTY'
            }
        }

        $preserve = if ($isRestore) { Get-LdcUserStateSnapshot $targetRoot } else { @{} }
        # Stage on the SAME VOLUME as $targetRoot so [IO.Directory]::Move never fails cross-volume (e.g. C:\Temp -> D:\).
        $targetParent = Split-Path -Parent $targetRoot
        if ($targetParent) { $null = [IO.Directory]::CreateDirectory($targetParent) }
        $stageBase = if ($targetParent) { $targetParent } else { [IO.Path]::GetTempPath() }
        $stage = Join-Path $stageBase ('.ldc-install-stage-' + [guid]::NewGuid().ToString('N').Substring(0, 12))
        Assert-LdcMaintPlainPath $stage
        $null = [IO.Directory]::CreateDirectory($stage)
        try {
            $pkg = Read-LdcValidatedZipEntries $zipPath $stage
            try {
                foreach ($row in $pkg.Entries) {
                    $dst = Resolve-LdcSafeRelativePath $stage $row.rel
                    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $dst))
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($row.entry, $dst, $false)
                }
            } finally {
                $pkg.Archive.Dispose()
            }

            Test-LdcManifestSignature -StageDir $stage -RequireFilesMap

            $normProvs = @($Providers | ForEach-Object { $_.ToLowerInvariant().Trim() } | Where-Object { $_ })
            $depsDirs = @('engine/upstream')
            if (($normProvs -contains 'gemini') -or ($normProvs -contains 'claude') -or
                ($isRestore -and ((Test-Path -LiteralPath (Join-Path $targetRoot 'management/gemini.initialized')) -or
                                  (Test-Path -LiteralPath (Join-Path $targetRoot 'management/claude.initialized'))))) {
                $depsDirs += 'transports/gemini'
            }
            if (!$SkipDependencyInstall) {
                foreach ($d in $depsDirs) {
                    Install-LdcModules (Resolve-LdcSafeRelativePath $stage $d)
                }
            }

            $targetExistedBefore = Test-Path -LiteralPath $targetRoot -PathType Container
            $rollbackBackup = Join-Path $stage '.rollback-backup'
            $createdFiles = New-Object 'Collections.Generic.List[string]'
            $overwrittenFiles = New-Object 'Collections.Generic.List[object]'
            $createdDirs = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
            $movedPrevNm = New-Object 'Collections.Generic.List[object]'
            $movedNewNm = New-Object 'Collections.Generic.List[string]'
            $initFlagSnapshots = @()
            foreach ($flagName in @('management/gemini.initialized', 'management/claude.initialized')) {
                $flagPath = Resolve-LdcSafeRelativePath $targetRoot $flagName
                $flagExisted = [IO.File]::Exists($flagPath)
                $flagContent = if ($flagExisted) { [IO.File]::ReadAllBytes($flagPath) } else { $null }
                $initFlagSnapshots += [pscustomobject]@{ Path = $flagPath; Existed = $flagExisted; Content = $flagContent }
            }
            function Track-And-CreateDir([string]$DirPath) {
                $cur = [IO.Path]::GetFullPath($DirPath).TrimEnd([char]92)
                $toCreate = New-Object 'Collections.Generic.List[string]'
                while ($cur -and $cur.Length -gt $targetRoot.Length -and ![IO.Directory]::Exists($cur)) {
                    $toCreate.Add($cur)
                    $parent = Split-Path -Parent $cur
                    if (!$parent -or $parent -eq $cur) { break }
                    $cur = $parent.TrimEnd([char]92)
                }
                if (![IO.Directory]::Exists($DirPath)) {
                    $null = [IO.Directory]::CreateDirectory($DirPath)
                }
                foreach ($d in $toCreate) { $null = $createdDirs.Add($d) }
            }
            $null = [IO.Directory]::CreateDirectory($targetRoot)
            try {
                $stagePrefixLen = [IO.Path]::GetFullPath($stage).TrimEnd([char]92).Length + 1
                foreach ($item in (Get-ChildItem -LiteralPath $stage -File -Recurse -Force)) {
                    $rel = $item.FullName.Substring($stagePrefixLen).Replace('\', '/')
                    if ($rel -match '(?i)(^|/)node_modules(/|$)' -or $rel -like '.rollback-backup/*') { continue }
                    $dst = Resolve-LdcSafeRelativePath $targetRoot $rel
                    Track-And-CreateDir (Split-Path -Parent $dst)
                    $dstExisted = [IO.File]::Exists($dst)
                    # On restore, preserve user-editable docs (e.g. modified README) and user state;
                    # ALWAYS refresh managed core program files to match the target release.
                    if ($isRestore -and $dstExisted -and ($rel -match '(?i)^(?:README(?:\.zh-CN)?\.md|docs/)')) {
                        Write-Output ('RESTORE_PRESERVED_DOC ' + $rel)
                        continue
                    }
                    if (!$dstExisted) {
                        $createdFiles.Add($dst)
                    } else {
                        $bkPath = Join-Path $rollbackBackup ($rel.Replace('/', [IO.Path]::DirectorySeparatorChar))
                        $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $bkPath))
                        [IO.File]::Copy($dst, $bkPath, $true)
                        $overwrittenFiles.Add([pscustomobject]@{ Dst = $dst; Backup = $bkPath })
                    }
                    [IO.File]::Copy($item.FullName, $dst, $true)
                }
                if ($TestFailDuringCommit) { throw 'INJECTED_COMMIT_FAILURE' }
                if (!$SkipDependencyInstall) {
                    foreach ($d in $depsDirs) {
                        $srcNm = Join-Path $stage ($d + '/node_modules')
                        $dstNm = Resolve-LdcSafeRelativePath $targetRoot ($d + '/node_modules')
                        if ([IO.Directory]::Exists($srcNm)) {
                            $prevPath = $null
                            if ([IO.Directory]::Exists($dstNm)) {
                                $prevPath = $dstNm + '.prev-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
                                [IO.Directory]::Move($dstNm, $prevPath)
                                $movedPrevNm.Add([pscustomobject]@{ Dst = $dstNm; Prev = $prevPath })
                            }
                            Track-And-CreateDir (Split-Path -Parent $dstNm)
                            [IO.Directory]::Move($srcNm, $dstNm)
                            $movedNewNm.Add($dstNm)
                        }
                    }
                }

                # Verify ALL unified RequiredFiles match the release manifest after commit.
                $stageManifest = [IO.File]::ReadAllText((Join-Path $stage 'LDC-RELEASE-MANIFEST.json')) | ConvertFrom-Json
                foreach ($coreRel in (Get-LdcReleaseSpec).RequiredFiles) {
                    if ($stageManifest.files.PSObject.Properties[$coreRel]) {
                        $coreDst = Resolve-LdcSafeRelativePath $targetRoot $coreRel
                        $expectedCoreHash = ([string]$stageManifest.files.$coreRel).ToLowerInvariant()
                        if (![IO.File]::Exists($coreDst) -or (Get-LdcFileSha256 $coreDst) -cne $expectedCoreHash) {
                            throw ('CORE_PROGRAM_VERIFY_FAILED: ' + $coreRel)
                        }
                    }
                }

                $regSrc = Join-Path $targetRoot 'management/versions.example.json'
                $regDst = Join-Path $targetRoot 'management/versions.json'
                if (!(Test-Path -LiteralPath $regDst) -and (Test-Path -LiteralPath $regSrc)) {
                    [IO.File]::Copy($regSrc, $regDst, $false)
                    $createdFiles.Add($regDst)
                }
                Track-And-CreateDir (Join-Path $targetRoot 'engine/workspace')

                if ($normProvs -contains 'gemini') { [IO.File]::WriteAllText((Join-Path $targetRoot 'management/gemini.initialized'), '1') }
                if ($normProvs -contains 'claude') { [IO.File]::WriteAllText((Join-Path $targetRoot 'management/claude.initialized'), '1') }

                if ($isRestore) {
                    Assert-LdcUserStatePreserved $targetRoot $preserve
                }

                # Commit succeeded: clean up any old node_modules backups.
                foreach ($moved in $movedPrevNm) {
                    if ([IO.Directory]::Exists($moved.Prev)) {
                        try { [IO.Directory]::Delete($moved.Prev, $true) } catch { Write-Warning ('PREV_NM_CLEANUP_WARNING: ' + $moved.Prev) }
                    }
                }
            } catch {
                $origErr = $_.Exception.Message
                $rollbackErrors = New-Object 'Collections.Generic.List[string]'
                foreach ($nm in $movedNewNm) {
                    if ([IO.Directory]::Exists($nm)) {
                        try { [IO.Directory]::Delete($nm, $true) } catch { $rollbackErrors.Add("rm-new-nm:${nm}") }
                    }
                }
                foreach ($moved in $movedPrevNm) {
                    if ([IO.Directory]::Exists($moved.Prev) -and ![IO.Directory]::Exists($moved.Dst)) {
                        try { [IO.Directory]::Move($moved.Prev, $moved.Dst) } catch { $rollbackErrors.Add("restore-nm:$($moved.Dst)") }
                    }
                }
                foreach ($ov in $overwrittenFiles) {
                    if ([IO.File]::Exists($ov.Backup)) {
                        try { [IO.File]::Copy($ov.Backup, $ov.Dst, $true) } catch { $rollbackErrors.Add("restore-file:$($ov.Dst)") }
                    }
                }
                foreach ($f in $createdFiles) {
                    if ([IO.File]::Exists($f)) {
                        try { [IO.File]::Delete($f) } catch { $rollbackErrors.Add("rm-file:${f}") }
                    }
                }
                foreach ($snap in $initFlagSnapshots) {
                    try {
                        if ($snap.Existed) {
                            $flagDir = Split-Path -Parent $snap.Path
                            if (![IO.Directory]::Exists($flagDir)) { $null = [IO.Directory]::CreateDirectory($flagDir) }
                            [IO.File]::WriteAllBytes($snap.Path, $snap.Content)
                        } elseif ([IO.File]::Exists($snap.Path)) {
                            [IO.File]::Delete($snap.Path)
                        }
                    } catch {
                        $rollbackErrors.Add("restore-flag:$($snap.Path)")
                    }
                }
                foreach ($d in ($createdDirs | Sort-Object -Property Length -Descending)) {
                    if ([IO.Directory]::Exists($d) -and @(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue).Count -eq 0) {
                        try { [IO.Directory]::Delete($d, $false) } catch { $rollbackErrors.Add("rm-dir:${d}") }
                    }
                }
                if (!$isRestore -and !$targetExistedBefore -and [IO.Directory]::Exists($targetRoot) -and
                    @(Get-ChildItem -LiteralPath $targetRoot -Force -ErrorAction SilentlyContinue).Count -eq 0) {
                    try { [IO.Directory]::Delete($targetRoot, $false) } catch { $rollbackErrors.Add("rm-target:${targetRoot}") }
                }
                if ($rollbackErrors.Count -gt 0) {
                    throw ('ROLLBACK_INCOMPLETE: ' + ($rollbackErrors -join '; ') + ' | ORIGINAL: ' + $origErr)
                }
                throw
            }

            if ($CreateDesktopShortcut -or $CreateStartMenuShortcut) {
                Set-LdcShortcuts -Target $targetRoot -Desktop:$CreateDesktopShortcut -StartMenu:$CreateStartMenuShortcut
            }
            if ($isRestore) {
                Write-Output ('LDC_RESTORE_INSTALL_PASS target=' + $targetRoot)
            } else {
                Write-Output ('LDC_FRESH_INSTALL_PASS target=' + $targetRoot)
            }
        } finally {
            if ([IO.Directory]::Exists($stage)) {
                try { [IO.Directory]::Delete($stage, $true) } catch { }
            }
        }
    } finally {
        $guard.ReleaseMutex()
        $guard.Dispose()
    }
}

function Invoke-LdcRepairInstall {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [string[]]$Providers = @('chatgpt', 'gemini', 'claude'),
        [switch]$CreateDesktopShortcut,
        [switch]$CreateStartMenuShortcut
    )
    $targetRoot = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    Assert-LdcMaintPlainPath $targetRoot
    if (!(Test-Path -LiteralPath (Join-Path $targetRoot 'GUI/LocalDC.Gui.exe')) -or
        !(Test-Path -LiteralPath (Join-Path $targetRoot 'management/LDC-CLI.ps1'))) {
        throw 'UNSUPPORTED_INSTALL'
    }
    Assert-LdcInstallStopped $targetRoot
    . (Join-Path $targetRoot 'management/LDC-Installation.ps1')
    $guard = Enter-LdcMaintenance $targetRoot
    try {
        Install-LdcModules (Join-Path $targetRoot 'engine/upstream')
        $normProvs = @($Providers | ForEach-Object { $_.ToLowerInvariant().Trim() } | Where-Object { $_ })
        if (($normProvs -contains 'gemini') -or ($normProvs -contains 'claude')) {
            Install-LdcModules (Join-Path $targetRoot 'transports/gemini')
        }
        if ($normProvs -contains 'gemini') { [IO.File]::WriteAllText((Join-Path $targetRoot 'management/gemini.initialized'), '1') }
        if ($normProvs -contains 'claude') { [IO.File]::WriteAllText((Join-Path $targetRoot 'management/claude.initialized'), '1') }
        if ($CreateDesktopShortcut -or $CreateStartMenuShortcut) {
            Set-LdcShortcuts -Target $targetRoot -Desktop:$CreateDesktopShortcut -StartMenu:$CreateStartMenuShortcut
        }
        Write-Output ('LDC_REPAIR_PASS target=' + $targetRoot)
    } finally {
        $guard.ReleaseMutex()
        $guard.Dispose()
    }
}

function Invoke-LdcSafeUninstall {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [switch]$FullClean,
        [switch]$Accept
    )
    $targetRoot = [IO.Path]::GetFullPath($Target).TrimEnd([char]92)
    Assert-LdcMaintPlainPath $targetRoot
    if ($targetRoot.Length -lt 10 -or (Test-Path -LiteralPath (Join-Path $targetRoot '.git'))) {
        throw 'UNSAFE_UNINSTALL_TARGET'
    }
    if (!(Test-Path -LiteralPath (Join-Path $targetRoot 'GUI/LocalDC.Gui.exe')) -or
        !(Test-Path -LiteralPath (Join-Path $targetRoot 'management/LDC-CLI.ps1'))) {
        throw 'UNSUPPORTED_INSTALL'
    }
    if (!$Accept -and (Read-Host "Confirm uninstall $targetRoot ? Type Y") -cne 'Y') {
        Write-Output 'UNINSTALL_CANCELLED'
        return
    }
    . (Join-Path $PSScriptRoot 'LDC-Installation.ps1')
    $guard = Enter-LdcMaintenance $targetRoot
    try {
        Assert-LdcInstallStopped $targetRoot
        Remove-LdcShortcuts -Target $targetRoot
        if ($FullClean) {
            [IO.Directory]::Delete($targetRoot, $true)
            Write-Output ('LDC_UNINSTALL_FULL_PASS target=' + $targetRoot)
            return
        }
        # KeepConfig: remove ONLY manifest-verified managed files; preserve user configs, modified files, and unregistered files.
        $preservedModified = 0
        $manifestPath = Join-Path $targetRoot 'LDC-RELEASE-MANIFEST.json'
        $manifest = $null
        if ([IO.File]::Exists($manifestPath)) {
            try { $manifest = [IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json } catch { $manifest = $null }
        }
        $touchedDirs = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        if ($manifest -and $manifest.PSObject.Properties['files'] -and $manifest.files) {
            foreach ($prop in $manifest.files.PSObject.Properties) {
                $rel = [string]$prop.Name
                $expectedHash = ([string]$prop.Value).ToLowerInvariant()
                $abs = Resolve-LdcSafeRelativePath $targetRoot $rel
                if (![IO.File]::Exists($abs)) { continue }
                if ((Get-LdcFileSha256 $abs) -cne $expectedHash) {
                    $preservedModified++
                    Write-Output ('PRESERVED_MODIFIED_FILE ' + $rel)
                    continue
                }
                [IO.File]::Delete($abs)
                $parent = Split-Path -Parent $abs
                while ($parent -and $parent.Length -gt $targetRoot.Length) {
                    $null = $touchedDirs.Add($parent)
                    $parent = Split-Path -Parent $parent
                }
            }
        } else {
            foreach ($fileRel in @('GUI/LocalDC.Gui.exe', 'management/LDC-CLI.ps1', 'engine/stdio.mjs', 'engine/LocalDC.ps1')) {
                $p = Join-Path $targetRoot $fileRel
                if (Test-Path -LiteralPath $p -PathType Leaf) { [IO.File]::Delete($p) }
            }
        }
        foreach ($mf in @('LDC-RELEASE-MANIFEST.json', 'LDC-RELEASE-MANIFEST.sig.json', 'B7-RC-MANIFEST.json')) {
            $p = Join-Path $targetRoot $mf
            if ([IO.File]::Exists($p)) { [IO.File]::Delete($p) }
        }
        foreach ($nmRel in @('engine/upstream/node_modules', 'transports/gemini/node_modules')) {
            $nm = Join-Path $targetRoot $nmRel
            if ([IO.Directory]::Exists($nm)) {
                Assert-LdcMaintPlainPath $nm
                [IO.Directory]::Delete($nm, $true)
                $parent = Split-Path -Parent $nm
                while ($parent -and $parent.Length -gt $targetRoot.Length) {
                    $null = $touchedDirs.Add($parent)
                    $parent = Split-Path -Parent $parent
                }
            }
        }
        # Only remove managed directories that are completely empty (never delete unregistered user files).
        foreach ($dir in ($touchedDirs | Sort-Object -Property Length -Descending)) {
            if ([IO.Directory]::Exists($dir) -and @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue).Count -eq 0) {
                [IO.Directory]::Delete($dir, $false)
            }
        }
        Write-Output ('LDC_UNINSTALL_KEEP_CONFIG_PASS target=' + $targetRoot + ' preservedModified=' + $preservedModified)
    } finally {
        $guard.ReleaseMutex()
        $guard.Dispose()
    }
}

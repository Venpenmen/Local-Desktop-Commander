#Requires -Version 5.1
[CmdletBinding()]
param([string]$TargetDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$packageRoot = [IO.Path]::GetFullPath($PSScriptRoot)
$payloadRoot = Join-Path $packageRoot 'payload'
$sumFile = Join-Path $packageRoot 'SHA256SUMS.txt'
$expectedVersion = '1.1.0'
$expectedOrigin = 'd88073ae353b4208144b2bbe34d638d470a76bfc'

function Select-LdcDirectory {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = 'Select the existing Local DC v1.1.0 GUI Stable installation folder'
        $dialog.ShowNewFolderButton = $false
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.SelectedPath
        }
        return $null
    } catch {
        return (Read-Host 'Enter the full path to the existing Local DC v1.1.0 installation')
    }
}

if ([string]::IsNullOrWhiteSpace($TargetDirectory)) {
    $TargetDirectory = Select-LdcDirectory
}
if ([string]::IsNullOrWhiteSpace($TargetDirectory)) {
    Write-Host 'Cancelled. No files were changed.' -ForegroundColor Yellow
    exit 0
}
if (!(Test-Path -LiteralPath $TargetDirectory -PathType Container)) {
    throw 'Target directory does not exist or is not a directory.'
}
$targetRoot = (Resolve-Path -LiteralPath $TargetDirectory).Path
$rootItem = Get-Item -LiteralPath $targetRoot -Force
if (($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
    throw 'Target installation root is a reparse point. Refusing an ambiguous target.'
}

$releaseManifestPath = Join-Path $targetRoot 'LDC-RELEASE-MANIFEST.json'
$guiManifestPath = Join-Path $targetRoot 'GUI\manifest.json'
$guiExe = Join-Path $targetRoot 'GUI\LocalDC.Gui.exe'
$inspector = Join-Path $targetRoot 'GUI\diagnostics\mcp-inspect.mjs'
foreach ($required in @($releaseManifestPath,$guiManifestPath,$guiExe,$inspector)) {
    if (!(Test-Path -LiteralPath $required -PathType Leaf)) {
        throw ('Required target file is missing: ' + $required)
    }
}
$releaseManifest = Get-Content -LiteralPath $releaseManifestPath -Raw | ConvertFrom-Json
$guiManifest = Get-Content -LiteralPath $guiManifestPath -Raw | ConvertFrom-Json
if ($releaseManifest.version -ne $expectedVersion -or
    $releaseManifest.status -ne 'stable' -or
    $releaseManifest.originCommit -ne $expectedOrigin) {
    throw 'Target is not the supported official v1.1.0 Stable baseline.'
}
if ($guiManifest.version -ne $expectedVersion -or
    $guiManifest.mode -ne 'win-x64/self-contained') {
    throw 'GUI component version or runtime mode is not supported.'
}
$versionInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($guiExe)
if ($versionInfo.FileVersion -ne '1.1.0.0') {
    throw ('GUI EXE file version mismatch: ' + $versionInfo.FileVersion)
}

# The patch is intentionally limited to these two existing GUI files.
$specs = @(
    [pscustomobject]@{
        Relative = 'GUI\diagnostics\mcp-inspect.mjs'
        SumPath = 'payload/GUI/diagnostics/mcp-inspect.mjs'
        OriginalHash = 'EA02F145358B9FE6220442EF2878B4FDF384D98C9C05E77DFCA99B7E4BC62AD3'
    },
    [pscustomobject]@{
        Relative = 'GUI\LocalDC.Gui.exe'
        SumPath = 'payload/GUI/LocalDC.Gui.exe'
        OriginalHash = 'A9DA700BE9CA6748ADCEC4336ED386E81F0A7ABDA5840FC775CC2AE6B8C7FE04'
    }
)
if (!(Test-Path -LiteralPath $sumFile -PathType Leaf)) {
    throw 'Patch SHA256SUMS.txt is missing.'
}
$sumMap = @{}
foreach ($line in Get-Content -LiteralPath $sumFile) {
    if ($line -notmatch '^([A-Fa-f0-9]{64})\s{2}(.+)$') {
        throw 'Invalid SHA256SUMS.txt format.'
    }
    $relative = $Matches[2].Replace('\','/')
    if ($sumMap.ContainsKey($relative)) { throw 'Duplicate path in SHA256SUMS.txt.' }
    $sumMap[$relative] = $Matches[1].ToUpperInvariant()
}
if ($sumMap.Count -ne $specs.Count) {
    throw 'Unexpected number of payload entries in SHA256SUMS.txt.'
}

$changed = @()
foreach ($spec in $specs) {
    $source = Join-Path $payloadRoot $spec.Relative
    $destination = Join-Path $targetRoot $spec.Relative
    $sumKey = $spec.SumPath
    if (!(Test-Path -LiteralPath $source -PathType Leaf)) {
        throw ('Patch payload is missing: ' + $spec.SumPath)
    }
    if (!(Test-Path -LiteralPath $destination -PathType Leaf)) {
        throw ('Target file is missing: ' + $spec.Relative)
    }
    $payloadHash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    if (!$sumMap.ContainsKey($sumKey) -or $payloadHash -ne $sumMap[$sumKey]) {
        throw ('Patch payload SHA256 verification failed: ' + $spec.Relative)
    }
    $currentHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
    $spec | Add-Member -NotePropertyName NewHash -NotePropertyValue $payloadHash
    $spec | Add-Member -NotePropertyName CurrentHash -NotePropertyValue $currentHash
    if ($currentHash -eq $payloadHash) {
        $spec | Add-Member -NotePropertyName Action -NotePropertyValue 'Already patched'
    } elseif ($currentHash -eq $spec.OriginalHash) {
        $spec | Add-Member -NotePropertyName Action -NotePropertyValue 'Replace'
        $changed += $spec
    } else {
        throw ('Target file matches neither the official v1.1.0 baseline nor this patch; refusing overwrite: ' + $spec.Relative)
    }
}
if ($changed.Count -eq 0) {
    Write-Host 'Both target files already match this hotfix. No update is required.' -ForegroundColor Green
    exit 0
}

$runningGui = @(Get-CimInstance Win32_Process -Filter "Name='LocalDC.Gui.exe'" |
    Where-Object { $_.ExecutablePath -and $_.ExecutablePath -ieq $guiExe })
if ($runningGui.Count -gt 0) {
    $pids = ($runningGui | ForEach-Object { $_.ProcessId }) -join ', '
    throw ('The target GUI is running (PID: ' + $pids + '). Close the GUI normally and run the patch again. The script will not terminate processes. Tunnel/MCP services do not need to stop.')
}

Write-Host ''
Write-Host 'Local DC v1.1.0 - HOTFIX-DISCOVERY' -ForegroundColor Cyan
Write-Host ('Target: ' + $targetRoot)
Write-Host ('Release: ' + $releaseManifest.version + ' / ' + $releaseManifest.originCommit)
Write-Host 'Files to be changed:'
foreach ($spec in $changed) {
    Write-Host ('  ' + $spec.Relative + ' [' + $spec.Action + ']')
}
Write-Host 'Backup: only the files listed above, under LocalDC-Hotfix-Backups.'
Write-Host 'Runtime impact: close this installation GUI first. Tunnel/MCP background services remain running.'
Write-Host 'Credentials, Tunnel keys, runtime configuration, access roots, engine files and other instances are not changed.'
Write-Host ''
$answer = Read-Host 'Type Y to approve the update; any other input cancels'
if ($answer -notmatch '^(?i:Y|YES)$') {
    Write-Host 'Cancelled. No files were changed.' -ForegroundColor Yellow
    exit 0
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupRoot = Join-Path $targetRoot ('LocalDC-Hotfix-Backups\HOTFIX-DISCOVERY-v1.1.0-' + $stamp)
$stageRoot = Join-Path $targetRoot ('.ldc-hotfix-stage-' + [guid]::NewGuid().ToString('N'))
$applied = New-Object System.Collections.Generic.List[object]
$log = New-Object System.Collections.Generic.List[string]
try {
    $null = New-Item -ItemType Directory -Path $backupRoot -Force
    $null = New-Item -ItemType Directory -Path $stageRoot -Force
    foreach ($spec in $changed) {
        $destination = Join-Path $targetRoot $spec.Relative
        $backup = Join-Path $backupRoot $spec.Relative
        $stage = Join-Path $stageRoot $spec.Relative
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $backup) -Force
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $stage) -Force
        Copy-Item -LiteralPath $destination -Destination $backup
        Copy-Item -LiteralPath (Join-Path $payloadRoot $spec.Relative) -Destination $stage
        if ((Get-FileHash -LiteralPath $backup -Algorithm SHA256).Hash -ne $spec.CurrentHash) {
            throw ('Backup verification failed: ' + $spec.Relative)
        }
        if ((Get-FileHash -LiteralPath $stage -Algorithm SHA256).Hash -ne $spec.NewHash) {
            throw ('Staged file verification failed: ' + $spec.Relative)
        }
        $log.Add(('BACKUP ' + $spec.Relative + ' ' + $spec.CurrentHash))
    }
    $sumLines = foreach ($spec in $changed) {
        $backup = Join-Path $backupRoot $spec.Relative
        ((Get-FileHash -LiteralPath $backup -Algorithm SHA256).Hash.ToLowerInvariant() + '  ' + $spec.Relative.Replace('\','/'))
    }
    [IO.File]::WriteAllLines((Join-Path $backupRoot 'BACKUP-SHA256SUMS.txt'), [string[]]$sumLines, [Text.Encoding]::ASCII)

    foreach ($spec in $changed) {
        $destination = Join-Path $targetRoot $spec.Relative
        $stage = Join-Path $stageRoot $spec.Relative
        $replaceBackup = Join-Path $stageRoot ([guid]::NewGuid().ToString('N') + '.replace-backup')
        [IO.File]::Replace($stage, $destination, $replaceBackup, $true)
        $applied.Add($spec)
        if (Test-Path -LiteralPath $replaceBackup) { Remove-Item -LiteralPath $replaceBackup -Force }
        $afterHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
        if ($afterHash -ne $spec.NewHash) {
            throw ('Post-update SHA256 mismatch: ' + $spec.Relative)
        }
        $log.Add(('UPDATED ' + $spec.Relative + ' ' + $afterHash))
        Write-Host ('PASS ' + $spec.Relative) -ForegroundColor Green
    }
    [IO.File]::WriteAllLines((Join-Path $backupRoot 'UPDATE.log'), [string[]]$log, [Text.Encoding]::UTF8)
    Write-Host ''
    Write-Host 'HOTFIX-DISCOVERY UPDATE PASS' -ForegroundColor Green
    Write-Host ('Backup location: ' + $backupRoot)
    Write-Host 'Reopen the GUI. Tunnel/MCP background services do not need to restart.'
} catch {
    $failure = $_.Exception.Message
    Write-Host ('Update failed: ' + $failure) -ForegroundColor Red
    $rollbackErrors = New-Object System.Collections.Generic.List[string]
    for ($i = $applied.Count - 1; $i -ge 0; $i--) {
        $spec = $applied[$i]
        try {
            $destination = Join-Path $targetRoot $spec.Relative
            $backup = Join-Path $backupRoot $spec.Relative
            $restore = Join-Path $stageRoot ('rollback-' + $i + '-' + [IO.Path]::GetFileName($spec.Relative))
            Copy-Item -LiteralPath $backup -Destination $restore -Force
            $rollbackBackup = Join-Path $stageRoot ([guid]::NewGuid().ToString('N') + '.rollback-backup')
            [IO.File]::Replace($restore, $destination, $rollbackBackup, $true)
            if (Test-Path -LiteralPath $rollbackBackup) { Remove-Item -LiteralPath $rollbackBackup -Force }
            if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -ne $spec.CurrentHash) {
                throw 'Rollback SHA256 mismatch.'
            }
            Write-Host ('ROLLBACK PASS ' + $spec.Relative) -ForegroundColor Yellow
        } catch {
            $rollbackErrors.Add(($spec.Relative + ': ' + $_.Exception.Message))
        }
    }
    if ($rollbackErrors.Count -gt 0) {
        Write-Host ('Rollback incomplete. Preserve backup: ' + $backupRoot) -ForegroundColor Red
        $rollbackErrors | ForEach-Object { Write-Host $_ -ForegroundColor Red }
        throw 'UPDATE_FAILED_AND_ROLLBACK_INCOMPLETE'
    }
    if (Test-Path -LiteralPath $backupRoot) {
        [IO.File]::WriteAllText((Join-Path $backupRoot 'UPDATE-FAILED.txt'),
            ($failure + [Environment]::NewLine + 'Rollback: verified'), [Text.Encoding]::UTF8)
    }
    throw 'UPDATE_FAILED_ROLLBACK_VERIFIED'
} finally {
    if (Test-Path -LiteralPath $stageRoot) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

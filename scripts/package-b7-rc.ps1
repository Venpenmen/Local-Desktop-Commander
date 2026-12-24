#Requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$SkipGuiPublish,
    [ValidatePattern('^[A-Za-z0-9._-]{10,64}$')][string]$CandidateId = 'LDC-v1.2.4-Windows-x64',
    [string]$OutputDirectory,
    [string]$SigningKeyPath,
    [switch]$StableRelease
)
$ErrorActionPreference = 'Stop'
$project = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
if ($StableRelease) {
    if ($CandidateId -ne 'LDC-v1.2.4-Windows-x64' -or $SkipGuiPublish) { throw 'INVALID_STABLE_RELEASE_BUILD' }
    if (@(& git -C $project status --porcelain).Count -gt 0 -or $LASTEXITCODE -ne 0) { throw 'STABLE_RELEASE_REQUIRES_CLEAN_SOURCE' }
}
if (!$OutputDirectory) { $OutputDirectory = Join-Path $project 'dist/v1.2.4' }
$OutputDirectory = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)).TrimEnd('\', '/')
$stage = [IO.Path]::GetFullPath((Join-Path $OutputDirectory $CandidateId)).TrimEnd('\', '/')
$zip = [IO.Path]::GetFullPath((Join-Path $OutputDirectory ($CandidateId + '.zip')))
if ((Test-Path -LiteralPath $stage) -or (Test-Path -LiteralPath $zip)) {
    throw 'REFUSE_OVERWRITE_B7_CANDIDATE'
}
if (!$SkipGuiPublish) {
    & (Join-Path $PSScriptRoot 'publish-gui.ps1') -StableRelease:$StableRelease
    if (!$?) { throw 'GUI_PUBLISH_FAILED' }
}
$gui = Join-Path $project 'dist/LocalDC-GUI-win-x64'
if (!(Test-Path -LiteralPath (Join-Path $gui 'LocalDC.Gui.exe'))) { throw 'GUI_BINARY_NOT_PUBLISHED' }

function Add-File([string]$relative) {
    $src = Join-Path $project $relative
    $dst = Join-Path $stage $relative
    if (!(Test-Path -LiteralPath $src -PathType Leaf)) { throw ('MISSING_RELEASE_SOURCE: ' + $relative) }
    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $dst))
    [IO.File]::Copy($src, $dst, $false)
}
function Add-Directory([string]$relative) {
    $src = Join-Path $project $relative
    $dst = Join-Path $stage $relative
    if (!(Test-Path -LiteralPath $src -PathType Container)) { throw ('MISSING_RELEASE_DIRECTORY: ' + $relative) }
    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $dst))
    Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
}

$null = [IO.Directory]::CreateDirectory($stage)
$null = [IO.Directory]::CreateDirectory((Join-Path $stage 'GUI'))
Copy-Item -Path (Join-Path $gui '*') -Destination (Join-Path $stage 'GUI') -Recurse -Force
$guiManifest = Join-Path $stage 'GUI/manifest.json'
$manifest = [IO.File]::ReadAllText($guiManifest) | ConvertFrom-Json
$manifest.requires = 'management/LDC-CLI.ps1 in the installation selected by --root'
[IO.File]::WriteAllText($guiManifest, ($manifest | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($false)))

foreach ($rel in @('management/relay.mjs', 'management/release-signature.mjs', 'engine/LocalDC.ps1', 'engine/stdio.mjs',
    'engine/upstream/package.json', 'engine/upstream/package-lock.json', 'engine/upstream/LICENSE',
    'engine/ripgrep/bin/rg.exe', 'engine/ripgrep-LICENSE', 'THIRD_PARTY_NOTICES.md',
    'transports/openai/bin/tunnel-client.exe', 'transports/openai/manifest.json',
    'transports/openai/profile.example.yaml', 'transports/openai/LICENSE', 'transports/openai/NOTICE',
    'transports/openai/tunnel-client-v0.0.21-windows-amd64-licenses.txt',
    'management/versions.example.json', 'scripts/configure.ps1',
    'scripts/install-runtime.ps1', 'scripts/FirstRun-GUI.ps1', 'scripts/Migrate-LDC-GUI.ps1',
    'scripts/Update-LDC-GUI.ps1',
    'LICENSE', 'SECURITY.md', 'README.md', 'README.zh-CN.md', 'docs/management-api.md',
    'docs/transport-extensions.md', 'docs/gui-usage.md', 'docs/version-lifecycle.md', 'docs/b7-installation.md')) {
    Add-File $rel
}
if (Test-Path -LiteralPath (Join-Path $project 'management/release-signing-pub.pem') -PathType Leaf) {
    Add-File 'management/release-signing-pub.pem'
}
Add-Directory 'engine/upstream/dist'
$managerScripts = Get-ChildItem -LiteralPath (Join-Path $project 'management') -Filter '*.ps1' -File
foreach ($script in $managerScripts) { Add-File ('management/' + $script.Name) }
foreach ($cmd in @('Setup-LDC-GUI.cmd', 'Start-LDC-GUI.cmd', 'LDC-Manager.cmd', 'Migrate-LDC-GUI.cmd', 'Update-LDC-GUI.cmd')) {
    $file = Join-Path $PSScriptRoot $cmd
    [IO.File]::Copy($file, (Join-Path $stage $cmd), $false)
}

$is124 = ($CandidateId -eq 'LDC-v1.2.4-Windows-x64')
if ($is124) {
    $upgradeLauncher = Join-Path $PSScriptRoot 'Upgrade-Existing-LDC-GUI.cmd'
    [IO.File]::Copy($upgradeLauncher, (Join-Path $stage 'Upgrade-Existing-LDC-GUI.cmd'), $false)
    foreach ($doc in 'quick-start', 'setup-chatgpt', 'setup-gemini', 'setup-domain', 'troubleshooting-user') {
        foreach ($suffix in '.md', '.zh-CN.md') { Add-File ('docs/' + $doc + $suffix) }
    }
    foreach ($rel in @('transports/gemini/package.json', 'transports/gemini/package-lock.json',
        'transports/gemini/manifest.json', 'transports/claude/manifest.json',
        'transports/remote-mcp/profiles/gemini.mjs', 'transports/remote-mcp/profiles/claude.mjs',
        'docs/RELEASE-NOTES-v1.2.4.md',
        'docs/m1-gemini-unified-contract.md', 'docs/m2-observability.md')) {
        Add-File $rel
    }
    foreach ($module in (Get-ChildItem -LiteralPath (Join-Path $project 'transports/gemini') -Filter '*.mjs' -File |
        Where-Object { $_.Name -notmatch '\.test\.mjs$' })) {
        Add-File ('transports/gemini/' + $module.Name)
    }
}

$head = (& git -C $project rev-parse HEAD).Trim()
if ($StableRelease -and (@(& git -C $project status --porcelain).Count -gt 0 -or $LASTEXITCODE -ne 0)) { throw 'STABLE_RELEASE_REQUIRES_CLEAN_SOURCE' }

foreach ($sensitive in @('engine/profile.local.yaml', 'engine/allowed-root.txt', 'engine/access-mode.txt',
    'engine/runtime', 'management/runtime', 'management/versions.json', 'management/instance.local.json',
    'engine/upstream/node_modules', 'transports/gemini/node_modules',
    'transports/gemini/runtime', 'test-runtime', '.git', 'credentials')) {
    if (Test-Path -LiteralPath (Join-Path $stage $sensitive)) { throw ('PRIVATE_FILE_IN_PACKAGE: ' + $sensitive) }
}

$preManifestFiles = @(Get-ChildItem -LiteralPath $stage -File -Recurse -Force)
$stagePrefix = $stage + [IO.Path]::DirectorySeparatorChar
$filesMap = [ordered]@{}
foreach ($file in $preManifestFiles) {
    if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw ('REPARSE_IN_PACKAGE: ' + $file.FullName) }
    if ($file.Name -match '(?i)(\.dpapi$|\.env$|^token\.json$|^credentials\.json$)') { throw 'SENSITIVE_FILE_NAME' }
    $full = [IO.Path]::GetFullPath($file.FullName)
    if (!$full.StartsWith($stagePrefix, [StringComparison]::OrdinalIgnoreCase)) { throw ('OUT_OF_STAGE_FILE: ' + $full) }
    $relPath = $full.Substring($stagePrefix.Length).Replace('\', '/')
    $filesMap[$relPath] = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
}

$metadata = [ordered]@{
    schema             = 1
    product            = 'Local Desktop Commander'
    version            = $(if ($is124) { '1.2.4' } else { 'B7-RC' })
    status             = $(if ($StableRelease) { 'stable' } else { 'release-candidate' })
    channel            = $(if ($is124 -and $StableRelease) { 'ChatGPT + Gemini + Claude Stable' } elseif ($is124) { 'ChatGPT + Gemini + Claude candidate' } else { 'ChatGPT Stable candidate' })
    originCommit       = $head
    sourceTreeDirty    = (@(& git -C $project status --porcelain).Count -gt 0)
    GUI                = 'win-x64/self-contained'
    requiresNode       = '20+'
    supportedTransport = $(if ($is124) { @('openai', 'gemini', 'claude') } else { 'openai' })
    gemini             = $(if ($is124) { 'integrated Web MCP transport' } else { 'independent Beta / no C6 or C7' })
    firstRun           = 'Setup-LDC-GUI.cmd'
    manager            = 'LDC-Manager.cmd'
    guiLauncher        = 'Start-LDC-GUI.cmd'
    updateLauncher     = 'Update-LDC-GUI.cmd'
    migrationLauncher  = 'Migrate-LDC-GUI.cmd'
}
if ($is124) {
    . (Join-Path $project 'management/LDC-Maintenance.ps1')
    $metadata.retiredFiles = (Get-LdcReleaseSpec).RetiredFiles
    $metadata.files = $filesMap
}
$manifestName = if ($is124) { 'LDC-RELEASE-MANIFEST.json' } else { 'B7-RC-MANIFEST.json' }
$manifestPath = Join-Path $stage $manifestName
[IO.File]::WriteAllText($manifestPath, ($metadata | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding($false)))

if ($SigningKeyPath) {
    if (!(Test-Path -LiteralPath $SigningKeyPath -PathType Leaf)) { throw 'SIGNING_KEY_NOT_FOUND' }
    $sigPath = Join-Path $stage 'LDC-RELEASE-MANIFEST.sig.json'
    $node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    & $node (Join-Path $project 'management/release-signature.mjs') --sign $manifestPath --key $SigningKeyPath --out $sigPath
    if ($LASTEXITCODE -ne 0) { throw 'MANIFEST_SIGNING_FAILED' }
}

$all = @(Get-ChildItem -LiteralPath $stage -File -Recurse -Force)
$listing = foreach ($file in $all) {
    $full = [IO.Path]::GetFullPath($file.FullName)
    if (!$full.StartsWith($stagePrefix, [StringComparison]::OrdinalIgnoreCase)) { throw ('OUT_OF_STAGE_FILE: ' + $full) }
    (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant() + '  ' + $full.Substring($stagePrefix.Length).Replace('\', '/')
}
[IO.File]::WriteAllLines((Join-Path $OutputDirectory ($CandidateId + '-FILES.sha256')), [string[]]$listing, [Text.UTF8Encoding]::new($false))
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -CompressionLevel Optimal
if (!(Test-Path -LiteralPath $zip -PathType Leaf)) { throw 'B7_ARCHIVE_MISSING' }
$sha = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
$sum = Join-Path $OutputDirectory ($CandidateId + '-SHA256SUMS.txt')
[IO.File]::WriteAllText($sum, ($sha.ToLowerInvariant() + '  ' + (Split-Path $zip -Leaf) + "`n"), (New-Object Text.UTF8Encoding($false)))
Write-Output ('B7_CANDIDATE_PACKAGE_PASS ' + $all.Count + ' files')
Write-Output ('B7_ZIP ' + $zip + ' ' + $sha)

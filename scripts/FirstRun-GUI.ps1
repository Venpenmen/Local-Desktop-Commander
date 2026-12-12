#Requires -Version 5.1
[CmdletBinding()]
param([switch]$CheckOnly,[switch]$NoGui,[switch]$PrepareMigration)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd([char]92)
function Require-Plain([string]$path) {
    for($x=$path;$x;$x=Split-Path -Parent $x) {
        $item=Get-Item -LiteralPath $x -Force -ErrorAction SilentlyContinue
        if($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'REPARSE_INSTALL_PATH' }
        $parent=Split-Path -Parent $x
        if($x -eq $parent) { break }
    }
}
Require-Plain $root
if(Test-Path -LiteralPath (Join-Path $root '.git')) { throw 'REFUSE_SOURCE_WORKTREE' }
$files=@('GUI/LocalDC.Gui.exe','management/LDC-CLI.ps1','management/versions.example.json',
 'management/LDC-Instance.ps1','engine/LocalDC.ps1','engine/stdio.mjs','engine/upstream/dist/index.js',
 'engine/upstream/package-lock.json','engine/ripgrep/bin/rg.exe','transports/openai/bin/tunnel-client.exe',
 'transports/openai/profile.example.yaml','scripts/configure.ps1')
foreach($rel in $files) {
    $p=Join-Path $root $rel;Require-Plain $p
    if(!(Test-Path -LiteralPath $p -PathType Leaf)) { throw ('MISSING_PACKAGE_FILE: '+$rel) }
}
if(Test-Path -LiteralPath (Join-Path $root 'management/instance.local.json')) { throw 'REFUSE_DEV_INSTANCE' }
$node=Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1
$npm=Get-Command npm.cmd -CommandType Application -ErrorAction Stop | Select-Object -First 1
$version=& $node.Source --version
if($LASTEXITCODE -ne 0 -or $version -notmatch '^v(\d+)\.' -or [int]$Matches[1] -lt 20) { throw 'NODE_VERSION_UNSUPPORTED' }
$registry=Join-Path $root 'management/versions.json'
Require-Plain $registry
$registryExists=Test-Path -LiteralPath $registry -PathType Leaf
$registrySource=if($registryExists){$registry}else{Join-Path $root 'management/versions.example.json'}
$stored=Get-Content -LiteralPath $registrySource -Raw -Encoding UTF8|ConvertFrom-Json
if($stored.defaults.version -ne 'p6' -or $stored.rollback.version -ne 'p6' -or @($stored.versions|Where-Object id -eq 'p6').Count -ne 1) { throw 'UNSUPPORTED_VERSION_REGISTRY' }
$workspace=Join-Path $root 'engine/workspace';Require-Plain $workspace
$deps=Join-Path $root 'engine/upstream/node_modules/@modelcontextprotocol/sdk/package.json';Require-Plain $deps
$geminiHost=Join-Path $root 'transports/gemini/host.mjs';Require-Plain $geminiHost
$geminiPackage=Join-Path $root 'transports/gemini/package.json';Require-Plain $geminiPackage
$geminiLock=Join-Path $root 'transports/gemini/package-lock.json';Require-Plain $geminiLock
$geminiDeps=Join-Path $root 'transports/gemini/node_modules/@modelcontextprotocol/sdk/package.json';Require-Plain $geminiDeps
$hasGemini=Test-Path -LiteralPath $geminiHost -PathType Leaf
if($hasGemini -and (!(Test-Path -LiteralPath $geminiPackage -PathType Leaf) -or
    !(Test-Path -LiteralPath $geminiLock -PathType Leaf))){throw 'GEMINI_LOCKED_PACKAGE_MISSING'}
$profile=Join-Path $root 'engine/profile.local.yaml';Require-Plain $profile
$authorized=Join-Path $root 'engine/allowed-root.txt';Require-Plain $authorized
$hasProfile=Test-Path -LiteralPath $profile -PathType Leaf
$hasRoot=Test-Path -LiteralPath $authorized -PathType Leaf
if($hasProfile -xor $hasRoot) { throw 'PARTIAL_CONFIGURATION_REFUSED: preserve existing files and repair explicitly; Setup will not overwrite them' }
if($PrepareMigration -and ($hasProfile -or $hasRoot)) { throw 'MIGRATION_TARGET_ALREADY_CONFIGURED: preserve existing target settings and choose an empty installation' }
if($hasProfile) {
    $text=[IO.File]::ReadAllText($profile)
    if($text -notmatch '(?m)^\s*tunnel_id:\s*"?tunnel_[A-Za-z0-9_-]{8,100}"?\s*$') { throw 'INVALID_EXISTING_TUNNEL_PROFILE' }
    $path=[IO.File]::ReadAllText($authorized).Trim()
    $canonical=& $node.Source (Join-Path $root 'engine/stdio.mjs') --check-root $path
    if($LASTEXITCODE -ne 0 -or [string]$canonical -cne $path) { throw 'INVALID_EXISTING_AUTHORIZED_ROOT' }
}
if($CheckOnly) {
    $sdk=if(Test-Path -LiteralPath $deps -PathType Leaf){'present'}else{'installation-required'}
    $config=if($hasProfile){'configured'}else{'first-run-required'}
    $geminiSdk=if(!$hasGemini){'not-included'}elseif(Test-Path -LiteralPath $geminiDeps -PathType Leaf){'present'}else{'installation-required'}
    Write-Output ('B7_SETUP_PREFLIGHT_PASS Node='+$version+' SDK='+$sdk+' GeminiSDK='+$geminiSdk+' config='+$config)
    return
}
if(!$registryExists) { [IO.File]::Copy($registrySource,$registry) }
[IO.Directory]::CreateDirectory($workspace)|Out-Null
if(!(Test-Path -LiteralPath $deps -PathType Leaf)) {
    $upstream=Join-Path $root 'engine/upstream'
    $output=Join-Path $root 'setup-npm-output.log';$errorLog=Join-Path $root 'setup-npm-error.log'
    $child=Start-Process -FilePath $env:ComSpec -ArgumentList '/d','/c','npm.cmd ci --omit=dev --ignore-scripts --no-audit --no-fund' -WorkingDirectory $upstream -PassThru -Wait -WindowStyle Hidden -RedirectStandardOutput $output -RedirectStandardError $errorLog
    if($child.ExitCode -ne 0 -or !(Test-Path -LiteralPath $deps -PathType Leaf)) { throw ('RUNTIME_INSTALL_FAILED: see '+$errorLog) }
}
if($hasGemini -and !(Test-Path -LiteralPath $geminiDeps -PathType Leaf)) {
    $geminiDir=Join-Path $root 'transports/gemini'
    $output=Join-Path $root 'setup-gemini-npm-output.log';$errorLog=Join-Path $root 'setup-gemini-npm-error.log'
    $child=Start-Process -FilePath $env:ComSpec -ArgumentList '/d','/c','npm.cmd ci --omit=dev --ignore-scripts --no-audit --no-fund' -WorkingDirectory $geminiDir -PassThru -Wait -WindowStyle Hidden -RedirectStandardOutput $output -RedirectStandardError $errorLog
    if($child.ExitCode -ne 0 -or !(Test-Path -LiteralPath $geminiDeps -PathType Leaf)) { throw ('GEMINI_RUNTIME_INSTALL_FAILED: see '+$errorLog) }
}
if($PrepareMigration) {
    Write-Output 'B7_MIGRATION_TARGET_READY. Runtime and empty registry initialized; no Tunnel profile, authorized root or credential was created.'
    return
}
if(!$hasProfile) {
    # Inspect only immediate sibling directories; never scan other drives or recurse.
    $parent=Split-Path -Parent $root
    $legacyCandidates=@()
    foreach($candidate in (Get-ChildItem -LiteralPath $parent -Directory -Force -ErrorAction SilentlyContinue)) {
        $candidateRoot=[IO.Path]::GetFullPath($candidate.FullName).TrimEnd([char]92)
        if($candidateRoot -ieq $root) { continue }
        try {
            Require-Plain $candidateRoot
            if((Test-Path -LiteralPath (Join-Path $candidateRoot '.git')) -or
               (Test-Path -LiteralPath (Join-Path $candidateRoot 'management/instance.local.json'))) { continue }
            $candidateRegistry=Join-Path $candidateRoot 'management/versions.json'
            $candidateProfile=Join-Path $candidateRoot 'engine/profile.local.yaml'
            $candidateAuthorized=Join-Path $candidateRoot 'engine/allowed-root.txt'
            $candidateTunnel=Join-Path $candidateRoot 'transports/openai/bin/tunnel-client.exe'
            if(!(Test-Path -LiteralPath $candidateRegistry -PathType Leaf) -or
               !(Test-Path -LiteralPath $candidateProfile -PathType Leaf) -or
               !(Test-Path -LiteralPath $candidateAuthorized -PathType Leaf) -or
               !(Test-Path -LiteralPath $candidateTunnel -PathType Leaf)) { continue }
            $legacy=Get-Content -LiteralPath $candidateRegistry -Raw -Encoding UTF8|ConvertFrom-Json
            $p6=@($legacy.versions|Where-Object {$_.id -eq 'p6'})
            if($legacy.defaults.version -eq 'p6' -and $p6.Count -eq 1 -and $p6[0].label -match 'v1\.0\.[01]') {
                $legacyCandidates+= $candidateRoot
            }
        } catch { continue }
    }
    if($legacyCandidates.Count -eq 1) {
        $legacyRoot=$legacyCandidates[0]
        Write-Output ('Detected an existing legacy Local DC installation: '+$legacyRoot)
        $choice=Read-Host 'Migrate its configuration into this new GUI installation? Type Y to migrate; any other key starts a fresh setup'
        if($choice -ceq 'Y') {
            $legacyExe=Join-Path $legacyRoot 'transports/openai/bin/tunnel-client.exe'
            if(@(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'"|Where-Object ExecutablePath -eq $legacyExe).Count) {
                throw 'LEGACY_INSTANCE_RUNNING: stop only the old installation, then rerun Setup or use Migrate-LDC-GUI.cmd'
            }
            & (Join-Path $root 'scripts/Migrate-LDC-GUI.ps1') -Source $legacyRoot -Destination $root -Accept
            if(!(Test-Path -LiteralPath $profile -PathType Leaf) -or !(Test-Path -LiteralPath $authorized -PathType Leaf)) {
                throw 'LEGACY_MIGRATION_INCOMPLETE'
            }
            $migratedProfile=[IO.File]::ReadAllText($profile)
            if($migratedProfile -notmatch '(?m)^\s*tunnel_id:\s*"?tunnel_[A-Za-z0-9_-]{8,100}"?\s*$') { throw 'MIGRATED_TUNNEL_PROFILE_INVALID' }
            $migratedRoot=[IO.File]::ReadAllText($authorized).Trim()
            $migratedCanonical=& $node.Source (Join-Path $root 'engine/stdio.mjs') --check-root $migratedRoot
            if($LASTEXITCODE -ne 0 -or [string]$migratedCanonical -cne $migratedRoot) { throw 'MIGRATED_AUTHORIZED_ROOT_INVALID' }
            $hasProfile=$true
        }
    } elseif($legacyCandidates.Count -gt 1) {
        Write-Output 'Multiple legacy installations were found beside this directory. No automatic migration was attempted; use Migrate-LDC-GUI.cmd and select the intended source.'
    }
    if(!$hasProfile) {
        Write-Output 'First-time setup: configure the authorized directory and your own OpenAI Tunnel ID.'
        & (Join-Path $root 'scripts/configure.ps1')
        if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $profile) -or !(Test-Path -LiteralPath $authorized)) { throw 'CONFIGURATION_NOT_COMPLETED' }
    }
}
Write-Output 'B7_FIRST_RUN_READY. Open GUI and configure Runtime Key through Runtime Settings > Credentials.'
if(!$NoGui) {
    $gui=Join-Path $root 'GUI/LocalDC.Gui.exe'
    $running=@(Get-CimInstance Win32_Process -Filter "Name='LocalDC.Gui.exe'" |
        Where-Object {$_.ExecutablePath -eq $gui})
    if($running.Count) {
        Write-Output 'Local DC GUI is already running for this installation.'
    } else {
        Start-Process -FilePath $gui -WorkingDirectory $root -ArgumentList @('--root',('"'+$root+'"'))
    }
}

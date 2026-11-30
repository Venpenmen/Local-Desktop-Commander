#Requires -Version 5.1
[CmdletBinding()]
param([switch]$CheckOnly,[switch]$NoGui)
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
$node=Get-Command node -CommandType Application -ErrorAction Stop
$npm=Get-Command npm.cmd -CommandType Application -ErrorAction Stop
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
$profile=Join-Path $root 'engine/profile.local.yaml';Require-Plain $profile
$authorized=Join-Path $root 'engine/allowed-root.txt';Require-Plain $authorized
$hasProfile=Test-Path -LiteralPath $profile -PathType Leaf
$hasRoot=Test-Path -LiteralPath $authorized -PathType Leaf
if($hasProfile -xor $hasRoot) { throw 'PARTIAL_CONFIGURATION_REFUSED: preserve existing files and repair explicitly; Setup will not overwrite them' }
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
    Write-Output ('B7_SETUP_PREFLIGHT_PASS Node='+$version+' SDK='+$sdk+' config='+$config)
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
if(!$hasProfile) {
    Write-Output 'First-time setup: configure the authorized directory and your own OpenAI Tunnel ID.'
    & (Join-Path $root 'scripts/configure.ps1')
    if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $profile) -or !(Test-Path -LiteralPath $authorized)) { throw 'CONFIGURATION_NOT_COMPLETED' }
}
Write-Output 'B7_FIRST_RUN_READY. Open GUI and configure Runtime Key through Runtime Settings > Credentials.'
if(!$NoGui) {
    $gui=Join-Path $root 'GUI/LocalDC.Gui.exe'
    Start-Process -FilePath $gui -WorkingDirectory $root -ArgumentList @('--root',('"'+$root+'"'))
}

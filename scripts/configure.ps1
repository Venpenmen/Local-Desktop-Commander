#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$AuthorizedDirectory,
    [string]$TunnelId,
    [ValidateSet('files','terminal')][string]$Mode='files'
)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd([char]92)
. (Join-Path $root 'management/LDC-Instance.ps1')
if ((Resolve-LdcInstance $root).transport -eq 'local-dev') { throw 'LOCAL_DEV_INSTANCE_REFUSED' }
$profile=Join-Path $root 'engine/profile.local.yaml'
$rootFile=Join-Path $root 'engine/allowed-root.txt'
$registry=Join-Path $root 'management/versions.json'
foreach($path in @($profile,$rootFile)) {
    if(Test-Path -LiteralPath $path) { throw ('CONFIG_ALREADY_EXISTS: '+(Split-Path $path -Leaf)+'; existing settings were not changed') }
}
if(!(Test-Path -LiteralPath $registry -PathType Leaf)) { throw 'VERSION_REGISTRY_MISSING; run Setup first' }
$exe=Join-Path $root 'transports/openai/bin/tunnel-client.exe'
if(@(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'" | Where-Object ExecutablePath -eq $exe).Count) { throw 'STOP_THIS_INSTALLATION_BEFORE_CONFIGURING' }
if(!$AuthorizedDirectory) { $AuthorizedDirectory=Read-Host 'Authorized directory (absolute local path)' }
if(!$TunnelId) { $TunnelId=Read-Host 'Existing OpenAI Tunnel ID' }
if($TunnelId -notmatch '^tunnel_[a-zA-Z0-9_-]{8,100}$') { throw 'INVALID_TUNNEL_ID' }
$modeChoice=Read-Host 'Default tools: F = Files (14 tools), T = Terminal (21 tools) [F]'
if([string]::IsNullOrWhiteSpace($modeChoice) -or $modeChoice.Trim().ToUpperInvariant() -eq 'F') { $Mode='files' }
elseif($modeChoice.Trim().ToUpperInvariant() -eq 'T') { Write-Warning 'Terminal commands run as the current Windows user, even in Restricted mode.'; $Mode='terminal' }
else { throw 'INVALID_DEFAULT_TOOL_MODE' }
$canonical=& node (Join-Path $root 'engine/stdio.mjs') --check-root $AuthorizedDirectory
if($LASTEXITCODE -ne 0 -or !$canonical) { throw 'AUTHORIZED_DIRECTORY_VALIDATION_FAILED' }
$template=[IO.File]::ReadAllText((Join-Path $root 'transports/openai/profile.example.yaml'))
if(([regex]::Matches($template,'TUNNEL_ID_PLACEHOLDER')).Count -ne 1) { throw 'INVALID_PROFILE_TEMPLATE' }
$v=Get-Content -LiteralPath $registry -Raw -Encoding UTF8|ConvertFrom-Json
if($v.defaults.version -ne 'p6' -or $v.rollback.version -ne 'p6' -or @($v.versions|Where-Object id -eq 'p6').Count -ne 1) { throw 'UNSUPPORTED_VERSION_REGISTRY' }
$confirm=Read-Host 'Save this directory, Tunnel ID and default mode? Type Y'
if($confirm -cne 'Y') { Write-Output 'CONFIGURATION_CANCELLED_NO_CHANGES';return }
$tmpRoot=$rootFile+'.setup-tmp'
$tmpProfile=$profile+'.setup-tmp'
$tmpRegistry=$registry+'.setup-tmp'
$backupRegistry=$registry+'.setup-backup'
$created=@();$registryReplaced=$false
try {
    if((Test-Path -LiteralPath $tmpRoot) -or (Test-Path -LiteralPath $tmpProfile) -or (Test-Path -LiteralPath $tmpRegistry) -or (Test-Path -LiteralPath $backupRegistry)) {
        throw 'STALE_SETUP_TEMPORARY_FILE; inspect and remove only after backup'
    }
    [IO.File]::WriteAllText($tmpRoot,[string]$canonical,[Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($tmpProfile,$template.Replace('TUNNEL_ID_PLACEHOLDER',$TunnelId),[Text.UTF8Encoding]::new($false))
    $v.defaults.mode=$Mode
    $v.rollback.mode=$Mode
    [IO.File]::WriteAllText($tmpRegistry,($v|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
    if((Test-Path -LiteralPath $rootFile) -or (Test-Path -LiteralPath $profile)) { throw 'CONFIG_CHANGED_DURING_SETUP' }
    [IO.File]::Move($tmpRoot,$rootFile);$created+=$rootFile
    [IO.File]::Move($tmpProfile,$profile);$created+=$profile
    [IO.File]::Replace($tmpRegistry,$registry,$backupRegistry,$true);$registryReplaced=$true
    Remove-Item -LiteralPath $backupRegistry -Force
    Write-Output 'CONFIGURATION_PASS. Runtime Key is entered later through GUI > Runtime Settings > Credentials.'
} catch {
    $failure=$_.Exception.Message
    if($registryReplaced -and (Test-Path -LiteralPath $backupRegistry)) {
        [IO.File]::Replace($backupRegistry,$registry,$null,$true)
    }
    foreach($path in $created) { if(Test-Path -LiteralPath $path) { [IO.File]::Delete($path) } }
    throw ('CONFIGURATION_ROLLED_BACK: '+$failure)
} finally {
    foreach($path in @($tmpRoot,$tmpProfile,$tmpRegistry,$backupRegistry)) { if(Test-Path -LiteralPath $path) { [IO.File]::Delete($path) } }
}

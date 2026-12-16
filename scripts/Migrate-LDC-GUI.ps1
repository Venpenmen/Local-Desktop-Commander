#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Source,
    [string]$Destination,
    [switch]$Accept,
    [int]$TestFailAfterFiles=0
)
$ErrorActionPreference='Stop'
if(!$Destination){$Destination=Split-Path -Parent $PSScriptRoot}
$old=[IO.Path]::GetFullPath($Source).TrimEnd([char]92)
$new=[IO.Path]::GetFullPath($Destination).TrimEnd([char]92)
function Assert-Ordinary([string]$path){
    for($p=$path;$p;$p=Split-Path -Parent $p){
        $i=Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        if($i -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'REPARSE_PATH_REFUSED'}
        $parent=Split-Path -Parent $p
        if($parent -eq $p){break}
    }
}
Assert-Ordinary $old
Assert-Ordinary $new
if($old -eq $new -or (Test-Path -LiteralPath (Join-Path $old '.git')) -or
    (Test-Path -LiteralPath (Join-Path $new '.git'))){throw 'MIGRATION_REQUIRES_DEPLOYED_DIRECTORIES'}
$oldRegister=Join-Path $old 'management/versions.json'
$newRegister=Join-Path $new 'management/versions.json'
$oldProfile=Join-Path $old 'engine/profile.local.yaml'
$oldRoot=Join-Path $old 'engine/allowed-root.txt'
foreach($f in @($oldRegister,$oldProfile,$oldRoot,$newRegister,(Join-Path $new 'GUI/LocalDC.Gui.exe'),
    (Join-Path $new 'management/LDC-Instance.ps1'),(Join-Path $new 'engine/stdio.mjs'))){
    Assert-Ordinary $f
    if(!(Test-Path -LiteralPath $f -PathType Leaf)){throw ('MISSING_MIGRATION_FILE: '+(Split-Path $f -Leaf))}
}
$sourceRegistry=Get-Content -LiteralPath $oldRegister -Raw -Encoding UTF8|ConvertFrom-Json
$oldLabels=@($sourceRegistry.versions|Where-Object {$_.id -eq 'p6'})
if($oldLabels.Count -ne 1 -or $oldLabels[0].label -notmatch 'v1\.0\.[01]' -or
    $sourceRegistry.defaults.version -ne 'p6' -or $sourceRegistry.defaults.mode -notin @('files','terminal')){
    throw 'UNSUPPORTED_SOURCE_VERSION'
}
$sourceMode=[string]$sourceRegistry.defaults.mode
$oldTunnel=Join-Path $old 'transports/openai/bin/tunnel-client.exe'
Assert-Ordinary $oldTunnel
if(!(Test-Path -LiteralPath $oldTunnel -PathType Leaf)){throw 'MISSING_SOURCE_TUNNEL_CLIENT'}
$sourceProfileText=[IO.File]::ReadAllText($oldProfile)
$tunnelMatches=[regex]::Matches($sourceProfileText,'(?m)^\s*tunnel_id:\s*"?tunnel_[A-Za-z0-9_-]{8,100}"?\s*$')
if($tunnelMatches.Count -ne 1){throw 'INVALID_SOURCE_TUNNEL_PROFILE'}
$running=@(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'" |
    Where-Object {$_.ExecutablePath -eq $oldTunnel})
if($running.Count){throw 'SOURCE_INSTANCE_RUNNING'}
$authorizedRoot=[IO.File]::ReadAllText($oldRoot).Trim()
$canonicalRoot=& node (Join-Path $new 'engine/stdio.mjs') --check-root $authorizedRoot
if($LASTEXITCODE -ne 0 -or [string]$canonicalRoot -ne $authorizedRoot){throw 'INVALID_SOURCE_ROOT'}
$modeFile=Join-Path $old 'engine/access-mode.txt'
Assert-Ordinary $modeFile
$access='restricted'
if(Test-Path -LiteralPath $modeFile -PathType Leaf){$access=([IO.File]::ReadAllText($modeFile)).Trim().ToLowerInvariant()}
if($access -notin @('restricted','full')){throw 'INVALID_SOURCE_ACCESS'}
. (Join-Path $new 'management/LDC-Instance.ps1')
$targetInstance=Resolve-LdcInstance $new
if($targetInstance.id -ne 'hosted' -or $targetInstance.transport -ne 'openai'){throw 'TARGET_NOT_HOSTED'}
$storeRoot=Join-Path $env:LOCALAPPDATA 'LocalDC-Instances'
$targetStore=Join-Path $storeRoot $targetInstance.key
$sourceStore=Join-Path $env:LOCALAPPDATA 'LocalDC-Portable'
Assert-Ordinary $sourceStore
Assert-Ordinary $targetStore
$paths=@(
    [pscustomobject]@{from=$oldProfile;to=(Join-Path $new 'engine/profile.local.yaml')},
    [pscustomobject]@{from=$oldRoot;to=(Join-Path $new 'engine/allowed-root.txt')}
)
$networkOld=Join-Path $sourceStore 'network.json'
$credOld=Join-Path $sourceStore 'tunnel.dpapi'
$credentialNeedsReentry=$true
if(Test-Path -LiteralPath $credOld -PathType Leaf){
    Assert-Ordinary $credOld
    try {
        $encrypted=Get-Content -LiteralPath $credOld -Raw
        $secure=$encrypted|ConvertTo-SecureString
        $secure.Dispose()
        $paths+= [pscustomobject]@{from=$credOld;to=(Join-Path $targetStore 'tunnel.dpapi')}
        $credentialNeedsReentry=$false
    } catch {
        Write-Output 'DPAPI credential cannot be decrypted in this Windows account; continuing migration without copying it. Re-enter the Runtime Key securely in the new GUI.'
    }
}
if(Test-Path -LiteralPath $networkOld -PathType Leaf){
    Assert-Ordinary $networkOld
    $value=Get-Content -LiteralPath $networkOld -Raw|ConvertFrom-Json
    if($value.proxy -notmatch '^http://(?:127\.0\.0\.1|localhost):([0-9]{1,5})$' -or [int]$Matches[1] -lt 1 -or [int]$Matches[1] -gt 65535){throw 'INVALID_SOURCE_PROXY'}
    $paths+= [pscustomobject]@{from=$networkOld;to=(Join-Path $targetStore 'network.json')}
}
foreach($pair in $paths){
    Assert-Ordinary $pair.to
    if(Test-Path -LiteralPath $pair.to){throw ('TARGET_ALREADY_CONFIGURED: '+(Split-Path $pair.to -Leaf))}
}
$destAccess=Join-Path $new 'engine/access-mode.txt'
Assert-Ordinary $destAccess
if(Test-Path -LiteralPath $destAccess){throw 'TARGET_ALREADY_CONFIGURED: access-mode.txt'}
$targetRegistryRaw=[IO.File]::ReadAllText($newRegister)
$targetRegistry=$targetRegistryRaw|ConvertFrom-Json
if($targetRegistry.defaults.version -ne 'p6' -or $targetRegistry.rollback.version -ne 'p6' -or
    @($targetRegistry.versions|Where-Object {$_.id -eq 'p6'}).Count -ne 1){throw 'TARGET_REGISTRY_NOT_FRESH'}
if(!$Accept -and (Read-Host 'Copy approved legacy configuration to the new GUI install? Type Y') -cne 'Y'){
    Write-Output 'MIGRATION_CANCELLED'
    exit 2
}
$copied=New-Object 'Collections.Generic.List[string]'
$registryChanged=$false
try{
    $count=0
    foreach($pair in $paths){
        [IO.Directory]::CreateDirectory((Split-Path -Parent $pair.to))|Out-Null
        [IO.File]::Copy($pair.from,$pair.to,$false)
        $copied.Add($pair.to)
        $count++
        if($TestFailAfterFiles -gt 0 -and $count -ge $TestFailAfterFiles){throw 'INJECTED_MIGRATION_FAILURE'}
    }
    [IO.File]::WriteAllText($destAccess,$access,[Text.UTF8Encoding]::new($false))
    $copied.Add($destAccess)
    $targetRegistry.defaults.mode=$sourceMode
    $targetRegistry.rollback.mode=$sourceMode
    $registryChanged=$true
    [IO.File]::WriteAllText($newRegister,($targetRegistry|ConvertTo-Json -Depth 12),[Text.UTF8Encoding]::new($false))
    $credentialState=if($credentialNeedsReentry){'needs-reentry'}else{'migrated'}
    Write-Output ('MIGRATION_PASS source='+$oldLabels[0].label+' mode='+$sourceMode+
        ' access='+$access+' credential='+$credentialState+' protectedConfig='+$copied.Count)
    Write-Output 'Legacy files and encrypted credential source retained. Test ChatGPT on the new installation before retiring the old one.'
}catch{
    $failure=$_.Exception.Message
    foreach($file in $copied){if(Test-Path -LiteralPath $file){[IO.File]::Delete($file)}}
    if($registryChanged){[IO.File]::WriteAllText($newRegister,$targetRegistryRaw,[Text.UTF8Encoding]::new($false))}
    throw ('MIGRATION_ROLLED_BACK: '+$failure)
}

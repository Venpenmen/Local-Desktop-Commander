#Requires -Version 5.1
[CmdletBinding()]
param(
 [Parameter(Mandatory=$true)][string]$Target,
 [Parameter(Mandatory=$true)][string]$PackageZip,
 [Parameter(Mandatory=$true)][ValidatePattern('^[0-9A-Fa-f]{64}$')][string]$ExpectedSha256,
 [switch]$Accept,
 [int]$TestFailAfterFiles=0
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Ordinary([string]$p){
 for($cursor=[IO.Path]::GetFullPath($p);$cursor;$cursor=Split-Path -Parent $cursor){
  $e=Get-Item -LiteralPath $cursor -Force -ErrorAction SilentlyContinue
  if($e -and ($e.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'REPARSE_PATH'}
  $prev=Split-Path -Parent $cursor
  if($prev -eq $cursor){break}
 }
}
function Sha([string]$p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Resolve-Relative([string]$base,[string]$rel){
 if($rel -cnotmatch '^[A-Za-z0-9._/-]{1,255}$' -or $rel -match '(^|/)\.\.?(/|$)|//|^[./]' -or $rel.Contains('\')){throw 'UNSAFE_ZIP_PATH'}
 $abs=[IO.Path]::GetFullPath((Join-Path $base $rel.Replace('/',[IO.Path]::DirectorySeparatorChar)))
 $prefix=[IO.Path]::GetFullPath($base).TrimEnd([char]92)+[IO.Path]::DirectorySeparatorChar
 if(!$abs.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'PATH_ESCAPE'}
 Ordinary $abs
 return $abs
}
$target=[IO.Path]::GetFullPath($Target).TrimEnd([char]92)
$zip=[IO.Path]::GetFullPath($PackageZip)
Ordinary $target
Ordinary $zip
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'management/LDC-Installation.ps1')
$guard=Enter-LdcMaintenance $target
try{
$journal=Join-Path $target '.ldc-maintenance.json'
Ordinary $journal
function Save-Phase([string]$phase){
 $tmp=$journal+'.'+[guid]::NewGuid().ToString('N')
 $data=@{id=$name;phase=$phase;package=$ExpectedSha256}|ConvertTo-Json
 [IO.File]::WriteAllText($tmp,$data)
 if([IO.File]::Exists($journal)){[IO.File]::Replace($tmp,$journal,($tmp+'.prev'));[IO.File]::Delete($tmp+'.prev')}
 else{[IO.File]::Move($tmp,$journal)}
}
function Assert-InstallStopped{
 $manager=Join-Path $target 'management/LDC.ps1'
 $workers=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'"|Where-Object {
  $_.CommandLine -and $_.CommandLine.IndexOf($manager,[StringComparison]::OrdinalIgnoreCase) -ge 0 -and $_.CommandLine -match '(?i)-Action\s+"?Launch'
 })
 if($workers.Count){throw 'INSTALL_RUNNING'}
}
function Restore-Install{
 Save-Phase 'ROLLING_BACK'
 try{
  $list=Resolve-Relative $backup 'backup-manifest.json'
  foreach($row in ([IO.File]::ReadAllText($list)|ConvertFrom-Json)){
   $dest=Resolve-Relative $target $row.rel
   $old=Resolve-Relative $backup $row.rel
   if($row.modules){
    if($row.rel -notin 'engine/upstream/node_modules','transports/gemini/node_modules'){throw 'INVALID_MODULE_PATH'}
    if([IO.Directory]::Exists($old) -or !$row.existed){
     if([IO.Directory]::Exists($dest)){[IO.Directory]::Move($dest,($dest+'.failed-'+[guid]::NewGuid().ToString('N')))}
     if($row.existed){[IO.Directory]::Move($old,$dest)}
    }
   }elseif($row.existed){
    if($row.PSObject.Properties['retired'] -and [IO.File]::Exists($dest)){continue}
    if((Sha $old) -cne $row.oldSha){throw 'INVALID_BACKUP'}
    if(![IO.File]::Exists($dest) -or (Sha $dest) -cne $row.oldSha){[IO.File]::Copy($old,$dest,$true)}
    if((Sha $dest) -cne $row.oldSha){throw 'RESTORE_SHA_MISMATCH'}
   }elseif([IO.File]::Exists($dest)){[IO.File]::Delete($dest)}
  }
  [IO.File]::Delete($journal)
 }catch{Save-Phase 'RECOVERY_REQUIRED';throw "RECOVERY_FAILED: $_"}
}
if(!(Test-Path -LiteralPath $target -PathType Container) -or
 (Test-Path -LiteralPath (Join-Path $target '.git')) -or
 (Test-Path -LiteralPath (Join-Path $target 'management/instance.local.json')) -or
 !(Test-Path -LiteralPath (Join-Path $target 'GUI/LocalDC.Gui.exe')) -or
 !(Test-Path -LiteralPath (Join-Path $target 'management/LDC-CLI.ps1'))){
 throw 'UNSUPPORTED_INSTALL'
}
if(!(Test-Path -LiteralPath $zip -PathType Leaf) -or (Get-Item -LiteralPath $zip).Length -gt 2147483648L -or
 (Sha $zip) -cne $ExpectedSha256.ToLowerInvariant()){throw 'PACKAGE_SHA_MISMATCH'}
$exe=Join-Path $target 'transports/openai/bin/tunnel-client.exe'
$gui=Join-Path $target 'GUI/LocalDC.Gui.exe'
$live=@(Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -eq $exe -or $_.ExecutablePath -eq $gui})
# A Gemini host is a node.exe child, not tunnel-client.exe; never overwrite a live adapter.
$geminiHost=Join-Path $target 'transports/gemini/host.mjs'
$liveGemini=@(Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object {
    $_.CommandLine -and $_.CommandLine.IndexOf($geminiHost,[StringComparison]::OrdinalIgnoreCase) -ge 0
})
Assert-InstallStopped
if($live.Count -or $liveGemini.Count){throw 'INSTALL_RUNNING'}
if([IO.File]::Exists($journal)){
 $pending=[IO.File]::ReadAllText($journal)|ConvertFrom-Json
 if($pending.id -cnotmatch '^[a-f0-9]{32}$' -or $pending.package -ne $ExpectedSha256){throw 'ORIGINAL_UPDATE_PACKAGE_REQUIRED'}
 $name=$pending.id
 $backup=Join-Path $target ('upgrade-backups/b7-'+$name)
 Ordinary $backup
 if(!$Accept -and (Read-Host 'Recover interrupted update? Type Y') -cne 'Y'){throw 'RECOVERY_CANCELLED'}
 if($pending.phase -in 'APPLYING','VERIFYING','ROLLING_BACK','RECOVERY_REQUIRED'){Restore-Install}
 elseif($pending.phase -in 'PRECHECK','STAGED','BACKED_UP','COMMITTED'){[IO.File]::Delete($journal)}
 else{throw 'INVALID_TRANSACTION'}
 Write-Output 'RECOVERY_COMPLETE: check installed version before attempting another update'
 return
}
$archive=[IO.Compression.ZipFile]::OpenRead($zip)
$entries=@()
try{
 if($archive.Entries.Count -lt 25 -or $archive.Entries.Count -gt 2000){throw 'INVALID_PACKAGE'}
 $seen=New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
 $bytes=[long]0
 foreach($e in $archive.Entries){
  $rel=$e.FullName.Replace('\','/')
  if($rel.EndsWith('/')){continue}
  if($rel -match '(?i)(^|/)(?:runtime|node_modules|credentials|test-runtime|\.git)(/|$)' -or
    $rel -match '(?i)(^|/)(?:gemini\.initialized|profile\.local\.yaml|allowed-root\.txt|access-mode\.txt|versions\.json|instance\.local\.json|.*\.dpapi|.*\.env)$'){throw 'PRIVATE_PATH_IN_UPDATE'}
  if($rel -notmatch '^(?:GUI/|engine/(?:upstream/|ripgrep/|ripgrep-LICENSE$|stdio\.mjs$|LocalDC\.ps1$)|management/(?:relay\.mjs$|[A-Za-z0-9.-]+\.ps1$|versions\.example\.json$)|transports/openai/|transports/gemini/(?:[A-Za-z0-9_-]+\.mjs|(?:package|package-lock|manifest)\.json)|transports/remote-mcp/profiles/[A-Za-z0-9_-]+\.mjs$|transports/claude/manifest\.json$|scripts/|docs/|README(?:\.zh-CN)?\.md$|LICENSE$|SECURITY\.md$|THIRD_PARTY_NOTICES\.md$|(?:B7-RC-MANIFEST|LDC-RELEASE-MANIFEST)\.json$|(?:Setup|Start|Migrate|Update|Upgrade-Existing|LDC-Manager)[A-Za-z0-9-]*\.cmd$)'){
   throw ('UNEXPECTED_UPDATE_PATH: '+$rel)
  }
  if(!$seen.Add($rel)){throw 'DUPLICATE_ENTRY'}
  if((($e.ExternalAttributes -shr 16) -band 0xF000) -eq 0xA000){throw 'SYMLINK_NOT_ALLOWED'}
  $bytes+=[long]$e.Length
  if($bytes -gt 4294967296L -or ([long]$e.CompressedLength -gt 0 -and
     [long]$e.Length -gt 1500L*[long]$e.CompressedLength)){throw 'PACKAGE_TOO_LARGE'}
  $null=Resolve-Relative $target $rel
  $entries+= [pscustomobject]@{entry=$e;rel=$rel;sha256=$null}
 }
 if(!@($entries|Where-Object {$_.rel -eq 'GUI/LocalDC.Gui.exe'}).Count -or
    !@($entries|Where-Object {$_.rel -eq 'management/LDC-CLI.ps1'}).Count){throw 'REQUIRED_FILE_MISSING'}
 if(!$Accept -and (Read-Host 'Confirm stopped installation upgrade? Type Y') -cne 'Y'){
    Write-Output 'UPGRADE_CANCELLED';return
 }
 $name=[guid]::NewGuid().ToString('N')
 $stage=Join-Path $target ('.ldc-stage-'+$name.Substring(0,12))
 $backup=Join-Path $target ('upgrade-backups/b7-'+$name)
 Ordinary $stage
 Ordinary $backup
 [IO.Directory]::CreateDirectory($stage)|Out-Null
 [IO.Directory]::CreateDirectory($backup)|Out-Null
 $records=New-Object 'Collections.Generic.List[object]'
 $changed=$false
 try{
  if([IO.DriveInfo]::new([IO.Path]::GetPathRoot($target)).AvailableFreeSpace -lt (2*$bytes+512MB)){throw 'INSUFFICIENT_SPACE'}
  Save-Phase 'PRECHECK'
  foreach($row in $entries){
   $tmp=Resolve-Relative $stage $row.rel
   [IO.Directory]::CreateDirectory((Split-Path -Parent $tmp))|Out-Null
   [IO.Compression.ZipFileExtensions]::ExtractToFile($row.entry,$tmp,$false)
   $row.sha256=Sha $tmp
  }
  $publicManifest=Join-Path $stage 'LDC-RELEASE-MANIFEST.json'
  $releaseVersion=if(Test-Path -LiteralPath $publicManifest){
    [string](([IO.File]::ReadAllText($publicManifest)|ConvertFrom-Json).version)
  }else{''}
  if($releaseVersion -notmatch '^\d+\.\d+\.\d+$' -or [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $stage 'GUI/LocalDC.Gui.exe')).FileVersion -ne ($releaseVersion+'.0')){throw 'UNSUPPORTED_TARGET_VERSION'}
  $release=[IO.File]::ReadAllText($publicManifest)|ConvertFrom-Json
  foreach($required in 'management/relay.mjs','management/LDC-Routes.ps1','management/LDC-RouteControl.ps1','management/LDC-Core.ps1','management/LDC-Protocol.ps1','management/LDC-Claude.ps1','engine/stdio.mjs','engine/upstream/dist/index.js','transports/gemini/host.mjs','transports/remote-mcp/profiles/gemini.mjs','transports/remote-mcp/profiles/claude.mjs','transports/claude/manifest.json','scripts/FirstRun-GUI.ps1','management/LDC-Installation.ps1','management/LDC-Verify.ps1'){
   if(!$seen.Contains($required)){throw 'INCOMPLETE_RELEASE_PACKAGE'}
  }
  if($release.product -ne 'Local Desktop Commander' -or $release.GUI -ne 'win-x64/self-contained'){throw 'UNSUPPORTED_PACKAGE'}
  $existingManifest=Resolve-Relative $target 'LDC-RELEASE-MANIFEST.json'
  if([IO.File]::Exists($existingManifest)){
   $installed=[IO.File]::ReadAllText($existingManifest)|ConvertFrom-Json
   if([version]$installed.version -gt [version]$releaseVersion){throw 'DOWNGRADE_REFUSED'}
  }
  $dirs=@('engine/upstream')
  $preserve=@{}
  foreach($file in 'engine/allowed-root.txt','engine/profile.local.yaml','engine/access-mode.txt','management/gemini.initialized','management/claude.initialized','management/runtime/selection.json'){
   $private=Resolve-Relative $target $file
   if([IO.File]::Exists($private)){$preserve[$file]=Sha $private}
  }
  if((Test-Path -LiteralPath (Join-Path $target 'management/gemini.initialized')) -or (Test-Path -LiteralPath (Join-Path $target 'management/claude.initialized')) -or (Test-Path -LiteralPath (Join-Path $target 'transports/gemini/node_modules'))){$dirs+='transports/gemini'}
  foreach($d in $dirs){Install-LdcModules (Resolve-Relative $stage $d)}
  Save-Phase 'STAGED'
  if($releaseVersion){
   $rel='management/versions.json'
   $registry=Resolve-Relative $target $rel
   if(!(Test-Path -LiteralPath $registry -PathType Leaf)){throw 'VERSION_REGISTRY_MISSING'}
   $settings=[IO.File]::ReadAllText($registry)|ConvertFrom-Json
   $p6=@($settings.versions|Where-Object {$_.id -eq 'p6'})
   if($p6.Count -ne 1 -or $p6[0].directory -ne 'engine' -or $p6[0].launcher -ne 'LocalDC.ps1'){
    throw 'UNSUPPORTED_VERSION_REGISTRY'
   }
   $p6[0].label='Local DC v'+$releaseVersion
   $p6[0].status='Windows GUI 三端版'
   $tmp=Resolve-Relative $stage $rel
   [IO.File]::WriteAllText($tmp,($settings|ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
   $entries+=[pscustomobject]@{entry=$null;rel=$rel;sha256=(Sha $tmp)}
  }
  $retiring=@()
  if($release.PSObject.Properties['retiredFiles']){
   foreach($item in $release.retiredFiles){
    $rel=[string]$item.path
    if($rel -cnotmatch '^docs/RELEASE-NOTES-v[0-9]+\.[0-9]+\.[0-9]+\.md$' -or $seen.Contains($rel)){throw 'INVALID_RETIREMENT'}
    $dest=Resolve-Relative $target $rel
    if(![IO.File]::Exists($dest)){continue}
    if((Sha $dest) -ne $item.sha256){Write-Warning 'Preserving locally changed historical release notes';continue}
    $prior=Resolve-Relative $backup $rel
    [IO.Directory]::CreateDirectory((Split-Path -Parent $prior))|Out-Null
    [IO.File]::Copy($dest,$prior,$false)
    if((Sha $prior) -ne $item.sha256){throw 'RETIREMENT_BACKUP_FAILED'}
    $records.Add([pscustomobject]@{rel=$rel;modules=$false;existed=$true;oldSha=$item.sha256.ToLowerInvariant();retired=$true})
    $retiring+=$item
   }
  }
  $written=0
  foreach($row in $entries){
   $dest=Resolve-Relative $target $row.rel
   $prior=Resolve-Relative $backup $row.rel
   $exists=Test-Path -LiteralPath $dest -PathType Leaf
   if($exists){
    [IO.Directory]::CreateDirectory((Split-Path -Parent $prior))|Out-Null
    [IO.File]::Copy($dest,$prior,$false)
    $oldHash=Sha $dest
    if((Sha $prior) -cne $oldHash){throw 'BACKUP_HASH_MISMATCH'}
   }else{$oldHash=$null}
   $records.Add([pscustomobject]@{rel=$row.rel;modules=$false;existed=$exists;oldSha=$oldHash})
  }
  foreach($d in $dirs){
   $rel=$d+'/node_modules'
   $dest=Resolve-Relative $target $rel
   $records.Add([pscustomobject]@{rel=$rel;modules=$true;existed=[IO.Directory]::Exists($dest)})
  }
  $recordPath=Join-Path $backup 'backup-manifest.json'
  [IO.File]::WriteAllText($recordPath,($records|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
  Save-Phase 'BACKED_UP'
  if(@(Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -eq $exe -or $_.ExecutablePath -eq $gui -or ($_.Name -eq 'node.exe' -and $_.CommandLine -and $_.CommandLine.IndexOf($geminiHost,[StringComparison]::OrdinalIgnoreCase) -ge 0)}).Count){throw 'INSTALL_RUNNING'}
  Assert-InstallStopped
  Save-Phase 'APPLYING'
  $changed=$true
  foreach($row in $entries){
   $dest=Resolve-Relative $target $row.rel
   [IO.Directory]::CreateDirectory((Split-Path -Parent $dest))|Out-Null
   $changed=$true
   [IO.File]::Copy((Resolve-Relative $stage $row.rel),$dest,$true)
   if((Sha $dest) -cne $row.sha256){throw 'UPDATED_FILE_HASH_MISMATCH'}
   $written++
   if($TestFailAfterFiles -gt 0 -and $written -ge $TestFailAfterFiles){throw 'INJECTED_UPDATE_FAILURE'}
  }
  foreach($d in $dirs){
   $rel=$d+'/node_modules'
   $dest=Resolve-Relative $target $rel
   $old=Resolve-Relative $backup $rel
   [IO.Directory]::CreateDirectory((Split-Path -Parent $old))|Out-Null
   if([IO.Directory]::Exists($dest)){[IO.Directory]::Move($dest,$old)}
   [IO.Directory]::Move((Resolve-Relative $stage $rel),$dest)
  }
  foreach($item in $retiring){
   $dest=Resolve-Relative $target $item.path
   if((Sha $dest) -ne $item.sha256){throw 'RETIREMENT_CHANGED'}
   [IO.File]::Delete($dest)
  }
  Save-Phase 'VERIFYING'
  foreach($d in $dirs){if(!(Test-LdcModules (Resolve-Relative $target $d))){throw 'MODULE_VERIFY_FAILED'}}
  if([Diagnostics.FileVersionInfo]::GetVersionInfo($gui).FileVersion -ne ($releaseVersion+'.0')){throw 'VERSION_MISMATCH'}
  . (Join-Path (Split-Path -Parent $PSScriptRoot) 'management/LDC-Verify.ps1')
  Invoke-LdcManagementVerification $target (Resolve-Relative $backup 'verification.jsonl')
  foreach($file in $preserve.Keys){
   if((Sha (Resolve-Relative $target $file)) -ne $preserve[$file]){throw 'CONFIGURATION_CHANGED'}
  }
  Save-Phase 'COMMITTED'
  $changed=$false
  [IO.File]::Delete($journal)
  Write-Output ('B7_SOFTWARE_UPDATE_PASS files='+$written)
  Write-Output ('BACKUP_DIRECTORY '+$backup)
 }catch{
  $reason=$_.Exception.Message
  if($reason -like 'MANAGEMENT_VERIFICATION_FAILED*'){Write-Warning ('Verification evidence: '+$backup+'\verification.jsonl')}
  if($changed){Restore-Install}else{[IO.File]::Delete($journal)}
  throw ('B7_UPDATE_ROLLED_BACK: '+$reason)
 }finally{
  if(Test-Path -LiteralPath $stage){
   try{Ordinary $stage;[IO.Directory]::Delete($stage,$true)}catch{Write-Warning 'Staging cleanup incomplete'}
  }
 }
}finally{$archive.Dispose()}

}finally{$guard.ReleaseMutex();$guard.Dispose()}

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
if($live.Count -or $liveGemini.Count){throw 'INSTALL_RUNNING'}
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
    $rel -match '(?i)(^|/)(?:profile\.local\.yaml|allowed-root\.txt|access-mode\.txt|versions\.json|instance\.local\.json|.*\.dpapi|.*\.env)$'){throw 'PRIVATE_PATH_IN_UPDATE'}
  if($rel -notmatch '^(?:GUI/|engine/(?:upstream/|ripgrep/|ripgrep-LICENSE$|stdio\.mjs$|LocalDC\.ps1$)|management/(?:[A-Za-z0-9.-]+\.ps1$|versions\.example\.json$)|transports/openai/|transports/gemini/(?:[A-Za-z0-9_-]+\.mjs|(?:package|package-lock|manifest)\.json)|scripts/|docs/|README(?:\.zh-CN)?\.md$|LICENSE$|SECURITY\.md$|THIRD_PARTY_NOTICES\.md$|(?:B7-RC-MANIFEST|LDC-RELEASE-MANIFEST)\.json$|(?:Setup|Start|Migrate|Update|Upgrade-Existing|LDC-Manager)[A-Za-z0-9-]*\.cmd$)'){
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
 $stage=Join-Path $target ('.ldc-upgrade-staging-'+$name)
 $backup=Join-Path $target ('upgrade-backups/b7-'+$name)
 Ordinary $stage
 Ordinary $backup
 [IO.Directory]::CreateDirectory($stage)|Out-Null
 [IO.Directory]::CreateDirectory($backup)|Out-Null
 $records=New-Object 'Collections.Generic.List[object]'
 $changed=$false
 try{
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
  if($releaseVersion -in @('1.1.1','1.2.0')){
   $rel='management/versions.json'
   $registry=Resolve-Relative $target $rel
   if(!(Test-Path -LiteralPath $registry -PathType Leaf)){throw 'VERSION_REGISTRY_MISSING'}
   $settings=[IO.File]::ReadAllText($registry)|ConvertFrom-Json
   $p6=@($settings.versions|Where-Object {$_.id -eq 'p6'})
   if($p6.Count -ne 1 -or $p6[0].directory -ne 'engine' -or $p6[0].launcher -ne 'LocalDC.ps1'){
    throw 'UNSUPPORTED_VERSION_REGISTRY'
   }
   $p6[0].label='Local DC v'+$releaseVersion
   $p6[0].status=if($releaseVersion -eq '1.2.0'){'Windows GUI 双端版'}else{'Windows GUI 稳定版'}
   $tmp=Resolve-Relative $stage $rel
   [IO.File]::WriteAllText($tmp,($settings|ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
   $entries+=[pscustomobject]@{entry=$null;rel=$rel;sha256=(Sha $tmp)}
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
   $records.Add([pscustomobject]@{rel=$row.rel;existed=$exists;oldSha=$oldHash})
   [IO.Directory]::CreateDirectory((Split-Path -Parent $dest))|Out-Null
   $changed=$true
   [IO.File]::Copy((Resolve-Relative $stage $row.rel),$dest,$true)
   if((Sha $dest) -cne $row.sha256){throw 'UPDATED_FILE_HASH_MISMATCH'}
   $written++
   if($TestFailAfterFiles -gt 0 -and $written -ge $TestFailAfterFiles){throw 'INJECTED_UPDATE_FAILURE'}
  }
  $recordPath=Join-Path $backup 'backup-manifest.json'
  [IO.File]::WriteAllText($recordPath,($records|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
  Write-Output ('B7_SOFTWARE_UPDATE_PASS files='+$written)
  Write-Output ('BACKUP_DIRECTORY '+$backup)
 }catch{
  $reason=$_.Exception.Message
  $restoreErrors=New-Object 'Collections.Generic.List[string]'
  if($changed){
   foreach($row in $records){
    try{
     $dest=Resolve-Relative $target $row.rel
     if($row.existed){
      $old=Resolve-Relative $backup $row.rel
      [IO.File]::Copy($old,$dest,$true)
      if((Sha $dest) -cne $row.oldSha){throw 'RESTORE_SHA_MISMATCH'}
     }elseif(Test-Path -LiteralPath $dest){[IO.File]::Delete($dest)}
    }catch{$restoreErrors.Add($_.Exception.Message)}
   }
  }
  if($restoreErrors.Count){throw ('RECOVERY_FAILED: '+$reason+';'+($restoreErrors -join ';'))}
  throw ('B7_UPDATE_ROLLED_BACK: '+$reason)
 }finally{
  if(Test-Path -LiteralPath $stage){[IO.Directory]::Delete($stage,$true)}
 }
}finally{$archive.Dispose()}

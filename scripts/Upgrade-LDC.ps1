param(
 [Parameter(Mandatory=$true)][string]$Target,
 [Parameter(Mandatory=$true)][string]$Bundle,
 [switch]$Accept,
 [switch]$NoRestart,
 [int]$TestFailAfterFiles=0
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
function Digest([string]$path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Check-File([string]$file,[string]$hash) {
 if (!(Test-Path -LiteralPath $file -PathType Leaf) -or (Digest $file) -cne $hash) { throw "HASH_MISMATCH: $file" }
}
function Local-Relative([string]$base,[string]$rel) {
 if ($rel -cnotmatch '^[a-zA-Z0-9._/-]+$' -or $rel -match '(^|/)\.\.?(/|$)|^[./]|//|:' -or $rel.Contains('\')) { throw "INVALID_PATH: $rel" }
 $out=[IO.Path]::GetFullPath((Join-Path $base ($rel.Replace('/',[IO.Path]::DirectorySeparatorChar))))
 $prefix=[IO.Path]::GetFullPath($base).TrimEnd([char]92)+[IO.Path]::DirectorySeparatorChar
 if(!$out.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'PATH_ESCAPE'}
 if(Test-Path -LiteralPath $out){$leaf=Get-Item -LiteralPath $out -Force;if(($leaf.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw "REPARSE_TARGET: $out"}}
 $cursor=Split-Path -Parent $out
 while($cursor -and $cursor.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) {
  if(Test-Path -LiteralPath $cursor) {
   $item=Get-Item -LiteralPath $cursor -Force
   if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw "REPARSE_PATH: $cursor"}
  }
  $parent=Split-Path -Parent $cursor
  if($parent -eq $cursor){break};$cursor=$parent
 }
 return $out
}
function Owned-Tunnel([string]$exe) {
 @(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'" | Where-Object { $_.ExecutablePath -eq $exe })
}
$root=[IO.Path]::GetFullPath($Target).TrimEnd([char]92)
$bundleRoot=[IO.Path]::GetFullPath($Bundle).TrimEnd([char]92)
if(!(Test-Path (Join-Path $root 'management/LDC-Stable.ps1')) -or !(Test-Path (Join-Path $root 'engine/LocalDC.ps1')) -or !(Test-Path (Join-Path $root 'management/versions.json'))) {throw 'UNSUPPORTED_INSTALL: expected v1.0.0 deployed directory'}
if(Test-Path (Join-Path $root '.git')) {throw 'REFUSE_GIT_WORKTREE: upgrade deployed installations only'}
$manifestPath=Join-Path $bundleRoot 'patch-manifest.json'
$manifest=Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
if($manifest.schema -ne 1 -or $manifest.toVersion -cne '1.0.1' -or @($manifest.files).Count -lt 5 -or @($manifest.files).Count -gt 80) {throw 'INVALID_MANIFEST'}
$rows=@($manifest.files)
$seen=@{}
foreach($row in $rows) {
 $rel=[string]$row.path;$hash=[string]$row.sha256
 if($hash -cnotmatch '^[0-9a-f]{64}$' -or $seen.ContainsKey($rel.ToLowerInvariant())) {throw 'INVALID_FILE_ENTRY'}
 $seen[$rel.ToLowerInvariant()]=$true
 Check-File (Local-Relative (Join-Path $bundleRoot 'payload') $rel) $hash
 $null=Local-Relative $root $rel
}
$registryPath=Join-Path $root 'management/versions.json'
$registry=Get-Content -LiteralPath $registryPath -Raw -Encoding UTF8 | ConvertFrom-Json
if($registry.defaults.version -ne 'p6' -or $registry.rollback.version -ne 'p6') {throw 'UNSUPPORTED_VERSION_REGISTRY'}
if(!(@('files','terminal') -contains [string]$registry.defaults.mode)) {throw 'INVALID_TOOL_MODE'}
$oldLabel=[string](@($registry.versions|Where-Object {$_.id -eq 'p6'})|Select-Object -First 1).label
if($oldLabel -match 'v1\.0\.1') {Write-Output 'ALREADY_UPGRADED: v1.0.1';return}
if($oldLabel -notmatch 'v1\.0\.0') {throw 'UNSUPPORTED_VERSION'}
$access=Join-Path $root 'engine/access-mode.txt'
if(Test-Path -LiteralPath $access) {
 $mode=([IO.File]::ReadAllText($access)).Trim().ToLowerInvariant()
 if($mode -notin @('restricted','full')){throw 'INVALID_ACCESS_MODE'}
}
$node=Get-Command node -CommandType Application -ErrorAction Stop
$nodeModules=Join-Path $root 'engine/upstream/node_modules/@modelcontextprotocol/sdk/package.json'
if(!(Test-Path $nodeModules)){throw 'MISSING_DEPENDENCIES: use scripts/install-runtime.ps1 first'}
$exe=Join-Path $root 'transports/openai/bin/tunnel-client.exe'
if(!(Test-Path $exe)){throw 'MISSING_TUNNEL_CLIENT'}
$running=@(Owned-Tunnel $exe)
if($running.Count -gt 1){throw 'AMBIGUOUS_INSTANCE: multiple owned tunnels'}
Write-Output "LDC v1.0.0 -> v1.0.1 | Mode=$($registry.defaults.mode) | Running=$($running.Count -gt 0)"
Write-Output "Installation: $root"
Write-Output 'Tunnel ID / DPAPI key / workspace / proxy will be retained.'
if(!$Accept -and (Read-Host 'Continue with backup and upgrade? Type Y') -cne 'Y'){Write-Output 'CANCELLED';return}
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$backup=Join-Path $root ('upgrade-backups/v1.0.0-to-v1.0.1-'+$stamp)
$stage=Join-Path $root ('.ldc-upgrade-staging-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $backup,$stage -Force | Out-Null
$backed=@()
$changed=$false
$changedFileCount=0
$success=$false
$wasRunning=($running.Count -eq 1)
$oldMode=[string]$registry.defaults.mode
function Launch-Owned([string]$installation,[string]$mode) {
 $script=Join-Path $installation 'management/LDC-Stable.ps1'
 $arg=@('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+$script+'"'),'-Action','Start','-Mode',$mode)
 $null=Start-Process -FilePath 'powershell.exe' -ArgumentList $arg -WorkingDirectory $installation -WindowStyle Hidden -PassThru
}
function Wait-Owned([string]$installation,[string]$exe,[int]$seconds=40) {
 $urlFile=Join-Path $installation 'engine/runtime/health.url'
 $end=(Get-Date).AddSeconds($seconds)
 while((Get-Date) -lt $end) {
  if(@(Owned-Tunnel $exe).Count -eq 1 -and (Test-Path $urlFile)) {
   try {
    $url=([IO.File]::ReadAllText($urlFile)).Trim()
    if($url -match '^http://127\.0\.0\.1:\d{1,5}/') {
     $test=$url.TrimEnd('/')+'/readyz'
     $response=Invoke-WebRequest -Uri $test -UseBasicParsing -TimeoutSec 3
     if($response.StatusCode -eq 200){return $true}
    }
   }catch{}
  }
  Start-Sleep -Milliseconds 750
 }
 return $false
}
try {
 foreach($row in $rows) {
  $rel=[string]$row.path
  $tmp=Local-Relative $stage $rel
  New-Item -ItemType Directory -Path (Split-Path -Parent $tmp) -Force|Out-Null
  Copy-Item -LiteralPath (Local-Relative (Join-Path $bundleRoot 'payload') $rel) -Destination $tmp
  Check-File $tmp ([string]$row.sha256)
 }
 $origFiles=@($rows|ForEach-Object {[string]$_.path}) + @('management/versions.json')
 foreach($rel in $origFiles) {
  $old=Local-Relative $root $rel
  $dest=Local-Relative $backup $rel
  $exists=Test-Path -LiteralPath $old -PathType Leaf
  $entry=[ordered]@{path=$rel;existed=$exists;sha256=$null}
  if($exists) {
   New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force|Out-Null
   Copy-Item -LiteralPath $old -Destination $dest
   $entry.sha256=Digest $old
   Check-File $dest $entry.sha256
  }
  $backed+= [pscustomobject]$entry
 }
 $backed | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $backup 'backup-manifest.json') -Encoding UTF8
 if($wasRunning) {
  & (Join-Path $root 'engine/LocalDC.ps1') -Action Stop | Out-Null
  Start-Sleep -Milliseconds 500
  if(@(Owned-Tunnel $exe).Count){throw 'TARGET_INSTANCE_STOP_FAILED'}
 }
 foreach($row in $rows) {
  $rel=[string]$row.path
  $dst=Local-Relative $root $rel
  New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force|Out-Null
  $changed=$true
  Copy-Item -LiteralPath (Local-Relative $stage $rel) -Destination $dst -Force
  Check-File $dst ([string]$row.sha256)
  $changedFileCount++
  if($TestFailAfterFiles -gt 0 -and $changedFileCount -ge $TestFailAfterFiles){throw 'INJECTED_UPGRADE_FAILURE'}
 }
 $registry=Get-Content $registryPath -Raw -Encoding UTF8 | ConvertFrom-Json
 foreach($v in @($registry.versions)){if($v.id -eq 'p6'){$v.label='Local DC v1.0.1';$v.status='Stable release 1.0.1'}}
 $instancePath=$root.ToLowerInvariant()
 $sha=[Security.Cryptography.SHA256]::Create()
 try {$hash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($instancePath)))).Replace('-','').Substring(0,16).ToLowerInvariant()} finally {$sha.Dispose()}
 $registry.launchMutex='Local\LDC-tunnel-'+$hash
 $registry | ConvertTo-Json -Depth 12 | Set-Content $registryPath -Encoding UTF8
 $errors=$null;$tokens=$null
 foreach($f in @('management/LDC.ps1','engine/LocalDC.ps1','management/LDC-Dashboard.ps1')) {
  $content=[IO.File]::ReadAllText((Join-Path $root $f))
  [void][Management.Automation.Language.Parser]::ParseInput($content,[ref]$tokens,[ref]$errors)
  if(@($errors).Count){throw 'POWERSHELL_PARSE_FAILED: '+$f}
  $errors=$null
 }
 & node --check (Join-Path $root 'engine/stdio.mjs')
 if($LASTEXITCODE){throw 'NODE_SYNTAX_FAILED'}
 foreach($row in $rows){Check-File (Local-Relative $root ([string]$row.path)) ([string]$row.sha256)}
 if($wasRunning -and !$NoRestart) {
  Launch-Owned $root $oldMode
  if(!(Wait-Owned $root $exe)){throw 'NEW_VERSION_START_FAILED'}
 }
 $success=$true
 Write-Output 'UPGRADE_PASS: v1.0.1'
 Write-Output "BACKUP: $backup"
} catch {
 $problem=$_.Exception.Message
 Write-Output "UPGRADE_FAILED: $problem"
 if($changed -or $wasRunning) {
  $restoreErrors=@()
  foreach($row in $backed) {
   try {
    $dst=Local-Relative $root ([string]$row.path)
    if($row.existed) {
     Copy-Item -LiteralPath (Local-Relative $backup ([string]$row.path)) -Destination $dst -Force
     Check-File $dst ([string]$row.sha256)
    } elseif(Test-Path -LiteralPath $dst) {Remove-Item -LiteralPath $dst -Force}
   } catch {$restoreErrors+= $_.Exception.Message}
  }
  if($wasRunning -and !$NoRestart -and !@(Owned-Tunnel $exe).Count) {
   try {Launch-Owned $root $oldMode;if(!(Wait-Owned $root $exe)){throw 'old service did not recover'}} catch {$restoreErrors+= $_.Exception.Message}
  }
  if($restoreErrors.Count){Write-Output ('RECOVERY_FAILED: '+($restoreErrors -join ' | '))} else {Write-Output 'UPGRADE_ROLLED_BACK'}
 }
 throw $problem
} finally {
 if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue}
 if(!$changed -and !$success -and (Test-Path $backup)){Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue}
}

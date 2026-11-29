param([Parameter(Mandatory=$true)][string]$OriginalZip,[Parameter(Mandatory=$true)][string]$Destination)
$ErrorActionPreference='Stop'
$source=Split-Path -Parent $PSScriptRoot
$original=$OriginalZip
$stage=Join-Path $Destination 'full-stage'
$patchStage=Join-Path $Destination 'patch-stage'
$fullZip=Join-Path $Destination 'LDC-v1.0.1-Windows-x64.zip'
$patchZip=Join-Path $Destination 'LDC-v1.0.0-to-v1.0.1-patch.zip'
if(!(Test-Path $original)){throw 'Original v1.0.0 release ZIP not found'}
if(!(Test-Path (Join-Path $source 'engine/upstream/dist/tools/filesystem.js'))){throw 'Candidate compiled output missing'}
if(Test-Path $Destination){ if(@(Get-ChildItem $Destination -Force).Count){throw 'Refusing overwrite of nonempty release output'} }
New-Item -ItemType Directory -Path $Destination,$stage,$patchStage | Out-Null
Expand-Archive -LiteralPath $original -DestinationPath $stage
$update=@(
 'README.md','README.zh-CN.md','CHANGELOG.md',
 'docs/HOTFIX-ACCESS.md','docs/installation.md','docs/troubleshooting.md','docs/release-checklist.md',
 'engine/LocalDC.ps1','engine/stdio.mjs',
 'engine/upstream/dist/tools/edit.js','engine/upstream/dist/tools/filesystem.js',
 'management/LDC.ps1','management/LDC-Dashboard.ps1',
 'Setup-LDC.cmd','scripts/FirstRun-LDC.ps1','scripts/Upgrade-LDC.ps1'
)
foreach($f in $update){
 $from=Join-Path $source $f
 if(!(Test-Path $from -PathType Leaf)){throw "Candidate file missing: $f"}
 $to=Join-Path $stage $f
 New-Item -ItemType Directory -Path (Split-Path -Parent $to) -Force|Out-Null
 Copy-Item -LiteralPath $from -Destination $to -Force
}
Copy-Item (Join-Path $source 'management/versions.example.json') (Join-Path $stage 'management/versions.json') -Force
$sourceCode=Join-Path $stage 'engine/LocalDC.ps1'
if(([regex]::Matches([IO.File]::ReadAllText($sourceCode),'\[switch\]\$Terminal')).Count -ne 1){throw 'Invalid launcher: duplicated Terminal'}
if(Test-Path (Join-Path $stage 'engine/profile.local.yaml')){throw 'Sensitive profile in full ZIP'}
foreach($f in @('engine/allowed-root.txt','engine/access-mode.txt','engine/runtime','management/runtime','engine/upstream/node_modules','.git')){if(Test-Path (Join-Path $stage $f)){throw "Private or build-only content in ZIP: $f"}}
if(!(Test-Path (Join-Path $stage 'transports/openai/bin/tunnel-client.exe'))){throw 'Tunnel client missing'}
$patchFiles=@($update)
$manifest=[ordered]@{schema=1;fromVersion='1.0.0';toVersion='1.0.1';files=@()}
foreach($f in $patchFiles){
 $from=Join-Path $stage $f
 $dst=Join-Path $patchStage ('payload/'+$f)
 New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force|Out-Null
 Copy-Item -LiteralPath $from -Destination $dst -Force
 $manifest.files+=@{path=$f;sha256=(Get-FileHash $dst -Algorithm SHA256).Hash.ToLowerInvariant()}
}
$manifest|ConvertTo-Json -Depth 6|Set-Content (Join-Path $patchStage 'patch-manifest.json') -Encoding UTF8
Copy-Item (Join-Path $source 'scripts/Upgrade-LDC.ps1') (Join-Path $patchStage 'Upgrade-LDC.ps1')
# No credentials or runtime state in either archive.
foreach($f in @('engine/profile.local.yaml','engine/allowed-root.txt','engine/access-mode.txt','management/versions.json','engine/runtime','management/runtime')) {
 if(Test-Path (Join-Path $patchStage ('payload/'+$f))){throw "Private configuration in patch ZIP: $f"}
}
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $fullZip -CompressionLevel Optimal
Compress-Archive -Path (Join-Path $patchStage '*') -DestinationPath $patchZip -CompressionLevel Optimal
$patchSha=(Get-FileHash $patchZip -Algorithm SHA256).Hash.ToLowerInvariant()
$cmd=@'
@echo off
setlocal
chcp 65001 >nul
set "LDC_PATCH_ROOT=%~dp0"
set "LDC_PATCH_SHA=PATCH_SHA_PLACEHOLDER"
echo Local Desktop Commander v1.0.0 to v1.0.1 offline upgrade
echo The patch ZIP must be next to this CMD file in the existing installation folder.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop';$code=0;$tmp=$null;try{$zip=Join-Path $env:LDC_PATCH_ROOT 'LDC-v1.0.0-to-v1.0.1-patch.zip';if(!(Test-Path -LiteralPath $zip)){throw 'Patch ZIP missing'};if((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant() -cne $env:LDC_PATCH_SHA){throw 'PATCH_ZIP_HASH_MISMATCH'};Add-Type -AssemblyName System.IO.Compression.FileSystem;$tmp=Join-Path $env:TEMP ('ldc-v101-upgrade-'+[guid]::NewGuid().ToString('N'));[IO.Compression.ZipFile]::ExtractToDirectory($zip,$tmp);& (Join-Path $tmp 'Upgrade-LDC.ps1') -Target $env:LDC_PATCH_ROOT -Bundle $tmp;if(!$?){throw 'Upgrade script failed'}}catch{$code=1;Write-Host ('UPGRADE_FAILED: '+$_.Exception.Message) -ForegroundColor Red}finally{if($tmp -and (Test-Path $tmp)){Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue}};exit $code"
if errorlevel 1 (
  echo Upgrade failed. See output and your upgrade-backups directory.
  pause
  exit /b 1
)
echo Upgrade completed. Check LDC menu 7 and your ChatGPT connection.
pause
'@
$cmd=$cmd.Replace('PATCH_SHA_PLACEHOLDER',$patchSha)
[IO.File]::WriteAllText((Join-Path $Destination 'Upgrade-LDC.cmd'),$cmd,[Text.Encoding]::ASCII)
$assets=@('LDC-v1.0.1-Windows-x64.zip','LDC-v1.0.0-to-v1.0.1-patch.zip','Upgrade-LDC.cmd')
($assets|ForEach-Object { ((Get-FileHash (Join-Path $Destination $_) -Algorithm SHA256).Hash.ToLowerInvariant()+'  '+$_) })|Set-Content (Join-Path $Destination 'SHA256SUMS.txt') -Encoding ASCII
Write-Output "PACKAGE_PASS: $Destination"
foreach($x in $assets){Write-Output ((Get-Item (Join-Path $Destination $x)).Name+' '+(Get-Item (Join-Path $Destination $x)).Length)}

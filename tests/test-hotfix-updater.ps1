#Requires -Version 5.1
param([string]$PackageRoot)
$ErrorActionPreference='Stop'
$project=Split-Path -Parent $PSScriptRoot
if([string]::IsNullOrWhiteSpace($PackageRoot)){$package=Join-Path $project 'artifacts\LDC-Hotfix-Discovery-v1.1.0'}else{$package=(Resolve-Path -LiteralPath $PackageRoot).Path}
$baseline=Join-Path $project 'test-runtime\v110-baseline'
$fixtureRoot=Join-Path $project 'test-runtime\hotfix-updater-tests'
if(Test-Path $fixtureRoot){Remove-Item -LiteralPath $fixtureRoot -Recurse -Force}
$null=New-Item -ItemType Directory -Path $fixtureRoot -Force
$original=@{
 'GUI\LocalDC.Gui.exe'='A9DA700BE9CA6748ADCEC4336ED386E81F0A7ABDA5840FC775CC2AE6B8C7FE04'
 'GUI\diagnostics\mcp-inspect.mjs'='EA02F145358B9FE6220442EF2878B4FDF384D98C9C05E77DFCA99B7E4BC62AD3'
}
$new=@{
 'GUI\LocalDC.Gui.exe'='070C43C95CCDEA27179B7990C1B190D60710AFE5D0CBEB5A524ECB7886764B7E'
 'GUI\diagnostics\mcp-inspect.mjs'='E736E8E4E0A331CA4F7D1ADD3FA14565F9AEDF8A1233BE5D28610FEC26BB645E'
}
function New-Fixture([string]$name){
 $root=Join-Path $fixtureRoot $name
 foreach($relative in @('GUI\LocalDC.Gui.exe','GUI\diagnostics\mcp-inspect.mjs','GUI\manifest.json','LDC-RELEASE-MANIFEST.json')){
  $src=Join-Path $baseline $relative;$dst=Join-Path $root $relative
  $null=New-Item -ItemType Directory -Path (Split-Path -Parent $dst) -Force
  Copy-Item -LiteralPath $src -Destination $dst
 }
 return $root
}
function Invoke-Updater([string]$target,[string]$inputText,[string]$updateScript=(Join-Path $package 'Update.ps1')){
 $psi=New-Object Diagnostics.ProcessStartInfo
 $psi.FileName=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $psi.Arguments='-NoProfile -ExecutionPolicy Bypass -File "'+$updateScript+'" -TargetDirectory "'+$target+'"'
 $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 $psi.RedirectStandardInput=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
 $p=[Diagnostics.Process]::Start($psi)
 if($null -ne $inputText){$p.StandardInput.WriteLine($inputText)}
 $p.StandardInput.Close()
 $stdout=$p.StandardOutput.ReadToEnd();$stderr=$p.StandardError.ReadToEnd()
 $p.WaitForExit()
 return [pscustomobject]@{ExitCode=$p.ExitCode;Output=$stdout;Error=$stderr}
}
function Assert-Original([string]$target,[string]$label){
 foreach($relative in $original.Keys){
  $actual=(Get-FileHash -LiteralPath (Join-Path $target $relative) -Algorithm SHA256).Hash
  if($actual -ne $original[$relative]){throw ($label+' changed '+$relative)}
 }
}
function Assert-New([string]$target,[string]$label){
 foreach($relative in $new.Keys){
  $actual=(Get-FileHash -LiteralPath (Join-Path $target $relative) -Algorithm SHA256).Hash
  if($actual -ne $new[$relative]){throw ($label+' hash mismatch '+$relative)}
 }
}

# 1. User cancellation must not change target files or create backup material.
$cancel=New-Fixture 'cancel'
$cancelResult=Invoke-Updater $cancel 'N'
if($cancelResult.ExitCode -ne 0 -or $cancelResult.Output -notmatch 'Cancelled'){throw 'CANCEL_TEST_FAILED'}
Assert-Original $cancel 'cancel'
if(Test-Path (Join-Path $cancel 'LocalDC-Hotfix-Backups')){throw 'CANCEL_CREATED_BACKUP'}
Write-Output 'PASS cancellation leaves target unchanged'

# 2. Unsupported release versions and modified target files must be refused.
$wrongVersion=New-Fixture 'wrong-version'
$manifestPath=Join-Path $wrongVersion 'LDC-RELEASE-MANIFEST.json'
$manifest=Get-Content -LiteralPath $manifestPath -Raw|ConvertFrom-Json
$manifest.version='1.0.1'
$manifest|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $manifestPath -Encoding UTF8
$wrongVersionResult=Invoke-Updater $wrongVersion $null
if($wrongVersionResult.ExitCode -eq 0 -or ($wrongVersionResult.Output+$wrongVersionResult.Error) -notmatch 'not the supported official'){throw 'VERSION_GUARD_TEST_FAILED'}
Assert-Original $wrongVersion 'wrong-version'
$modified=New-Fixture 'modified-target'
Add-Content -LiteralPath (Join-Path $modified 'GUI\diagnostics\mcp-inspect.mjs') -Value '// local modification'
$modifiedResult=Invoke-Updater $modified $null
if($modifiedResult.ExitCode -eq 0 -or ($modifiedResult.Output+$modifiedResult.Error) -notmatch 'matches neither the official'){throw 'TARGET_HASH_GUARD_TEST_FAILED'}
if((Get-FileHash -LiteralPath (Join-Path $modified 'GUI\LocalDC.Gui.exe') -Algorithm SHA256).Hash -ne $original['GUI\LocalDC.Gui.exe']){throw 'TARGET_HASH_GUARD_CHANGED_EXE'}
Write-Output 'PASS version and modified-target guards'

# 3. A tampered payload must be rejected before any target file is changed.
$tamperedPackage=Join-Path $fixtureRoot 'tampered-package'
$null=New-Item -ItemType Directory -Path (Join-Path $tamperedPackage 'payload\GUI\diagnostics') -Force
Copy-Item -LiteralPath (Join-Path $package 'Update.ps1') -Destination $tamperedPackage
Copy-Item -LiteralPath (Join-Path $package 'SHA256SUMS.txt') -Destination $tamperedPackage
Copy-Item -LiteralPath (Join-Path $package 'payload\GUI\diagnostics\mcp-inspect.mjs') -Destination (Join-Path $tamperedPackage 'payload\GUI\diagnostics')
Add-Content -LiteralPath (Join-Path $tamperedPackage 'payload\GUI\diagnostics\mcp-inspect.mjs') -Value '// tampered payload'
$tamperedTarget=New-Fixture 'tampered-target'
$tamperedResult=Invoke-Updater $tamperedTarget $null (Join-Path $tamperedPackage 'Update.ps1')
if($tamperedResult.ExitCode -eq 0 -or ($tamperedResult.Output+$tamperedResult.Error) -notmatch 'payload SHA256 verification failed'){throw 'PAYLOAD_HASH_GUARD_TEST_FAILED'}
Assert-Original $tamperedTarget 'tampered-payload'
Write-Output 'PASS tampered payload rejected before update'

# 4. Normal update must replace only the two expected files and preserve exact backups.
$success=New-Fixture 'success'
$successResult=Invoke-Updater $success 'Y'
if($successResult.ExitCode -ne 0){throw ('UPDATE_TEST_FAILED '+$successResult.Output+' '+$successResult.Error)}
Assert-New $success 'success'
$backup=Get-ChildItem -LiteralPath (Join-Path $success 'LocalDC-Hotfix-Backups') -Directory|Select-Object -First 1
if(!$backup){throw 'BACKUP_DIRECTORY_MISSING'}
foreach($relative in $original.Keys){
 $actual=(Get-FileHash -LiteralPath (Join-Path $backup.FullName $relative) -Algorithm SHA256).Hash
 if($actual -ne $original[$relative]){throw ('BACKUP_HASH_MISMATCH '+$relative)}
}
Write-Output 'PASS successful update and exact file backups'

# 3. Re-running must recognize the already-installed patch and create no second backup.
$backupCount=(Get-ChildItem -LiteralPath (Join-Path $success 'LocalDC-Hotfix-Backups') -Directory).Count
$repeat=Invoke-Updater $success $null
if($repeat.ExitCode -ne 0 -or $repeat.Output -notmatch 'No update is required'){throw 'IDEMPOTENCE_TEST_FAILED'}
if((Get-ChildItem -LiteralPath (Join-Path $success 'LocalDC-Hotfix-Backups') -Directory).Count -ne $backupCount){throw 'IDEMPOTENCE_CREATED_BACKUP'}
Assert-New $success 'repeat'
Write-Output 'PASS idempotent repeat'

# 4. Hold the EXE without delete sharing. The script replaces the first file,
# fails on the EXE, then must restore the first file from its backup.
$rollback=New-Fixture 'rollback'
$lockedExe=Join-Path $rollback 'GUI\LocalDC.Gui.exe'
$lock=[IO.File]::Open($lockedExe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
try{
 $rollbackResult=Invoke-Updater $rollback 'Y'
 if($rollbackResult.ExitCode -eq 0 -or $rollbackResult.Output -notmatch 'ROLLBACK PASS'){throw ('ROLLBACK_INJECTION_NOT_TRIGGERED '+$rollbackResult.Output+' '+$rollbackResult.Error)}
}finally{$lock.Dispose()}
Assert-Original $rollback 'rollback'
Write-Output 'PASS injected second-file failure rolls back first replacement'

Write-Output 'HOTFIX_UPDATER_TEST_PASS 6'

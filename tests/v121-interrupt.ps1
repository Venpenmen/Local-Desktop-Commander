param([string]$PreviousZip,[string]$CandidateZip)
$ErrorActionPreference='Stop'
$root=Join-Path $env:TEMP ('ldc-stop-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$target=Join-Path $root 'install'
$env:LOCALAPPDATA=Join-Path $root 'user'
$env:npm_config_prefer_offline='true'
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path $PreviousZip).Path,$target)
$package=Join-Path $root 'package'
[IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path $CandidateZip).Path,$package)
Copy-Item "$target/management/versions.example.json" "$target/management/versions.json"
$before=@{}
Get-ChildItem $target -Recurse -File|ForEach-Object {$before[$_.FullName]=(Get-FileHash -LiteralPath $_.FullName).Hash}
$helper=Join-Path $package 'scripts/Update-LDC-GUI.ps1'
$fixture=Join-Path $package 'scripts/Interrupt.ps1'
$source=[IO.File]::ReadAllText($helper)
$source=$source.Replace("Save-Phase 'VERIFYING'","Save-Phase 'VERIFYING';[Environment]::Exit(77)")
$source=$source.Replace("Save-Phase 'ROLLING_BACK'","Save-Phase 'ROLLING_BACK';[Environment]::Exit(78)")
[IO.File]::WriteAllText($fixture,$source,[Text.Encoding]::UTF8)
$hash=(Get-FileHash $CandidateZip).Hash
foreach($code in 77,78,0){
 $entry=if($code){$fixture}else{$helper}
 & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $entry -Target $target -PackageZip $CandidateZip -ExpectedSha256 $hash -Accept
 if($LASTEXITCODE -ne $code){throw "EXPECTED_$code GOT_$LASTEXITCODE"}
}
foreach($file in $before.Keys){if((Get-FileHash -LiteralPath $file).Hash -ne $before[$file]){throw 'RESTORE_MISMATCH'}}
if((Get-ChildItem $target -Recurse -File|Where-Object {$_.FullName -notmatch '\\(upgrade-backups|\.ldc-stage-[^\\]*|node_modules.failed-[^\\]*)\\'}).Count -ne $before.Count){throw 'UNEXPECTED_FILES'}
Write-Output "PASS double interruption, restored $($before.Count) files"

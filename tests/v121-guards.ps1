param([string]$PreviousZip,[string]$CandidateZip)
$ErrorActionPreference='Stop'
$base=Join-Path $env:TEMP ('ldc-guard-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$target=Join-Path $base 'install'
$package=Join-Path $base 'distribution'
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path $PreviousZip).Path,$target)
[IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path $CandidateZip).Path,$package)
$env:LOCALAPPDATA=Join-Path $base 'private'
$env:npm_config_cache=Join-Path $base 'empty-cache'
$env:npm_config_offline='true'
Copy-Item "$target/management/versions.example.json" "$target/management/versions.json"
$helper=Join-Path $package 'scripts/Update-LDC-GUI.ps1'
$hash=(Get-FileHash $CandidateZip).Hash
$params=@{Target=$target;PackageZip=(Resolve-Path $CandidateZip).Path;ExpectedSha256=$hash;Accept=$true}
$before=@{}
Get-ChildItem $target -File -Recurse|ForEach-Object {$before[$_.FullName]=(Get-FileHash $_.FullName).Hash}
function Assert-Blocked($entry,$reason){
 try{& $entry @params;throw 'UNEXPECTED_SUCCESS'}catch{if($_.Exception.Message -notlike "*$reason*"){throw}}
 foreach($path in $before.Keys){if((Get-FileHash $path).Hash -ne $before[$path]){throw 'PRECHECK_CHANGED_FILES'}}
 if(Test-Path "$target/.ldc-maintenance.json"){throw 'LEFTOVER_JOURNAL'}
 Write-Output "PASS $reason"
}
$params.ExpectedSha256='0'*64
Assert-Blocked $helper 'PACKAGE_SHA_MISMATCH'
$params.ExpectedSha256=$hash
$copy=Join-Path $package 'scripts/SpaceFixture.ps1'
$scriptText=[IO.File]::ReadAllText($helper)
$space=$scriptText.Replace('[IO.DriveInfo]::new([IO.Path]::GetPathRoot($target)).AvailableFreeSpace','0')
if($space -eq $scriptText){throw 'FAILED_TO_INJECT'}
[IO.File]::WriteAllText($copy,$space,[Text.Encoding]::UTF8)
Assert-Blocked $copy 'INSUFFICIENT_SPACE'
Assert-Blocked $helper 'DEPENDENCY_INSTALL_FAILED'

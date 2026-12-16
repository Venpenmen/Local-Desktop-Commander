param([string]$OldZip,[string]$NewZip)
$ErrorActionPreference='Stop'
$env:npm_config_prefer_offline='true'
$root=Join-Path $env:TEMP ('ldc-perf-'+[guid]::NewGuid().ToString('N').Substring(0,8))
. (Join-Path $PSScriptRoot '../management/LDC-Installation.ps1')
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach($ver in 'a','b'){
 $zip=if($ver -eq 'a'){$OldZip}else{$NewZip}
 [IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path $zip).Path,"$root/$ver")
 Install-LdcModules "$root/$ver/engine/upstream"
}
Write-Output $root

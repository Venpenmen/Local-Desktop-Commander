param([string]$CandidateZip)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$homeDir=Join-Path $env:TEMP ('ldc-setup-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$env:LOCALAPPDATA=Join-Path $homeDir 'local'
$env:npm_config_prefer_offline='true'
foreach($selection in 'ChatGPT','Gemini','Both'){
 $base=Join-Path $homeDir $selection
 [IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path $CandidateZip).Path,$base)
 $setup=Join-Path $base 'scripts/FirstRun-GUI.ps1'
 $answers=@("$base\engine\workspace",'tunnel_OfflineFixture121','F','Y')
 $answers| & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup -NoGui -Provider $selection
 if($LASTEXITCODE){throw "SETUP_FAILED $selection"}
 $chat=Test-Path "$base/engine/profile.local.yaml"
 $gem=Test-Path "$base/transports/gemini/node_modules/.ldc-install.json"
 if($chat -ne ($selection -ne 'Gemini') -or $gem -ne ($selection -ne 'ChatGPT')){throw 'ISOLATION_FAILED'}
 $status='{"protocol":1,"id":"fixture","operation":"state"}'| & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$base/management/LDC-CLI.ps1"|ConvertFrom-Json
 if(!$status.ok -or $status.result.gemini.initialized -ne $gem -or $status.result.installation.chatgpt.initialized -ne $chat){throw "BAD_STATE $selection"}
 Write-Output "PASS $selection"
 if($selection -eq 'ChatGPT'){
  $hash=(Get-FileHash "$base/engine/profile.local.yaml").Hash
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup -NoGui -Provider Gemini
  if($LASTEXITCODE -or (Get-FileHash "$base/engine/profile.local.yaml").Hash -ne $hash){throw 'ADD_PROVIDER_FAILED'}
  Write-Output 'PASS add Gemini'
 }
}

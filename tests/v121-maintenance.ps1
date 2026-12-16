param([Parameter(Mandatory=$true)][string]$CandidateZip)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=(Resolve-Path $CandidateZip).Path
$folder=Join-Path $env:TEMP ('ldc-m-'+[guid]::NewGuid().ToString('N').Substring(0,9))
$env:LOCALAPPDATA=Join-Path $folder 'user'
$env:npm_config_prefer_offline='true'
$old=Join-Path $folder 'legacy'
$target=Join-Path $folder 'new'
foreach($d in $old,$target){[IO.Compression.ZipFile]::ExtractToDirectory($zip,$d)}
$setup=Join-Path $target 'scripts/FirstRun-GUI.ps1'
$exe=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
$profileFile="$target/engine/profile.local.yaml"
$ErrorActionPreference='Continue'
'cancel'| & $exe -NoProfile -ExecutionPolicy Bypass -File $setup -NoGui 2>&1|Out-Null
$ErrorActionPreference='Stop'
if(!$LASTEXITCODE -or (Test-Path "$target/management/versions.json")){throw 'CANCEL_FAILED'}
Write-Output 'PASS cancellation'
$register=Get-Content "$old/management/versions.example.json" -Encoding UTF8 -Raw|ConvertFrom-Json
$register.versions[0].label='Local DC v1.0.1'
$register|ConvertTo-Json -Depth 15|Set-Content "$old/management/versions.json" -Encoding UTF8
[IO.Directory]::CreateDirectory("$old/engine/workspace")|Out-Null
$workspace=(Resolve-Path "$old/engine/workspace").Path
[IO.File]::WriteAllText("$old/engine/allowed-root.txt",$workspace)
[IO.File]::WriteAllText("$old/engine/profile.local.yaml","tunnel_id: tunnel_OfflineLegacy001")
[IO.File]::WriteAllText("$old/engine/access-mode.txt",'restricted')
$portable=Join-Path $env:LOCALAPPDATA 'LocalDC-Portable'
[IO.Directory]::CreateDirectory($portable)|Out-Null
$secure=ConvertTo-SecureString ([guid]::NewGuid().ToString('N')) -AsPlainText -Force
try{$value=$secure|ConvertFrom-SecureString}finally{$secure.Dispose()}
[IO.File]::WriteAllText("$portable/tunnel.dpapi",$value)
[IO.File]::WriteAllText("$portable/network.json",'{"proxy":"http://localhost:7897"}')
& $exe -NoProfile -ExecutionPolicy Bypass -File $setup -NoGui -PrepareMigration
if($LASTEXITCODE){throw 'PREPARATION_FAILED'}
$move=Join-Path $target 'scripts/Migrate-LDC-GUI.ps1'
try{& $move -Source $old -Destination $target -Accept -TestFailAfterFiles 2;throw 'MISSING_FAILURE'}catch{if($_.Exception.Message -notlike '*INJECTED_MIGRATION_FAILURE*'){throw}}
if(Test-Path $profileFile){throw 'ROLLBACK_FAILED'}
& $move -Source $old -Destination $target -Accept
. "$target/management/LDC-Instance.ps1"
$store=Join-Path $env:LOCALAPPDATA ('LocalDC-Instances\'+(Resolve-LdcInstance $target).key)
foreach($file in 'network.json','tunnel.dpapi'){
 if((Get-FileHash "$portable/$file").Hash -ne (Get-FileHash "$store/$file").Hash){throw 'CONFIG_CORRUPTED'}
}
if([IO.File]::ReadAllText("$target/engine/allowed-root.txt") -ne $workspace){throw 'WRONG_ROOT'}
Write-Output 'PASS migration rollback and configuration'
. "$target/management/LDC-Installation.ps1"
$dir="$target/engine/upstream"
if(!(Test-LdcModules $dir)){throw 'INITIAL_LOAD_FAILED'}
foreach($name in 'package.json','package-lock.json'){
 $path=Join-Path $dir $name
 $original=[IO.File]::ReadAllBytes($path)
 [IO.File]::AppendAllText($path,' ')
 if(Test-LdcModules $dir){throw 'MISSING_HASH_CHECK'}
 [IO.File]::WriteAllBytes($path,$original)
}
$path=Join-Path $dir 'node_modules/@modelcontextprotocol/sdk/package.json'
$original=[IO.File]::ReadAllBytes($path)
[IO.File]::WriteAllText($path,'{"version":"0.0.0"}')
if(Test-LdcModules $dir){throw 'CORRUPTION_MISSED'}
[IO.File]::WriteAllBytes($path,$original)
if(!(Test-LdcModules $dir)){throw 'RESTORED_LOAD_FAILED'}
Write-Output 'PASS lock manifest and installed version mismatch'
$hold=Enter-LdcMaintenance $target
try{
 $cmd='{"protocol":1,"id":"lock","operation":"network.set","arguments":{}}'
 $response=$cmd|& $exe -NoProfile -ExecutionPolicy Bypass -File "$target/management/LDC-CLI.ps1"|ConvertFrom-Json
 if($response.error.code -ne 'INSTALL_BUSY'){throw "LOCK_FAILURE $($response.error.code)"}
}finally{$hold.ReleaseMutex();$hold.Dispose()}
Write-Output 'PASS maintenance lock'
[IO.File]::Move("$target/engine/allowed-root.txt","$target/engine/allowed-root.saved")
$prior=(Get-FileHash $profileFile).Hash
$ErrorActionPreference='Continue'
$errors= & $exe -NoProfile -ExecutionPolicy Bypass -File $setup -NoGui -Provider ChatGPT 2>&1
$ErrorActionPreference='Stop'
if(!$LASTEXITCODE -or "$errors" -notmatch 'PARTIAL_CONFIGURATION_REFUSED'){throw 'PARTIAL_PROFILE_MISSED'}
& $exe -NoProfile -ExecutionPolicy Bypass -File $setup -NoGui -Provider Gemini
if($LASTEXITCODE -or (Get-FileHash $profileFile).Hash -ne $prior){throw 'OTHER_PROVIDER_BLOCKED'}
Write-Output 'PASS incomplete ChatGPT config preserved during Gemini setup'

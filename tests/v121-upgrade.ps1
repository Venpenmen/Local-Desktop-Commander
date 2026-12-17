param([string]$PreviousZip,[string]$CandidateZip,[switch]$Inject)
$ErrorActionPreference='Stop'
$base=Split-Path $PSScriptRoot
$target=Join-Path $env:TEMP ('ldc-'+[guid]::NewGuid().ToString('N').Substring(0,10))
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path $PreviousZip).Path,$target)
$env:LOCALAPPDATA=Join-Path $target 'test-user'
$env:npm_config_prefer_offline='true'
Copy-Item "$target/management/versions.example.json" "$target/management/versions.json"
$sentinels=@{}
[IO.Directory]::CreateDirectory("$target/engine/workspace")|Out-Null
[IO.Directory]::CreateDirectory("$target/management/runtime/gemini")|Out-Null
[IO.Directory]::CreateDirectory("$target/engine/upstream/node_modules")|Out-Null
[IO.File]::WriteAllText("$target/engine/upstream/node_modules/fixture.txt",'old')
[IO.File]::WriteAllText("$target/engine/allowed-root.txt","$target\engine\workspace")
[IO.File]::WriteAllText("$target/engine/profile.local.yaml","tunnel_id: tunnel_fixtureoffline121")
[IO.File]::WriteAllText("$target/engine/access-mode.txt",'restricted')
[IO.File]::WriteAllText("$target/engine/workspace/keep.txt",'preserved')
. "$target/management/LDC-Instance.ps1"
$store=Join-Path $env:LOCALAPPDATA ('LocalDC-Instances\'+(Resolve-LdcInstance $target).key)
[IO.Directory]::CreateDirectory($store)|Out-Null
$secret=ConvertTo-SecureString ([guid]::NewGuid().ToString('N')) -AsPlainText -Force
try{$encrypted=$secret|ConvertFrom-SecureString}finally{$secret.Dispose()}
[IO.File]::WriteAllText("$store/tunnel.dpapi",$encrypted)
[IO.File]::WriteAllText("$store/network.json",'{"proxy":"http://127.0.0.1:12345"}')
[IO.File]::WriteAllText("$target/management/runtime/gemini/fixture.dpapi",$encrypted)
foreach($path in "$store/tunnel.dpapi","$store/network.json","$target/engine/allowed-root.txt","$target/engine/profile.local.yaml","$target/engine/access-mode.txt","$target/engine/workspace/keep.txt","$target/management/runtime/gemini/fixture.dpapi"){$sentinels[$path]=(Get-FileHash -LiteralPath $path).Hash}
function Check-Fixture{
 foreach($path in $sentinels.Keys){if((Get-FileHash -LiteralPath $path).Hash -ne $sentinels[$path]){throw 'CONFIG_LOSS'}}
 $decrypted=ConvertTo-SecureString ([IO.File]::ReadAllText("$store/tunnel.dpapi"))
 $decrypted.Dispose()
}
$priorRelease=(Get-Content "$target/LDC-RELEASE-MANIFEST.json" -Raw|ConvertFrom-Json).version
$historical="$target/docs/RELEASE-NOTES-v$priorRelease.md"
$old=(Get-FileHash "$target/GUI/LocalDC.Gui.exe").Hash
$params=@{Target=$target;PackageZip=(Resolve-Path $CandidateZip).Path;ExpectedSha256=(Get-FileHash $CandidateZip).Hash;Accept=$true}
$update=Join-Path $base 'scripts/Update-LDC-GUI.ps1'
if($Inject){
 try{& $update @params -TestFailAfterFiles 17;throw 'INJECTION_MISSED'}catch{if($_.Exception.Message -notmatch 'INJECTED_UPDATE_FAILURE'){throw}}
 if((Get-FileHash "$target/GUI/LocalDC.Gui.exe").Hash -ne $old -or (Test-Path "$target/.ldc-maintenance.json")){throw 'RESTORE_FAILED'}
 Check-Fixture
 Write-Output 'ROLLBACK_PASS'
}
& $update @params
if((Get-Content "$target/LDC-RELEASE-MANIFEST.json" -Raw|ConvertFrom-Json).version -ne '1.2.1'){throw 'WRONG_VERSION'}
Check-Fixture
foreach($rel in 'management/relay.mjs','management/LDC-Routes.ps1','management/LDC-RouteControl.ps1'){
 if((Get-FileHash "$target/$rel").Hash -ne (Get-FileHash "$base/$rel").Hash){throw 'ROUTE_COMPONENT_MISMATCH'}
}
if(Test-Path -LiteralPath $historical){throw 'HISTORICAL_FILE_NOT_RETIRED'}
Write-Output 'UPGRADE_PASS CONFIG_PASS RETIREMENT_PASS'

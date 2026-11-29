param(
 [Parameter(Mandatory=$true)][string]$OriginalZip,
 [Parameter(Mandatory=$true)][string]$Assets,
 [Parameter(Mandatory=$true)][string]$RuntimeDependencies,
 [Parameter(Mandatory=$true)][string]$FixtureRoot
)
$ErrorActionPreference='Stop'
if(Test-Path $FixtureRoot){throw 'Fixture root already exists'}
New-Item -ItemType Directory -Path $FixtureRoot|Out-Null
$full=Join-Path $Assets 'LDC-v1.0.1-Windows-x64.zip'
$patch=Join-Path $Assets 'LDC-v1.0.0-to-v1.0.1-patch.zip'
$cmd=Join-Path $Assets 'Upgrade-LDC.cmd'
$checks=Get-Content (Join-Path $Assets 'SHA256SUMS.txt')
foreach($row in $checks){
 $h,$f=$row -split '  ',2
 if((Get-FileHash (Join-Path $Assets $f) -Algorithm SHA256).Hash.ToLowerInvariant() -ne $h){throw "Asset SHA mismatch $f"}
 Write-Output "ASSET_HASH_PASS: $f"
}
$patchHash=(Get-FileHash $patch -Algorithm SHA256).Hash.ToLowerInvariant()
if(!([IO.File]::ReadAllText($cmd).Contains($patchHash))){throw 'CMD does not pin patch digest'}
Write-Output 'PINNED_CMD_HASH_PASS'
$files=@(tar -tf $full)
foreach($s in @('engine/profile.local.yaml','engine/allowed-root.txt','management/runtime','engine/runtime','engine/upstream/node_modules','.git')){
 if(@($files|Where-Object {$_ -match ([regex]::Escape($s).Replace('/','[\\/]'))}).Count){throw "PRIVATE_IN_RELEASE: $s"}
}
Write-Output 'FULL_ZIP_PRIVATE_DATA_EXCLUSION_PASS'
$fixture=Join-Path $FixtureRoot 'upgrade-cmd'
Expand-Archive -LiteralPath $OriginalZip -DestinationPath $fixture
New-Item -ItemType Junction -Path (Join-Path $fixture 'engine/upstream/node_modules') -Target $RuntimeDependencies | Out-Null
Copy-Item $cmd,$patch -Destination $fixture
$answers=Join-Path $FixtureRoot 'upgrade-answers.txt'
[IO.File]::WriteAllText($answers,"Y`r`n`r`n")
Push-Location $fixture
try {
 $line='type "'+$answers+'" | "'+(Join-Path $fixture 'Upgrade-LDC.cmd')+'"'
 & cmd.exe /d /c $line
 if($LASTEXITCODE){throw "Upgrade-LDC.cmd failed: $LASTEXITCODE"}
} finally {Pop-Location}
$registry=Get-Content (Join-Path $fixture 'management/versions.json') -Raw -Encoding UTF8|ConvertFrom-Json
if($registry.versions[0].label -ne 'Local DC v1.0.1'){throw 'CMD did not upgrade actual fixture'}
Write-Output 'CMD_END_TO_END_PASS'
$clean=Join-Path $FixtureRoot 'fresh'
Expand-Archive -LiteralPath $full -DestinationPath $clean
foreach($entry in @('Setup-LDC.cmd','engine/stdio.mjs','management/LDC.ps1','management/versions.json','transports/openai/bin/tunnel-client.exe','scripts/FirstRun-LDC.ps1')){
 if(!(Test-Path (Join-Path $clean $entry))){throw "Fresh ZIP missing: $entry"}
}
& node --check (Join-Path $clean 'engine/stdio.mjs')
if($LASTEXITCODE){throw 'Fresh engine syntax invalid'}
Write-Output 'FRESH_RELEASE_LAYOUT_AND_SYNTAX_PASS'
# Simulate the private Tunnel ID input against a fresh extraction, without cloud credentials.
# npm.cmd ci will install dependencies from the locked production manifest.
$inputFile=Join-Path $FixtureRoot 'setup-answers.txt'
[IO.File]::WriteAllText($inputFile,"`r`ntunnel_12345678`r`nY`r`n")
Push-Location $clean
try {
 $line='type "'+$inputFile+'" | powershell.exe -NoProfile -ExecutionPolicy Bypass -File "'+(Join-Path $clean 'scripts/FirstRun-LDC.ps1')+'"'
 & cmd.exe /d /c $line
 if($LASTEXITCODE){throw "FirstRun-LDC.ps1 returned $LASTEXITCODE"}
} finally {Pop-Location}
foreach($entry in @('engine/profile.local.yaml','engine/allowed-root.txt','engine/upstream/node_modules/@modelcontextprotocol/sdk/package.json')){
 if(!(Test-Path (Join-Path $clean $entry))){throw "Fresh setup did not create: $entry"}
}
Write-Output 'FRESH_SETUP_WITH_DUMMY_TUNNEL_PASS'
Write-Output 'RELEASE_V101_E2E_LOCAL_PASS'

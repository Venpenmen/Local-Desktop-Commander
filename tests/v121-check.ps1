param([string]$Fixture)
$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot)
$env:DOTNET_ROOT=Join-Path $env:LOCALAPPDATA 'LocalDC-GUI-SDK'
$env:PATH="$env:DOTNET_ROOT;$env:PATH"
$env:LOCALAPPDATA=Join-Path $pwd 'test-runtime/v121-check'
foreach($file in Get-ChildItem management,scripts,tests -Filter '*.ps1' -File){
 $errors=$null
 $null=[Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$null,[ref]$errors)
 if($errors){throw "$file $errors"}
}
& powershell.exe -ExecutionPolicy Bypass -NoProfile -File tests/v121-network.ps1
if($LASTEXITCODE){throw 'NETWORK_FAILED'}
& node.exe --test tests/relay.test.mjs
if($LASTEXITCODE){throw 'RELAY_FAILED'}
& powershell.exe -ExecutionPolicy RemoteSigned -NoProfile -File tests/v121-routes-api.ps1
if($LASTEXITCODE){throw 'ROUTE_API_FAILED'}
& dotnet run --project tests/gui-contract -- --v121
if($LASTEXITCODE){throw 'GUI_FAILED'}
if($Fixture){
 & dotnet run --no-build --project tests/gui-contract -- $Fixture --m2-only
 if($LASTEXITCODE){throw 'M2_GUI_FAILED'}
}
foreach($test in 'gemini-proxy','m2-observability','m2-package-b'){
 & node.exe "tests/$test.test.mjs"
 if($LASTEXITCODE){throw "$test failed"}
}

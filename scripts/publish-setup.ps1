#Requires -Version 5.1
param([switch]$StableRelease)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$dotnet = Join-Path $env:LOCALAPPDATA 'LocalDC-GUI-SDK\dotnet.exe'
if (!(Test-Path -LiteralPath $dotnet -PathType Leaf)) {
    $dotnet = (Get-Command dotnet -ErrorAction Stop).Source
}
$destination = Join-Path $project 'dist\LocalDC-Setup-win-x64'
$exe = Join-Path $destination 'LocalDC-Setup.exe'
& $dotnet publish (Join-Path $project 'setup\LocalDC.Setup.csproj') -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=None -o $destination
if ($LASTEXITCODE -ne 0) { throw 'Setup publish failed' }
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Missing Setup executable' }
Write-Output ("Setup EXE: " + $exe)
Write-Output ("SHA256 Setup: " + (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash)

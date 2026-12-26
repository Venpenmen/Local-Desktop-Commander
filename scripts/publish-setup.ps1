#Requires -Version 5.1
param([switch]$StableRelease, [string]$PayloadZip)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$dotnet = Join-Path $env:LOCALAPPDATA 'LocalDC-GUI-SDK\dotnet.exe'
if (!(Test-Path -LiteralPath $dotnet -PathType Leaf)) {
    $dotnet = (Get-Command dotnet -ErrorAction Stop).Source
}
$destination = Join-Path $project 'dist\LocalDC-Setup-win-x64'
$exe = Join-Path $destination 'LocalDC-Setup.exe'

if (!$PayloadZip) {
    $defaultZip = Join-Path $project 'dist\v1.2.5-rc\LDC-v1.2.5-Windows-x64.zip'
    if (Test-Path -LiteralPath $defaultZip -PathType Leaf) { $PayloadZip = $defaultZip }
}

$extraArgs = @()
$tempShaFile = $null
try {
    if ($PayloadZip) {
        if (!(Test-Path -LiteralPath $PayloadZip -PathType Leaf)) { throw ('PAYLOAD_ZIP_NOT_FOUND: ' + $PayloadZip) }
        $fullZip = [IO.Path]::GetFullPath($PayloadZip)
        $sha = (Get-FileHash -LiteralPath $fullZip -Algorithm SHA256).Hash.ToLowerInvariant()
        $tempShaFile = Join-Path ([IO.Path]::GetTempPath()) ('ldc-setup-payload-' + [guid]::NewGuid().ToString('N') + '.sha256')
        [IO.File]::WriteAllText($tempShaFile, $sha, [Text.UTF8Encoding]::new($false))
        $extraArgs += ('-p:PayloadZipPath=' + $fullZip)
        $extraArgs += ('-p:PayloadShaPath=' + $tempShaFile)
        Write-Output ('Embedding payload: ' + $fullZip + ' (' + $sha + ')')
    }
    & $dotnet publish (Join-Path $project 'setup\LocalDC.Setup.csproj') -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=None @extraArgs -o $destination
    if ($LASTEXITCODE -ne 0) { throw 'Setup publish failed' }
    if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Missing Setup executable' }
    Write-Output ("Setup EXE: " + $exe)
    Write-Output ("Setup Size: " + (Get-Item -LiteralPath $exe).Length + " bytes")
    Write-Output ("SHA256 Setup: " + (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash)
} finally {
    if ($tempShaFile -and [IO.File]::Exists($tempShaFile)) { Remove-Item -LiteralPath $tempShaFile -Force -ErrorAction SilentlyContinue }
}

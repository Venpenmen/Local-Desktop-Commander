#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'management/LDC-Core.ps1')
$entries = @(Get-LdcExtensions)
if ($entries.Count -ne 2 -or @($entries | Where-Object id -eq 'openai').Count -ne 1) {
    throw 'PUBLIC_EXTENSION_COUNT'
}
$openai = @($entries | Where-Object id -eq 'openai')[0]
$gemini = @($entries | Where-Object id -eq 'gemini')[0]
if (!$openai.executable -or $openai.origin -ne 'builtin' -or
    $gemini.executable -or $gemini.origin -ne 'standalone-beta' -or
    'beta-standalone' -notin $gemini.capabilities -or
    $gemini.configuration.control.sharedManager -ne $false) {
    throw 'BETA_GUARD_INVALID'
}
Write-Output 'PASS OpenAI trusted adapter preserved; Gemini Beta advertised as non-executable metadata'
$sample = Join-Path $root 'test-runtime/gemini-invalid-manifest.json'
$null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $sample)
try {
    $raw = [IO.File]::ReadAllText((Join-Path $root 'transports/gemini/manifest.json')) | ConvertFrom-Json
    $raw.entry = '../rogue.mjs'
    [IO.File]::WriteAllText($sample, ($raw | ConvertTo-Json -Depth 12 -Compress), (New-Object Text.UTF8Encoding($false)))
    $failed = $false
    try { $null = Read-LdcExtensionManifest $sample 'standalone-beta' }
    catch { $failed = $_.Exception.Message -eq 'INVALID_MANIFEST' }
    if (!$failed) { throw 'INVALID_MANIFEST_ALLOWED' }
    Write-Output 'PASS Gemini metadata rejects traversal and never grants executable registration'
} finally {
    if (Test-Path -LiteralPath $sample) { Remove-Item -LiteralPath $sample -Force }
}
Write-Output 'M7_GEMINI_EXTENSION_PASS'

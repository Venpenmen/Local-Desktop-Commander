# B7.7-R2 launcher argument regression. No GUI or service process is started.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$start = Get-Content -LiteralPath (Join-Path $repo 'scripts/Start-LDC-GUI.cmd') -Raw
$first = Get-Content -LiteralPath (Join-Path $repo 'scripts/FirstRun-GUI.ps1') -Raw
$migrate = Get-Content -LiteralPath (Join-Path $repo 'scripts/Migrate-LDC-GUI.cmd') -Raw
function Assert([bool]$ok,[string]$name) {
    if (!$ok) { throw ('B7_R2_FAIL: ' + $name) }
    Write-Output ('B7_R2_PASS: ' + $name)
}
Assert ($start.Contains('GetFullPath($env:LDC_ROOT).TrimEnd([char]92)')) 'Start trims trailing backslash'
Assert ($start.Contains("('--root '+[char]34+" + '$root' + "+[char]34)")) 'Start quotes root path'
Assert ($first.Contains('Start-Process -FilePath $gui')) 'Setup GUI launch retained'
Assert ($first.Contains('''--root'',(')) 'Setup quotes root'
Assert ($migrate.Contains('Start-LDC-GUI.cmd')) 'Migration delegates to Start'
$base = 'D:\Desktop\Local DC\LocalDC-M7-GUI\test-runtime\b7-r2-space-path-fixture'
$quoted = '--root '+[char]34+$base+[char]34
Assert ($quoted -match '^--root "D:\\Desktop\\Local DC\\.+[^\\]"$') 'Quoted path contains spaces and no trailing slash'
Write-Output 'B7_R2_LAUNCHER_STATIC_PASS 6/6'

param(
 [Parameter(Mandatory=$true)][string]$OriginalZip,
 [Parameter(Mandatory=$true)][string]$Bundle,
 [Parameter(Mandatory=$true)][string]$RuntimeDependencies,
 [Parameter(Mandatory=$true)][string]$FixtureRoot
)
$ErrorActionPreference='Stop'
if(Test-Path $FixtureRoot){throw 'FixtureRoot must not exist'}
New-Item -ItemType Directory -Path $FixtureRoot | Out-Null
$source=Split-Path -Parent $PSScriptRoot
$upgrade=Join-Path $source 'scripts/Upgrade-LDC.ps1'
$manifest=Get-Content (Join-Path $Bundle 'patch-manifest.json') -Raw|ConvertFrom-Json
function Original([string]$label) {
 $directory=Join-Path $FixtureRoot $label
 Expand-Archive -LiteralPath $OriginalZip -DestinationPath $directory
 $modules=Join-Path $directory 'engine/upstream/node_modules'
 New-Item -ItemType Junction -Path $modules -Target $RuntimeDependencies | Out-Null
 $profile=Join-Path $directory 'engine/profile.local.yaml'
 [IO.File]::WriteAllText($profile,'control_plane: fixture-only')
 $allowed=Join-Path $directory 'engine/allowed-root.txt'
 [IO.File]::WriteAllText($allowed,(Join-Path $directory 'engine/workspace'))
 return $directory
}
function Hash([string]$p) { (Get-FileHash $p -Algorithm SHA256).Hash.ToLowerInvariant() }
function Verify([bool]$actual,[string]$message){if(!$actual){throw 'TEST_FAIL: '+$message};Write-Output ('PASS: '+$message)}
$before=@(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'"|Select-Object -ExpandProperty ProcessId)
Write-Output '=== ORIGINAL_V100'
$original=Original 'v100'
$preserved=Hash (Join-Path $original 'engine/profile.local.yaml')
& $upgrade -Target $original -Bundle $Bundle -Accept -NoRestart
Verify ((Get-Content (Join-Path $original 'management/versions.json') -Raw|ConvertFrom-Json).versions[0].label -eq 'Local DC v1.0.1') 'original version upgraded'
Verify ((Hash (Join-Path $original 'engine/profile.local.yaml')) -eq $preserved) 'existing profile preserved'
foreach($row in @($manifest.files)){Verify ((Hash (Join-Path $original ($row.path.Replace('/','\')))) -eq [string]$row.sha256) ('updated '+$row.path)}
& $upgrade -Target $original -Bundle $Bundle -Accept -NoRestart
Write-Output '=== HOTFIX_V100'
$hotfix=Original 'v100-hotfix'
Add-Content -LiteralPath (Join-Path $hotfix 'engine/LocalDC.ps1') -Value '# controlled hotfix fixture'
[IO.File]::WriteAllText((Join-Path $hotfix 'engine/access-mode.txt'),'full')
& $upgrade -Target $hotfix -Bundle $Bundle -Accept -NoRestart
Verify (([IO.File]::ReadAllText((Join-Path $hotfix 'engine/access-mode.txt'))).Trim() -eq 'full') 'Full remains enabled after hotfix upgrade'
Verify ((Get-Content (Join-Path $hotfix 'management/versions.json') -Raw|ConvertFrom-Json).versions[0].label -eq 'Local DC v1.0.1') 'hotfix version upgraded'
Write-Output '=== INJECTED_FAILURE_ROLLBACK'
$fail=Original 'fail-recovery'
$baseline=Hash (Join-Path $fail 'README.md')
try { & $upgrade -Target $fail -Bundle $Bundle -Accept -NoRestart -TestFailAfterFiles 4;throw 'Unexpected success' }
catch {Verify ($_.Exception.Message -match 'INJECTED_UPGRADE_FAILURE') 'fault injected and reported'}
Verify ((Hash (Join-Path $fail 'README.md')) -eq $baseline) 'old README restored after failed upgrade'
Verify (!(Test-Path (Join-Path $fail 'Setup-LDC.cmd'))) 'new file removed after rollback'
Verify ((Get-Content (Join-Path $fail 'management/versions.json') -Raw|ConvertFrom-Json).versions[0].label -match 'v1.0.0') 'version registry kept old on rollback'
Write-Output '=== BAD_HASH'
$bad=Original 'fail-hash'
$badBundle=Join-Path $FixtureRoot 'corrupt-bundle'
Copy-Item -LiteralPath $Bundle -Destination $badBundle -Recurse
Add-Content -LiteralPath (Join-Path $badBundle 'payload/README.md') -Value 'tampered'
try { & $upgrade -Target $bad -Bundle $badBundle -Accept -NoRestart;throw 'Unexpected success' }
catch {Verify ($_.Exception.Message -match 'HASH_MISMATCH') 'tampered payload rejected before changes'}
Verify ((Get-Content (Join-Path $bad 'management/versions.json') -Raw|ConvertFrom-Json).versions[0].label -match 'v1.0.0') 'tampered payload did not change old install'
$after=@(Get-CimInstance Win32_Process -Filter "Name='tunnel-client.exe'"|Select-Object -ExpandProperty ProcessId)
Verify ((@($before|Where-Object {$_ -notin $after})).Count -eq 0) 'all preexisting tunnel instances survived fixtures'
Write-Output 'UPGRADE_V101_FIXTURES_PASS'

$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$fixture=Join-Path $root 'test-runtime\hotfix-manager-fixture'
if (Test-Path -LiteralPath $fixture) {throw 'Fixture already exists'}
New-Item -ItemType Directory -Path (Join-Path $fixture 'management') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $fixture 'engine\workspace') -Force | Out-Null
foreach($item in 'LDC.ps1','LDC-Stable.ps1','LDC-Dashboard.ps1'){
    Copy-Item (Join-Path $root ('management\'+$item)) (Join-Path $fixture ('management\'+$item))
}
Copy-Item (Join-Path $root 'management\versions.example.json') (Join-Path $fixture 'management\versions.json')
Copy-Item (Join-Path $root 'engine\stdio.mjs') (Join-Path $fixture 'engine\stdio.mjs')
. (Join-Path $fixture 'management\LDC.ps1')
Initialize-LdcRegistry
$v=$script:Versions['p6']
if ((Get-LdcObservation).State -ne 'stopped') {throw 'Fixture is not isolated'}
if ((Get-LdcConfiguredAccess $v) -ne 'restricted') {throw 'Default must be restricted'}
$script:queue=New-Object 'System.Collections.Generic.Queue[string]'
function Read-Host {param([string]$Prompt) if($script:queue.Count -eq 0){throw 'Unexpected prompt'}; return $script:queue.Dequeue()}
function Confirm-LdcAction {param([string]$Question) return $true}
$script:queue.Enqueue('2')
Invoke-LdcMenuChoice '6'
if ((Get-LdcConfiguredAccess $v) -ne 'full') {throw 'Menu Full failed'}
$script:queue.Enqueue('1')
Invoke-LdcMenuChoice '6'
if ((Get-LdcConfiguredAccess $v) -ne 'restricted') {throw 'Menu Restricted failed'}
$drive=[IO.Path]::GetPathRoot($root)
$null=Set-LdcRoot $v $drive
if ((Get-LdcConfiguredRoot $v) -ne $drive) {throw 'Drive root configuration failed'}
$modePath=Join-Path $v.Directory 'access-mode.txt'
[IO.File]::WriteAllText($modePath,'broken',[Text.Encoding]::ASCII)
$invalidRejected=$false
try {$null=Get-LdcConfiguredAccess $v} catch {$invalidRejected=$true}
if (!$invalidRejected) {throw 'Invalid access mode was accepted'}
[IO.File]::WriteAllText($modePath,'restricted',[Text.Encoding]::ASCII)
function Get-LdcObservation {return [pscustomobject]@{State='running'}}
$runningRejected=$false
try {$null=Set-LdcAccess $v 'full'} catch {$runningRejected=$true}
if (!$runningRejected) {throw 'Changing access while running was permitted'}
Write-Output 'MANAGER_TEST_PASS default=restricted menu=restricted/full driveRoot=accepted invalidMode=blocked runningChange=blocked'

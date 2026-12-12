#Requires -Version 5.1
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$wrapper=Get-Content -LiteralPath (Join-Path $root 'scripts\Upgrade-Existing-LDC-GUI.cmd') -Raw -Encoding UTF8
$pack=Get-Content -LiteralPath (Join-Path $root 'scripts\package-b7-rc.ps1') -Raw -Encoding UTF8
$updater=Get-Content -LiteralPath (Join-Path $root 'scripts\Update-LDC-GUI.ps1') -Raw -Encoding UTF8
$docs=Get-Content -LiteralPath (Join-Path $root 'docs\RELEASE-NOTES-v1.2.0.md') -Raw -Encoding UTF8
function Check([bool]$ok,[string]$label){
 if(!$ok){throw ('R5_UPGRADE_ENTRY_FAIL '+$label)}
 Write-Output ('PASS '+$label)
}
Check ($wrapper.Contains('set "LDC_PACKAGE_ROOT=%~dp0"')) 'new package-root launcher resolves its own extracted directory'
Check ($wrapper.Contains('"%LDC_PACKAGE_ROOT%scripts\Update-LDC-GUI.ps1"')) 'new launcher invokes new bundled updater'
Check ($wrapper.Contains('-Target "%TARGET%" -PackageZip "%PACKAGE_ZIP%" -ExpectedSha256 "%EXPECTED_SHA256%"')) 'explicit old target, ZIP and trusted SHA args'
Check (!$wrapper.Contains('-ExpectedSha256 "%EXPECTED_SHA256%" -Accept')) 'new entrypoint retains interactive upgrade confirmation'
Check ($wrapper.Contains('if not exist "%TARGET%\GUI\LocalDC.Gui.exe"')) 'requires an existing installation target'
Check ($pack.Contains('Upgrade-Existing-LDC-GUI.cmd')) 'candidate packager includes new root launcher'
Check ($updater.Contains('Upgrade-Existing|LDC-Manager')) 'new updater accepts its bounded new entrypoint'
Check ($docs.Contains('v1.1.1') -and $docs.Contains('Upgrade-Existing-LDC-GUI.cmd')) 'upgrade notes explain legacy updater incompatibility'
Write-Output 'R5_UPGRADE_ENTRY_CONTRACT_PASS 8/8'

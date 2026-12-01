#Requires -Version 5.1
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$cmd=Get-Content -LiteralPath (Join-Path $root 'scripts/Update-LDC-GUI.cmd') -Raw -Encoding UTF8
$pack=Get-Content -LiteralPath (Join-Path $root 'scripts/package-b7-rc.ps1') -Raw -Encoding UTF8
$updater=Get-Content -LiteralPath (Join-Path $root 'scripts/Update-LDC-GUI.ps1') -Raw -Encoding UTF8
$publish=Get-Content -LiteralPath (Join-Path $root 'scripts/publish-gui.ps1') -Raw -Encoding UTF8
function Assert([bool]$ok,[string]$name){if(!$ok){throw ('V110_WRAPPER_FAIL '+$name)};Write-Output ('PASS '+$name)}
Assert ($cmd.Contains('set "LDC_ROOT=%~dp0"')) 'update resolves its own installed root'
Assert ($cmd.Contains('if not exist "%LDC_ROOT%GUI\LocalDC.Gui.exe"')) 'update requires actual GUI installation'
Assert ($cmd.Contains('Enter trusted SHA256 from the official GitHub Release')) 'requires independently obtained SHA256'
Assert ($cmd.Contains('-Target "%LDC_ROOT%" -PackageZip "%PACKAGE_ZIP%" -ExpectedSha256 "%EXPECTED_SHA256%"')) 'delegates to existing safe verified updater'
Assert (!$cmd.Contains(' -Accept')) 'no unattended install confirmation'
Assert ($pack.Contains("'Update-LDC-GUI.cmd'")) 'shipping archive includes update entry'
Assert ($pack.Contains('LDC-RELEASE-MANIFEST.json')) 'official release has distinct manifest'
Assert ($updater.Contains('LDC-RELEASE-MANIFEST')) 'existing updater allows official release manifest'
Assert ($updater.Contains('Migrate|Update|LDC-Manager')) 'existing updater allows update entry'
Assert ($publish.Contains("version = '1.1.0'")) 'published GUI manifest reports v1.1.0'
Write-Output 'V110_WRAPPERS_PASS 10/10'

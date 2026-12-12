@echo off
setlocal
chcp 65001 >nul
rem Run THIS launcher from the extracted v1.2.0 package, not from the old installed v1.1.1.
set "LDC_PACKAGE_ROOT=%~dp0"
if not exist "%LDC_PACKAGE_ROOT%scripts\Update-LDC-GUI.ps1" (
  echo v1.2.0 package updater missing. Re-extract the complete candidate ZIP.
  exit /b 1
)
if not exist "%LDC_PACKAGE_ROOT%LDC-RELEASE-MANIFEST.json" (
  echo Release manifest missing. Re-extract the complete candidate ZIP.
  exit /b 1
)
set "TARGET=%~1"
if "%TARGET%"=="" set /p "TARGET=Enter the EXISTING stopped Local DC installation path: "
if "%TARGET%"=="" exit /b 2
if not exist "%TARGET%\GUI\LocalDC.Gui.exe" (
  echo Target is not an existing Local DC GUI installation.
  exit /b 2
)
set "PACKAGE_ZIP=%~2"
if "%PACKAGE_ZIP%"=="" set /p "PACKAGE_ZIP=Enter the original v1.2.0 candidate ZIP path: "
if "%PACKAGE_ZIP%"=="" exit /b 2
if not exist "%PACKAGE_ZIP%" (
  echo Candidate ZIP not found.
  exit /b 2
)
set "EXPECTED_SHA256=%~3"
if "%EXPECTED_SHA256%"=="" set /p "EXPECTED_SHA256=Enter independently published trusted ZIP SHA256: "
if "%EXPECTED_SHA256%"=="" exit /b 2
echo.
echo Upgrading EXISTING installation: "%TARGET%"
echo Using updater from extracted v1.2.0 package: "%LDC_PACKAGE_ROOT%"
echo Ensure the target ChatGPT and Gemini channels and its GUI are stopped.
rem Do not use -Accept; the updater performs its own confirmation and live-process check.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LDC_PACKAGE_ROOT%scripts\Update-LDC-GUI.ps1" -Target "%TARGET%" -PackageZip "%PACKAGE_ZIP%" -ExpectedSha256 "%EXPECTED_SHA256%"
if errorlevel 1 (
  echo Upgrade failed or was cancelled. Review the updater diagnostics and backups.
  exit /b 1
)
echo Upgrade completed. Run Setup-LDC-GUI.cmd in the target directory once to install Gemini dependencies.
exit /b 0

@echo off
setlocal
chcp 65001 >nul
set "LDC_ROOT=%~dp0"
if not exist "%LDC_ROOT%GUI\LocalDC.Gui.exe" (
  echo This command must be run from the installed Local DC GUI directory.
  exit /b 1
)
set "PACKAGE_ZIP=%~1"
if "%PACKAGE_ZIP%"=="" set /p "PACKAGE_ZIP=Enter full path of the new Local DC GUI release ZIP: "
if "%PACKAGE_ZIP%"=="" (
  echo Update cancelled: no package supplied.
  exit /b 2
)
if not exist "%PACKAGE_ZIP%" (
  echo Release ZIP not found.
  exit /b 2
)
set "EXPECTED_SHA256=%~2"
if "%EXPECTED_SHA256%"=="" set /p "EXPECTED_SHA256=Enter trusted SHA256 from the official GitHub Release: "
if "%EXPECTED_SHA256%"=="" (
  echo Update cancelled: no trusted SHA256 supplied.
  exit /b 2
)
echo.
echo Target installation: "%LDC_ROOT%"
echo Release package: "%PACKAGE_ZIP%"
echo Ensure only this installation's GUI and tunnel service are stopped.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LDC_ROOT%scripts\Update-LDC-GUI.ps1" -Target "%LDC_ROOT%" -PackageZip "%PACKAGE_ZIP%" -ExpectedSha256 "%EXPECTED_SHA256%"
if errorlevel 1 (
  echo Update failed. Existing credentials and runtime were not intentionally modified.
  pause
  exit /b 1
)
echo Update process complete. Start with Start-LDC-GUI.cmd after verification.
pause
exit /b 0

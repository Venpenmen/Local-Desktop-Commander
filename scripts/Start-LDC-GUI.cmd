@echo off
setlocal
set "LDC_ROOT=%~dp0"
if not exist "%LDC_ROOT%GUI\LocalDC.Gui.exe" set "LDC_ROOT=%~dp0..\"
if not exist "%LDC_ROOT%GUI\LocalDC.Gui.exe" (
  echo GUI executable missing. Run Setup-LDC-GUI.cmd or reinstall the complete package.
  exit /b 1
)
if not exist "%LDC_ROOT%management\LDC-CLI.ps1" (
  echo Management backend missing. Reinstall the complete package.
  exit /b 1
)
if not exist "%LDC_ROOT%management\versions.json" (
  echo This installation is not initialized. Run Setup-LDC-GUI.cmd first.
  exit /b 2
)
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%LDC_ROOT%scripts\FirstRun-GUI.ps1" -StartOnly
if errorlevel 1 echo Startup failed. Check setup or pending upgrade recovery.
exit /b %errorlevel%

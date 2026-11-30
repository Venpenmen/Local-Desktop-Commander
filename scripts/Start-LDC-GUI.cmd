@echo off
setlocal
set "LDC_ROOT=%~dp0"
if not exist "%LDC_ROOT%GUI\LocalDC.Gui.exe" (
  echo GUI executable missing. Reinstall the complete B7 package.
  exit /b 1
)
if not exist "%LDC_ROOT%management\LDC-CLI.ps1" (
  echo Management backend missing.
  exit /b 1
)
start "" "%LDC_ROOT%GUI\LocalDC.Gui.exe" --root "%LDC_ROOT%"
exit /b %errorlevel%

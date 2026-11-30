@echo off
setlocal
set "LDC_ROOT=%~dp0"
if "%~1"=="" (
  echo Usage: Migrate-LDC-GUI.cmd "C:\path\to\your\old\LDC"
  exit /b 2
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LDC_ROOT%scripts\Migrate-LDC-GUI.ps1" -Source "%~1" -Destination "%LDC_ROOT%"
if errorlevel 1 (
  echo Migration failed. The old installation was not modified.
  pause
  exit /b 1
)
exit /b 0

@echo off
setlocal
chcp 65001 >nul
set "LDC_ROOT=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LDC_ROOT%scripts\FirstRun-GUI.ps1"
if errorlevel 1 (
  echo Setup failed. Check the message above.
  pause
  exit /b 1
)
exit /b 0

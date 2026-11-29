@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\FirstRun-LDC.ps1"
if errorlevel 1 (
 echo.
 echo Setup failed. See README.zh-CN.md for troubleshooting.
 pause
 exit /b 1
)
echo.
echo Setup complete. Open LDC management entry, use menu 12 for Runtime Key, menu 11 for proxy if needed, then menu 1 to start.
pause

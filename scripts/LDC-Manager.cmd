@echo off
setlocal
set "LDC_ROOT=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LDC_ROOT%management\LDC.ps1"
exit /b %errorlevel%

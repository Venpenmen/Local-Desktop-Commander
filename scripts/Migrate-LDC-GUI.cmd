@echo off
setlocal
chcp 65001 >nul
set "LDC_ROOT=%~dp0"
if not exist "%LDC_ROOT%GUI\LocalDC.Gui.exe" set "LDC_ROOT=%~dp0..\"
if not exist "%LDC_ROOT%GUI\LocalDC.Gui.exe" (
  echo GUI executable missing. Reinstall the complete candidate package.
  exit /b 1
)
set "LDC_DEST=%LDC_ROOT%"
if "%LDC_DEST:~-1%"=="\" set "LDC_DEST=%LDC_DEST:~0,-1%"
set "OLD_LDC_PATH=%~1"
if "%OLD_LDC_PATH%"=="" (
  set /p "OLD_LDC_PATH=Enter the full path of your existing v1.0.0/v1.0.1 LDC installation: "
)
if "%OLD_LDC_PATH%"=="" (
  echo No source installation supplied. Nothing was changed.
  exit /b 2
)
echo.
echo Source: "%OLD_LDC_PATH%"
echo Destination: "%LDC_DEST%"
echo The source installation and encrypted credential source will be retained.
set /p "CONFIRM=Continue with migration? Type Y to confirm: "
if /I not "%CONFIRM%"=="Y" (
  echo Migration cancelled. No files were changed.
  exit /b 2
)
echo Preparing the new installation without creating a new Tunnel profile...
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%LDC_ROOT%scripts\FirstRun-GUI.ps1" -PrepareMigration
if errorlevel 1 (
  echo The target is not ready for migration. Existing target settings were preserved.
  pause
  exit /b 3
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LDC_ROOT%scripts\Migrate-LDC-GUI.ps1" -Source "%OLD_LDC_PATH%" -Destination "%LDC_DEST%" -Accept
if errorlevel 1 (
  echo Migration failed. The old installation and existing target configuration were preserved.
  pause
  exit /b 1
)
echo Migration completed. Checking the migrated installation...
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%LDC_DEST%\scripts\FirstRun-GUI.ps1" -CheckOnly
if errorlevel 1 (
  echo Migration succeeded, but the new installation needs repair before GUI startup.
  exit /b 3
)
if not exist "%LDC_DEST%\engine\upstream\node_modules\@modelcontextprotocol\sdk\package.json" (
  echo Production dependencies are missing. Run Setup-LDC-GUI.cmd to repair this installation.
  exit /b 3
)
start "" "%LDC_DEST%\GUI\LocalDC.Gui.exe" --root "%LDC_DEST%"
exit /b %errorlevel%

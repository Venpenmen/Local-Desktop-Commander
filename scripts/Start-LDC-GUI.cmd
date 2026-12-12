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
if not exist "%LDC_ROOT%engine\profile.local.yaml" (
  echo Tunnel profile is missing. Run Setup-LDC-GUI.cmd to complete first-time setup.
  exit /b 2
)
if not exist "%LDC_ROOT%engine\allowed-root.txt" (
  echo Authorized directory is missing. Run Setup-LDC-GUI.cmd to complete first-time setup.
  exit /b 2
)
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%LDC_ROOT%scripts\FirstRun-GUI.ps1" -CheckOnly
if errorlevel 1 (
  echo Configuration or runtime preflight failed. Run Setup-LDC-GUI.cmd and review the reported issue.
  exit /b 3
)
if not exist "%LDC_ROOT%engine\upstream\node_modules\@modelcontextprotocol\sdk\package.json" (
  echo Production dependencies are missing. Run Setup-LDC-GUI.cmd to repair this installation.
  exit /b 3
)
if exist "%LDC_ROOT%transports\gemini\host.mjs" if not exist "%LDC_ROOT%transports\gemini\node_modules\@modelcontextprotocol\sdk\package.json" (
  echo Gemini runtime dependencies are missing. Run Setup-LDC-GUI.cmd once after installation or upgrade.
  exit /b 3
)
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$root=[IO.Path]::GetFullPath($env:LDC_ROOT).TrimEnd([char]92); $exe=Join-Path $root 'GUI\LocalDC.Gui.exe'; $running=@(Get-CimInstance Win32_Process -Filter 'Name=''LocalDC.Gui.exe''' | Where-Object { $_.ExecutablePath -eq $exe }); if($running.Count){Write-Output 'Local DC GUI is already running for this installation.'; exit 0}; Start-Process -FilePath $exe -WorkingDirectory $root -ArgumentList ('--root '+[char]34+$root+[char]34)"
exit /b %errorlevel%

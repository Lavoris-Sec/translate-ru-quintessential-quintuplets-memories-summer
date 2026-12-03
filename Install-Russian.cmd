@echo off
where pwsh.exe >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 is required. Install it and run this file again.
  echo https://github.com/PowerShell/PowerShell/releases
  pause
  exit /b 1
)
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Install-Russian.ps1"
pause

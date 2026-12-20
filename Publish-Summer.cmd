@echo off
cd /d "%~dp0" || exit /b 1
pwsh -NoProfile -File summer/Publish-Summer.ps1
pause

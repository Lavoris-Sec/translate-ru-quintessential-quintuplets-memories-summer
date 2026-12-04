@echo off
chcp 65001 >nul
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Bootstrap.ps1"
set "QQ_EXIT=%ERRORLEVEL%"
pause
exit /b %QQ_EXIT%

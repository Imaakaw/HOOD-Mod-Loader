@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0HOOD_Server_Firewall.ps1"
set "HOOD_FIREWALL_RESULT=%ERRORLEVEL%"
echo.
pause
exit /b %HOOD_FIREWALL_RESULT%

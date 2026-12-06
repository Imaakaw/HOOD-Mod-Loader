@echo off
setlocal
cd /d "%~dp0"
where node.exe >nul 2>nul
if errorlevel 1 (
  echo Este panel requiere Node.js 18 o posterior.
  pause
  exit /b 1
)
node.exe "%~dp0server_control.js" --launch

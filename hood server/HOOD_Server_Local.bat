@echo off
setlocal
cd /d "%~dp0"
where node.exe >nul 2>nul
if errorlevel 1 (
  echo Instala Node.js 18 o posterior para la demostracion local.
  pause
  exit /b 1
)
node.exe "%~dp0server_directory\local_demo.js"
echo La demostracion local ha terminado.
pause

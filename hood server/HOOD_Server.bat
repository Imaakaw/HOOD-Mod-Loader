@echo off
setlocal
set "SERVER_FILES=%~dp0"
for %%I in ("%SERVER_FILES%.") do set "SERVER_FILES=%%~fI"
set "HOOD_GAME=%SERVER_FILES%"
if exist "%SERVER_FILES%\hood_game_path.txt" (
	set /p "HOOD_GAME="<"%SERVER_FILES%\hood_game_path.txt"
)
if not exist "%SERVER_FILES%\hood_server.cfg" (
	if not exist "%SERVER_FILES%\hood_server.example.cfg" (
		echo Missing hood_server.example.cfg.
		pause
		exit /b 1
	)
	copy /Y "%SERVER_FILES%\hood_server.example.cfg" "%SERVER_FILES%\hood_server.cfg" >nul
	echo Created hood_server.cfg. Edit it, then run this launcher again.
	pause
	exit /b 0
)
if not exist "%HOOD_GAME%\HOOD.exe" (
	echo HOOD.exe was not found in "%HOOD_GAME%".
	echo Put the game folder path in hood_game_path.txt.
	pause
	exit /b 1
)
for %%F in (override.cfg hood_modloader\mod_loader.gd hood_modloader\late.gd hood_modloader\server_mode.gd hood_modloader\server_framework.gd hood_modloader\server_web_admin.gd) do (
	if not exist "%HOOD_GAME%\%%F" (
		echo Missing server runtime file: %%F. Install the complete HOOD Mod Loader next to HOOD.exe.
		exit /b 1
	)
)
cd /d "%HOOD_GAME%"
if not "%HOOD_SERVER_SKIP_STEAM_APPID%"=="1" (
	if not exist "%HOOD_GAME%\steam_appid.txt" (
		echo 5165390>"%HOOD_GAME%\steam_appid.txt"
	)
)
if exist "%SERVER_FILES%\hood_server.stop" del /q "%SERVER_FILES%\hood_server.stop" >nul 2>nul

:restart
if exist "%SERVER_FILES%\hood_server.stop" exit /b 0
echo Starting HOOD dedicated server. Press Ctrl+C to stop the restart loop.
"%HOOD_GAME%\HOOD.exe" --headless -- --hood-server --hood-server-dir="%SERVER_FILES%"
set "SERVER_EXIT=%ERRORLEVEL%"
if exist "%SERVER_FILES%\hood_server.stop" exit /b 0
if "%SERVER_EXIT%"=="2" (
	echo Server could not start. Check hood_server.cfg and the loader log.
	exit /b 1
)
echo Server stopped with exit code %SERVER_EXIT%. Restarting in 10 seconds.
timeout /t 10 /nobreak >nul
goto restart

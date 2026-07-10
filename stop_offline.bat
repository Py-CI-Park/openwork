@echo off
setlocal EnableExtensions
chcp 65001 >nul

REM OpenWork Den closed-network stop. Reverse of start_offline.bat: stops den-api/den-web/inference
REM windows, then shuts the portable MySQL instance down cleanly.

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "SCRIPTS_DIR=%ROOT%\scripts"
set "MYSQL_DIR=%ROOT%\mysql"
set "DATA_DIR=%ROOT%\data\mysql"
set "MYSQL_PORT=3306"

if /I "%~1"=="--help" goto :help

echo [STOP ] stopping den-api / den-web / inference windows...
taskkill /FI "WINDOWTITLE eq OpenWork Den API*" /T /F >nul 2>&1
taskkill /FI "WINDOWTITLE eq OpenWork Den Web*" /T /F >nul 2>&1
taskkill /FI "WINDOWTITLE eq OpenWork Den Inference*" /T /F >nul 2>&1

echo [STOP ] shutting down portable MySQL...
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\mysql_portable.ps1" -Action Shutdown -MysqlRoot "%MYSQL_DIR%" -DataDir "%DATA_DIR%" -Port %MYSQL_PORT%
taskkill /FI "WINDOWTITLE eq OpenWork Den MySQL*" /T /F >nul 2>&1

echo [STOP ] done.
exit /b 0

:help
echo Usage: stop_offline.bat
echo.
echo Stops the den-api / den-web / inference windows opened by start_offline.bat, and shuts down
echo the portable MySQL instance cleanly (mysqladmin shutdown, via mysql_portable.ps1).
exit /b 0

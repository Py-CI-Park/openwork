@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul

REM OpenWork Den closed-network start — step 3 of 3. Run after setup_offline.bat.
REM Starts portable MySQL + den-api + den-web + inference, each in its own colored window, waits
REM for health, then opens the browser. The LAN host used for the browser URL is read from
REM ee\apps\den-web\.env (DEN_WEB_PUBLIC_ORIGIN, written by setup_offline.bat) rather than
REM re-resolved here, so the opened URL always matches the CORS/auth origins already baked into
REM the .env files — running this with a different host than setup time would otherwise produce
REM confusing CORS/auth failures.

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "SCRIPTS_DIR=%ROOT%\scripts"
set "DRY_RUN="
set "NO_PAUSE="
if /I "%~1"=="--dry-run" set "DRY_RUN=1"
if /I "%~1"=="--no-pause" set "NO_PAUSE=1"
if /I "%~2"=="--no-pause" set "NO_PAUSE=1"
if /I "%~1"=="--help" goto :help

set "MYSQL_DIR=%ROOT%\mysql"
set "DATA_DIR=%ROOT%\data\mysql"
set "MYSQL_PORT=3306"
set "DEN_API_PORT=8790"
set "DEN_WEB_PORT=3005"
set "INFERENCE_PORT=8791"

if not exist "%ROOT%\ee\apps\den-api\.env" (
  echo [ERROR] ee\apps\den-api\.env not found. Run setup_offline.bat first.
  exit /b 1
)

set "DEN_WEB_URL="
for /f "usebackq tokens=1,* delims==" %%A in ("%ROOT%\ee\apps\den-web\.env") do (
  if "%%A"=="DEN_WEB_PUBLIC_ORIGIN" set "DEN_WEB_URL=%%B"
)
if not defined DEN_WEB_URL set "DEN_WEB_URL=http://localhost:%DEN_WEB_PORT%"

if "%DRY_RUN%"=="1" goto :dry_run_emit
goto :real_run

:dry_run_emit
echo [DRY-RUN] mysqld window: %MYSQL_DIR%\bin\mysqld.exe --datadir=%DATA_DIR% --port=%MYSQL_PORT% --bind-address=127.0.0.1
echo [DRY-RUN] den-api window: node %ROOT%\ee\apps\den-api\dist\server.js
echo [DRY-RUN] den-web window: node_modules\.bin\next.cmd start --hostname 0.0.0.0 --port %DEN_WEB_PORT% ^(cwd: ee\apps\den-web^)
echo [DRY-RUN] inference window: node %ROOT%\ee\apps\inference\dist\server.js
echo [DRY-RUN] wait health: http://127.0.0.1:%DEN_API_PORT%/health, http://127.0.0.1:%DEN_WEB_PORT%/api/health, http://127.0.0.1:%INFERENCE_PORT%/health
echo [DRY-RUN] open browser: %DEN_WEB_URL%/
exit /b 0

:real_run

call :ensure_port_free %MYSQL_PORT% "MySQL"
call :ensure_port_free %DEN_API_PORT% "Den API"
call :ensure_port_free %DEN_WEB_PORT% "Den web"
call :ensure_port_free %INFERENCE_PORT% "Inference"

echo [1/4] Starting portable MySQL...
start "OpenWork Den MySQL" cmd /k "title OpenWork Den MySQL && chcp 65001 >nul && color 0E && echo ================================================== && echo [MYSQL][BOOT ] portable MySQL && echo DATADIR: %DATA_DIR% && echo PORT   : %MYSQL_PORT% && echo ================================================== && cd /d ""%MYSQL_DIR%\bin"" && mysqld.exe --datadir=""%DATA_DIR%"" --port=%MYSQL_PORT% --bind-address=127.0.0.1 --console"
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\mysql_portable.ps1" -Action WaitReady -MysqlRoot "%MYSQL_DIR%" -DataDir "%DATA_DIR%" -Port %MYSQL_PORT% -TimeoutSeconds 30
if errorlevel 1 (
  echo [FAILED] MySQL did not become ready. Check the MySQL window for errors.
  if not defined NO_PAUSE pause
  exit /b 1
)

echo [2/4] Starting den-api...
start "OpenWork Den API" cmd /k "title OpenWork Den API && chcp 65001 >nul && color 0A && echo ================================================== && echo [DEN-API][BOOT ] http://127.0.0.1:%DEN_API_PORT% && echo ================================================== && cd /d ""%ROOT%\ee\apps\den-api"" && node dist\server.js"

echo [3/4] Starting den-web...
start "OpenWork Den Web" cmd /k "title OpenWork Den Web && chcp 65001 >nul && color 0B && echo ================================================== && echo [DEN-WEB][BOOT ] http://127.0.0.1:%DEN_WEB_PORT% && echo ================================================== && cd /d ""%ROOT%\ee\apps\den-web"" && node_modules\.bin\next.cmd start --hostname 0.0.0.0 --port %DEN_WEB_PORT%"

echo [4/4] Starting inference proxy...
start "OpenWork Den Inference" cmd /k "title OpenWork Den Inference && chcp 65001 >nul && color 0D && echo ================================================== && echo [INFERENCE][BOOT ] http://127.0.0.1:%INFERENCE_PORT% && echo [INFERENCE][NOTE ] Needs internet egress to openrouter.ai to actually serve completions. && echo [INFERENCE][NOTE ] On a fully air-gapped network this stays up but proxy calls will fail. && echo ================================================== && cd /d ""%ROOT%\ee\apps\inference"" && node dist\server.js"

echo [WAIT ] den-api / den-web / inference readiness...
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\wait_for_health.ps1" -Labels "Den API","Den Web","Inference" -Urls "http://127.0.0.1:%DEN_API_PORT%/health","http://127.0.0.1:%DEN_WEB_PORT%/api/health","http://127.0.0.1:%INFERENCE_PORT%/health" -TimeoutsSeconds 30,60,30 -BrowserUrl "%DEN_WEB_URL%/"
if errorlevel 1 (
  echo [FAILED] One or more services did not become healthy. Check the opened windows for errors.
  if not defined NO_PAUSE pause
  exit /b 1
)

echo ==================================================
echo [READY] Den web       : %DEN_WEB_URL%/
echo [READY] Den API       : http://127.0.0.1:%DEN_API_PORT%
echo [READY] Inference     : http://127.0.0.1:%INFERENCE_PORT%
echo [READY] MySQL (local) : 127.0.0.1:%MYSQL_PORT% ^(not LAN-exposed by design^)
echo [INFO ] Other PCs on this LAN may need:
echo [INFO ]   packaging\closed-network\scripts\allow_lan_firewall.cmd ^(run as Administrator^)
echo ==================================================
exit /b 0

:ensure_port_free
powershell -NoLogo -NoProfile -Command "$busy = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | Where-Object { $_.Port -eq %~1 }; if ($busy) { exit 1 } else { exit 0 }"
set "PORT_PROBE_EXIT=!errorlevel!"
if "!PORT_PROBE_EXIT!"=="1" (
  echo [ERROR] %~2 port %~1 is already in use.
  echo [INFO ] Release the port and rerun start_offline.bat.
  if not defined NO_PAUSE pause
  exit /b 1
)
if not "!PORT_PROBE_EXIT!"=="0" (
  echo [ERROR] Preflight port probe failed for %~2 port %~1.
  if not defined NO_PAUSE pause
  exit /b 1
)
exit /b 0

:help
echo Usage: start_offline.bat [--dry-run] [--no-pause]
echo.
echo Starts the offline-installed Den stack: portable MySQL, den-api, den-web, inference.
echo The browser-opened URL is read from ee\apps\den-web\.env ^(DEN_WEB_PUBLIC_ORIGIN^), which
echo setup_offline.bat wrote based on --local / --allow-host at install time.
echo.
echo --no-pause   Never wait on a pause prompt ^(non-interactive^).
exit /b 0

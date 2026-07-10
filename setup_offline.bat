@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul

REM OpenWork Den closed-network install — step 2 of 3.
REM Run this on the CLOSED-NETWORK PC, from the folder produced by unzipping the package that
REM offline_package.bat created. No internet access is used or required by this script.
REM
REM What it does:
REM   1) Extracts the bundled MySQL 8.4 noinstall ZIP (offline_assets\installers\mysql-*winx64.zip)
REM      and initializes a portable datadir under data\mysql (mysqld --initialize-insecure).
REM   2) On first run only, starts mysqld temporarily, creates the openwork_den database and a
REM      scoped app user with a random password, then shuts it back down. Credentials land in
REM      data\mysql\.credentials (keep this file private; do not commit it).
REM   3) Writes ee\apps\den-api\.env, ee\apps\den-web\.env, ee\apps\inference\.env with a LAN-aware
REM      host (auto-detected, --local, or --allow-host=<ip>) and randomly generated secrets.
REM      IMPORTANT: unlike a plain admin password, BETTER_AUTH_SECRET/DEN_DB_ENCRYPTION_KEY protect
REM      live sessions and encrypted DB columns, so reruns REUSE existing values from the current
REM      .env instead of rotating them (rotating DEN_DB_ENCRYPTION_KEY would make already-encrypted
REM      columns undecryptable).
REM   4) Runs den-db's drizzle migrations (tracked in a __drizzle_migrations table, so reruns are
REM      idempotent — same guarantee AeroOne gets from Alembic).

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "SCRIPTS_DIR=%ROOT%\scripts"
set "DRY_RUN="
set "NO_PAUSE="
set "LOCAL_ONLY="
set "ALLOW_HOST=%OPENWORK_DEN_ALLOW_HOST%"
set "ADMIN_EMAIL=%OPENWORK_DEN_ADMIN_EMAIL%"

:parse_args
if "%~1"=="" goto :parse_done
if /I "%~1"=="--dry-run" (set "DRY_RUN=1" & shift & goto :parse_args)
if /I "%~1"=="--no-pause" (set "NO_PAUSE=1" & shift & goto :parse_args)
if /I "%~1"=="--local" (set "LOCAL_ONLY=1" & shift & goto :parse_args)
if /I "%~1"=="--help" goto :help
if /I "%~1"=="--allow-host" (shift & goto :capture_host)
echo %~1| findstr /B /I /C:"--allow-host=" >nul
if not errorlevel 1 (
  for /F "tokens=2 delims==" %%V in ("%~1") do set "ALLOW_HOST=%%V"
  shift
  goto :parse_args
)
echo %~1| findstr /B /I /C:"--admin-email=" >nul
if not errorlevel 1 (
  for /F "tokens=2 delims==" %%V in ("%~1") do set "ADMIN_EMAIL=%%V"
  shift
  goto :parse_args
)
shift
goto :parse_args

:capture_host
if "%~1"=="" (
  echo [ERROR] --allow-host requires a host argument ^(IP or hostname^).
  exit /b 1
)
set "ALLOW_HOST=%~1"
shift
goto :parse_args

:parse_done

if not defined LOCAL_ONLY if not defined ALLOW_HOST set "ALLOW_HOST=auto"
if /I "%ALLOW_HOST%"=="auto" call :resolve_auto_host

if defined ALLOW_HOST (
  set "DEN_HOST=%ALLOW_HOST%"
) else (
  set "DEN_HOST=localhost"
)
set "DEN_WEB_URL=http://%DEN_HOST%:3005"
set "DEN_API_URL=http://%DEN_HOST%:8790"
set "CORS_ORIGINS=http://localhost:3005,http://127.0.0.1:3005"
if defined ALLOW_HOST set "CORS_ORIGINS=%CORS_ORIGINS%,http://%ALLOW_HOST%:3005"

set "MYSQL_DIR=%ROOT%\mysql"
set "DATA_DIR=%ROOT%\data\mysql"
set "MYSQL_PORT=3306"

if "%DRY_RUN%"=="1" goto :dry_run_emit
goto :install_real

:dry_run_emit
echo [DRY-RUN] 미리보기 모드 - 실제 설치는 하지 않습니다.
echo [DRY-RUN] MySQL zip 추출 대상: %MYSQL_DIR%
echo [DRY-RUN] MySQL datadir: %DATA_DIR% ^(존재하면 재사용, --initialize-insecure 는 최초 1회만^)
echo [DRY-RUN] den-api env: %ROOT%\ee\apps\den-api\.env
echo [DRY-RUN] den-web env: %ROOT%\ee\apps\den-web\.env
echo [DRY-RUN] inference env: %ROOT%\ee\apps\inference\.env
if not defined ALLOW_HOST goto :dry_loopback
echo [DRY-RUN] LAN host = %ALLOW_HOST%
echo [DRY-RUN] DEN_WEB_URL = %DEN_WEB_URL%
echo [DRY-RUN] CORS_ORIGINS = %CORS_ORIGINS%
goto :success
:dry_loopback
echo [DRY-RUN] LAN host = ^(localhost only: --local or LAN IPv4 not detected^)
goto :success

:install_real
echo ==================================================
echo [INSTALL] setup_offline.bat 실제 설치를 시작합니다.
echo           미리보기만 원하시면 Ctrl+C 로 중단하고 --dry-run 옵션을 추가해 다시 실행하세요.
echo ==================================================

echo [PRE  ] Node.js 사전 요건 점검
where node >nul 2>&1
if errorlevel 1 (
  echo [ERROR] Node.js 를 찾을 수 없습니다.
  echo [INFO ] 폐쇄망 PC에 Node.js LTS 가 설치되어 있어야 합니다.
  echo [INFO ] ZIP 안에 동봉된 설치 파일이 있다면 먼저 실행하세요: offline_assets\installers\node-*.msi
  goto :fail
)
echo [OK   ] Node.js 확인 완료

echo [1/5][MYSQL] 포터블 MySQL 준비
if not exist "%MYSQL_DIR%\bin\mysqld.exe" (
  set "MYSQL_ZIP="
  for %%F in ("%ROOT%\offline_assets\installers\mysql-*winx64.zip") do set "MYSQL_ZIP=%%F"
  if not defined MYSQL_ZIP (
    echo [ERROR] MySQL noinstall ZIP 을 찾을 수 없습니다: offline_assets\installers\mysql-*winx64.zip
    echo [INFO ] https://dev.mysql.com/downloads/mysql/ 에서 "Windows (x86, 64-bit), ZIP Archive" 를 받아 배치하세요.
    goto :fail
  )
  echo [INFO ] 압축 해제 중: !MYSQL_ZIP!
  powershell -NoProfile -Command "Expand-Archive -Force -Path '!MYSQL_ZIP!' -DestinationPath '%ROOT%\mysql_extract'"
  if errorlevel 1 goto :fail
  set "MYSQL_EXTRACTED="
  for /d %%D in ("%ROOT%\mysql_extract\*") do set "MYSQL_EXTRACTED=%%D"
  if not defined MYSQL_EXTRACTED (
    echo [ERROR] 압축 해제된 MySQL 폴더를 찾을 수 없습니다.
    goto :fail
  )
  move "!MYSQL_EXTRACTED!" "%MYSQL_DIR%" >nul
  if errorlevel 1 goto :fail
  rmdir /s /q "%ROOT%\mysql_extract" 2>nul
) else (
  echo [INFO ] MySQL 이미 압축 해제됨: %MYSQL_DIR% ^(재사용^)
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\mysql_portable.ps1" -Action Init -MysqlRoot "%MYSQL_DIR%" -DataDir "%DATA_DIR%"
if errorlevel 1 goto :fail

if not exist "%DATA_DIR%\.credentials" (
  echo [INFO ] 최초 실행: 임시로 MySQL 을 기동해 DB/계정을 생성합니다.
  powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\mysql_portable.ps1" -Action Start -MysqlRoot "%MYSQL_DIR%" -DataDir "%DATA_DIR%" -Port %MYSQL_PORT%
  if errorlevel 1 goto :fail
  powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\mysql_portable.ps1" -Action WaitReady -MysqlRoot "%MYSQL_DIR%" -DataDir "%DATA_DIR%" -Port %MYSQL_PORT% -TimeoutSeconds 30
  if errorlevel 1 goto :fail
  powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\mysql_portable.ps1" -Action Bootstrap -MysqlRoot "%MYSQL_DIR%" -DataDir "%DATA_DIR%" -Port %MYSQL_PORT% -Database openwork_den -AppUser openwork
  if errorlevel 1 goto :fail
  powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\mysql_portable.ps1" -Action Shutdown -MysqlRoot "%MYSQL_DIR%" -DataDir "%DATA_DIR%" -Port %MYSQL_PORT%
) else (
  echo [INFO ] 기존 MySQL 자격증명 재사용: %DATA_DIR%\.credentials
)
echo [OK   ] MySQL 준비 완료

set "DB_APP_PASSWORD="
for /f "usebackq tokens=1,* delims==" %%A in ("%DATA_DIR%\.credentials") do (
  if "%%A"=="APP_PASSWORD" set "DB_APP_PASSWORD=%%B"
)
if not defined DB_APP_PASSWORD (
  echo [ERROR] %DATA_DIR%\.credentials 에서 APP_PASSWORD 를 읽지 못했습니다.
  goto :fail
)
set "DATABASE_URL=mysql://openwork:%DB_APP_PASSWORD%@127.0.0.1:%MYSQL_PORT%/openwork_den"

echo [2/5][SECRET] 비밀값 준비 ^(기존 .env 가 있으면 재사용 — 세션/암호화 키는 회전시키지 않습니다^)
set "BETTER_AUTH_SECRET="
set "DEN_DB_ENCRYPTION_KEY="
set "INFERENCE_ADMIN_TOKEN="
set "INFERENCE_WEBHOOK_SECRET="
if exist "%ROOT%\ee\apps\den-api\.env" (
  for /f "usebackq tokens=1,* delims==" %%A in ("%ROOT%\ee\apps\den-api\.env") do (
    if "%%A"=="BETTER_AUTH_SECRET" set "BETTER_AUTH_SECRET=%%B"
    if "%%A"=="DEN_DB_ENCRYPTION_KEY" set "DEN_DB_ENCRYPTION_KEY=%%B"
  )
)
if exist "%ROOT%\ee\apps\inference\.env" (
  for /f "usebackq tokens=1,* delims==" %%A in ("%ROOT%\ee\apps\inference\.env") do (
    if "%%A"=="INFERENCE_ADMIN_TOKEN" set "INFERENCE_ADMIN_TOKEN=%%B"
    if "%%A"=="INFERENCE_WEBHOOK_SECRET" set "INFERENCE_WEBHOOK_SECRET=%%B"
  )
)
if not defined BETTER_AUTH_SECRET for /f "delims=" %%S in ('powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\generate_secret.ps1"') do set "BETTER_AUTH_SECRET=%%S"
if not defined DEN_DB_ENCRYPTION_KEY for /f "delims=" %%S in ('powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\generate_secret.ps1"') do set "DEN_DB_ENCRYPTION_KEY=%%S"
if not defined INFERENCE_ADMIN_TOKEN for /f "delims=" %%S in ('powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\generate_secret.ps1" -Bytes 24') do set "INFERENCE_ADMIN_TOKEN=%%S"
if not defined INFERENCE_WEBHOOK_SECRET for /f "delims=" %%S in ('powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\generate_secret.ps1" -Bytes 24') do set "INFERENCE_WEBHOOK_SECRET=%%S"
echo [OK   ] 비밀값 준비 완료

if not defined ADMIN_EMAIL (
  echo [WARN ] --admin-email 이 지정되지 않았습니다. den-api\.env 의 DEN_SINGLE_ORG_OWNER_EMAILS /
  echo [WARN ] DEN_BOOTSTRAP_ADMIN_EMAILS 를 설치 후 직접 채워야 첫 관리자 계정이 자동 부트스트랩됩니다.
)

echo [3/5][ENV] .env 파일 작성
if exist "%ROOT%\ee\apps\den-api\.env" copy /y "%ROOT%\ee\apps\den-api\.env" "%ROOT%\ee\apps\den-api\.env.bak" >nul
set "DEN_API_ENV=%ROOT%\ee\apps\den-api\.env"
>"%DEN_API_ENV%" echo PORT=8790
>>"%DEN_API_ENV%" echo CORS_ORIGINS=%CORS_ORIGINS%
>>"%DEN_API_ENV%" echo DATABASE_URL=%DATABASE_URL%
>>"%DEN_API_ENV%" echo DB_MODE=mysql
>>"%DEN_API_ENV%" echo BETTER_AUTH_SECRET=%BETTER_AUTH_SECRET%
>>"%DEN_API_ENV%" echo DEN_DB_ENCRYPTION_KEY=%DEN_DB_ENCRYPTION_KEY%
>>"%DEN_API_ENV%" echo BETTER_AUTH_URL=%DEN_WEB_URL%
>>"%DEN_API_ENV%" echo DEN_BETTER_AUTH_TRUSTED_ORIGINS=%CORS_ORIGINS%
>>"%DEN_API_ENV%" echo DEN_API_PUBLIC_URL=%DEN_API_URL%
>>"%DEN_API_ENV%" echo DEN_DESKTOP_DEN_BASE_URL=%DEN_WEB_URL%/api/den
>>"%DEN_API_ENV%" echo DEN_MARKETING_URL=%DEN_WEB_URL%
>>"%DEN_API_ENV%" echo DEN_MCP_RESOURCE_URL=%DEN_API_URL%/mcp
>>"%DEN_API_ENV%" echo PROVISIONER_MODE=stub
>>"%DEN_API_ENV%" echo DEN_ORG_MODE=single_org
>>"%DEN_API_ENV%" echo DEN_SINGLE_ORG_NAME=OpenWork
>>"%DEN_API_ENV%" echo DEN_SINGLE_ORG_SLUG=default
>>"%DEN_API_ENV%" echo DEN_SINGLE_ORG_OWNER_EMAILS=%ADMIN_EMAIL%
>>"%DEN_API_ENV%" echo DEN_SINGLE_ORG_ALLOW_PUBLIC_SIGNUP=false
>>"%DEN_API_ENV%" echo DEN_REQUIRE_EMAIL_VERIFICATION=false
>>"%DEN_API_ENV%" echo DEN_BOOTSTRAP_ADMIN_EMAILS=%ADMIN_EMAIL%
>>"%DEN_API_ENV%" echo DEN_PASSWORD_BREACH_SCREENING_ENABLED=false
>>"%DEN_API_ENV%" echo EMAIL_FROM=OpenWork ^<noreply@localhost^>
>>"%DEN_API_ENV%" echo RESEND_API_KEY=
>>"%DEN_API_ENV%" echo SMTP_HOST=
>>"%DEN_API_ENV%" echo LOOPS_API_KEY=
>>"%DEN_API_ENV%" echo LOOPS_MARKETING_ENABLED=0
>>"%DEN_API_ENV%" echo WORKER_URL_TEMPLATE=http://%DEN_HOST%:8790/workers/{workerId}
>>"%DEN_API_ENV%" echo RENDER_API_KEY=
>>"%DEN_API_ENV%" echo VERCEL_TOKEN=
>>"%DEN_API_ENV%" echo POLAR_FEATURE_GATE_ENABLED=false
>>"%DEN_API_ENV%" echo DAYTONA_API_KEY=
>>"%DEN_API_ENV%" echo STRIPE_SECRET_KEY=
>>"%DEN_API_ENV%" echo STRIPE_WEBHOOK_SECRET=
>>"%DEN_API_ENV%" echo OPENWORK_DEV_MODE=0

if exist "%ROOT%\ee\apps\den-web\.env" copy /y "%ROOT%\ee\apps\den-web\.env" "%ROOT%\ee\apps\den-web\.env.bak" >nul
set "DEN_WEB_ENV=%ROOT%\ee\apps\den-web\.env"
>"%DEN_WEB_ENV%" echo DEN_API_BASE=http://127.0.0.1:8790
>>"%DEN_WEB_ENV%" echo DEN_AUTH_ORIGIN=%DEN_WEB_URL%
>>"%DEN_WEB_ENV%" echo DEN_AUTH_FALLBACK_BASE=http://127.0.0.1:8790
>>"%DEN_WEB_ENV%" echo DEN_WEB_PUBLIC_ORIGIN=%DEN_WEB_URL%
>>"%DEN_WEB_ENV%" echo NEXT_PUBLIC_POSTHOG_KEY=
>>"%DEN_WEB_ENV%" echo NEXT_PUBLIC_POSTHOG_API_KEY=

if exist "%ROOT%\ee\apps\inference\.env" copy /y "%ROOT%\ee\apps\inference\.env" "%ROOT%\ee\apps\inference\.env.bak" >nul
set "INFERENCE_ENV=%ROOT%\ee\apps\inference\.env"
>"%INFERENCE_ENV%" echo PORT=8791
>>"%INFERENCE_ENV%" echo CORS_ORIGINS=%CORS_ORIGINS%
>>"%INFERENCE_ENV%" echo DATABASE_URL=%DATABASE_URL%
>>"%INFERENCE_ENV%" echo DB_MODE=mysql
>>"%INFERENCE_ENV%" echo DEN_DB_ENCRYPTION_KEY=%DEN_DB_ENCRYPTION_KEY%
>>"%INFERENCE_ENV%" echo INFERENCE_PROXY_BASE_URL=http://%DEN_HOST%:8791
>>"%INFERENCE_ENV%" echo OPENROUTER_UPSTREAM_URL=https://openrouter.ai/api/v1
>>"%INFERENCE_ENV%" echo INFERENCE_ADMIN_TOKEN=%INFERENCE_ADMIN_TOKEN%
>>"%INFERENCE_ENV%" echo INFERENCE_WEBHOOK_SECRET=%INFERENCE_WEBHOOK_SECRET%
>>"%INFERENCE_ENV%" echo INFERENCE_CREDITS_PER_DOLLAR=1000000
echo [OK   ] .env 작성 완료 ^(백업: .env.bak^)

echo [4/5][MIGRATE] den-db 마이그레이션 실행
pushd "%ROOT%\tools\den-db"
set "DATABASE_URL=%DATABASE_URL%"
set "DEN_DB_ENCRYPTION_KEY=%DEN_DB_ENCRYPTION_KEY%"
call node --import tsx node_modules\drizzle-kit\bin.cjs migrate --config drizzle.config.ts
if errorlevel 1 (popd & goto :fail)
call node --import tsx scripts\ensure-fulltext-indexes.ts
if errorlevel 1 (popd & goto :fail)
popd
echo [OK   ] 마이그레이션 완료

echo.
echo ==================================================
echo [OK] setup_offline.bat 완료
echo ==================================================
echo 다음 단계:
echo   1. start_offline.bat 실행
if defined ADMIN_EMAIL (
  echo   2. 브라우저: %DEN_WEB_URL%/ 에서 %ADMIN_EMAIL% 로 첫 관리자 계정이 자동 생성됩니다.
) else (
  echo   2. 브라우저 접속 전에 ee\apps\den-api\.env 의 DEN_SINGLE_ORG_OWNER_EMAILS /
  echo      DEN_BOOTSTRAP_ADMIN_EMAILS 에 관리자 이메일을 채우세요 ^(콤마로 여러 명 가능^).
)
echo   3. MySQL 자격증명 파일 ^(비공개 유지^): %DATA_DIR%\.credentials
echo ==================================================
goto :success

:fail
echo.
echo [FAILED] setup_offline.bat did not complete successfully.
if not defined NO_PAUSE pause
exit /b 1

:success
if not defined NO_PAUSE pause
exit /b 0

:resolve_auto_host
echo [INFO ] Detecting this PC's LAN IPv4 for LAN access...
set "ALLOW_HOST="
for /f "usebackq delims=" %%I in (`powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS_DIR%\detect_lan_ip.ps1"`) do set "ALLOW_HOST=%%I"
if not defined ALLOW_HOST (
  echo [WARN ] LAN IPv4 not detected. Writing localhost-only .env. Use --allow-host=^<IP^> to force.
  goto :eof
)
echo [INFO ] LAN IPv4 = !ALLOW_HOST!
goto :eof

:help
echo Usage: setup_offline.bat [--dry-run] [--no-pause] [--local] [--allow-host=^<host^>] [--admin-email=^<email^>]
echo.
echo Installs the packaged Den offline bundle on a closed-network Windows PC.
echo - Extracts/initializes a portable MySQL 8.4 instance under mysql\ and data\mysql\
echo - Writes ee\apps\den-api\.env, ee\apps\den-web\.env, ee\apps\inference\.env (backup: .env.bak)
echo - Runs den-db drizzle migrations from tools\den-db (bundled drizzle-kit + tsx, no pnpm needed)
echo.
echo By default writes a LAN .env: this PC's LAN IPv4 is auto-detected. If no LAN IPv4 is found it
echo falls back to localhost.
echo.
echo --local                 Write a localhost-only .env (no LAN exposure).
echo --allow-host=^<host^>     Force a specific LAN host/IP instead of auto-detection.
echo --admin-email=^<email^>   Email that will be auto-bootstrapped as the first Den admin/owner on
echo                         first den-api start (sets DEN_SINGLE_ORG_OWNER_EMAILS and
echo                         DEN_BOOTSTRAP_ADMIN_EMAILS). Can also be set via edited .env afterward.
echo --no-pause               Never wait on a pause prompt (non-interactive).
exit /b 0

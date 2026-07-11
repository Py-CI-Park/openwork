@echo off
setlocal EnableExtensions EnableDelayedExpansion

REM OpenWork Den closed-network packaging — step 1 of 3.
REM Run this on an INTERNET-CONNECTED Windows PC with pnpm/Node already installed. It builds the
REM Den self-host stack (den-api, den-web, inference, den-db migration tooling) and packages a
REM self-contained ZIP that setup_offline.bat / start_offline.bat can install and run on a
REM closed-network PC with no internet access at any point.
REM
REM Pattern mirrors the sibling AeroOne project's offline_package.bat / setup_offline.bat /
REM start_offline.bat trio, adapted for a pnpm workspace: instead of copying node_modules
REM directly (which would carry pnpm's symlinks to a machine-local global store and break on a
REM different PC), each deployable app is produced with `pnpm deploy`, which pnpm documents as
REM producing a self-contained, portable node_modules (real files, not store symlinks) —
REM see https://pnpm.io/cli/deploy. This workspace does not set injectWorkspacePackages: true in
REM pnpm-workspace.yaml, so deploy calls below pass --legacy.

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "DRY_RUN="
if /I "%~1"=="--dry-run" set "DRY_RUN=1"
if /I "%~1"=="--help" goto :help

for /f %%I in ('powershell -NoProfile -Command "(Get-Date).ToString(\"yyyyMMdd-HHmmss\")"') do set "STAMP=%%I"
set "GIT_VERSION="
for /f "delims=" %%V in ('git describe --tags --abbrev^=0 2^>nul') do set "GIT_VERSION=%%V"
set "DIST_DIR=%ROOT%\dist"
set "STAGE_DIR=%DIST_DIR%\closed-network-package-%STAMP%"
set "PKG_STAGE=%STAGE_DIR%\openwork-den"
if defined GIT_VERSION (
  set "ZIP_PATH=%DIST_DIR%\openwork-den-offline-%GIT_VERSION%-%STAMP%.zip"
) else (
  set "ZIP_PATH=%DIST_DIR%\openwork-den-offline-%STAMP%.zip"
)
set "INSTALLER_SRC=%ROOT%\packaging\closed-network\offline_installers"
set "HELPER_SRC=%ROOT%\packaging\closed-network\scripts"

if "%DRY_RUN%"=="1" goto :dry_run_emit
goto :real_run

:dry_run_emit
echo [DRY-RUN] pnpm install --frozen-lockfile --filter "@openwork-ee/den-api..." --filter "@openwork-ee/den-web..." --filter "@openwork-ee/inference..." --filter "@openwork-ee/den-db..."
echo [DRY-RUN] build chain: @openwork/types -^> @openwork/ui -^> @openwork/email -^> @openwork/install-config -^> @openwork-ee/utils -^> @openwork-ee/den-db
echo [DRY-RUN] build apps: @openwork-ee/den-api, @openwork-ee/den-web, @openwork-ee/inference
echo [DRY-RUN] create %PKG_STAGE%
echo [DRY-RUN] pnpm --filter @openwork-ee/den-api deploy %PKG_STAGE%\ee\apps\den-api --legacy --prod
echo [DRY-RUN] pnpm --filter @openwork-ee/den-web deploy %PKG_STAGE%\ee\apps\den-web --legacy --prod
echo [DRY-RUN] pnpm --filter @openwork-ee/inference deploy %PKG_STAGE%\ee\apps\inference --legacy --prod
echo [DRY-RUN] pnpm --filter @openwork-ee/den-db deploy %PKG_STAGE%\tools\den-db --legacy  ^(keeps drizzle-kit/tsx devDependencies for offline migrations^)
echo [DRY-RUN] robocopy packaging\closed-network\scripts -^> %PKG_STAGE%\scripts
echo [DRY-RUN] copy docs\runbook\closed-network-den-install-manual.md -^> %PKG_STAGE%\docs\
echo [DRY-RUN] copy setup_offline.bat / start_offline.bat / stop_offline.bat -^> %PKG_STAGE%\
echo [DRY-RUN] copy offline_installers ^(if present^) -^> %PKG_STAGE%\offline_assets\installers
echo [DRY-RUN] Compress-Archive to %ZIP_PATH%
exit /b 0

:real_run

where pnpm >nul 2>&1
if errorlevel 1 (
  echo [ERROR] pnpm not found on PATH. Run: corepack enable ^&^& corepack prepare pnpm@11.4.0 --activate
  exit /b 1
)

if exist "%STAGE_DIR%" rmdir /s /q "%STAGE_DIR%"
mkdir "%PKG_STAGE%" || exit /b 1
if not exist "%DIST_DIR%" mkdir "%DIST_DIR%"

pushd "%ROOT%"

echo [1/5][INSTALL] pnpm install --frozen-lockfile ^(scoped to the Den stack — skips Electron/Tauri/orchestrator^)
call pnpm install --frozen-lockfile --filter "@openwork-ee/den-api..." --filter "@openwork-ee/den-web..." --filter "@openwork-ee/inference..." --filter "@openwork-ee/den-db..." || (popd & exit /b 1)

echo [2/5][BUILD] workspace dependency chain
call pnpm --filter @openwork/types build || (popd & exit /b 1)
call pnpm --filter @openwork/ui build || (popd & exit /b 1)
call pnpm --filter @openwork/email build || (popd & exit /b 1)
call pnpm --filter @openwork/install-config build || (popd & exit /b 1)
call pnpm --filter @openwork-ee/utils build || (popd & exit /b 1)
call pnpm --filter @openwork-ee/den-db build || (popd & exit /b 1)

echo [3/5][BUILD] den-api / den-web / inference
call pnpm --filter @openwork-ee/den-api build || (popd & exit /b 1)
call pnpm --filter @openwork-ee/den-web build || (popd & exit /b 1)
call pnpm --filter @openwork-ee/inference build || (popd & exit /b 1)

echo [4/5][DEPLOY] pnpm deploy each service into the offline stage ^(self-contained node_modules, no store symlinks^)
call pnpm --filter @openwork-ee/den-api deploy "%PKG_STAGE%\ee\apps\den-api" --legacy --prod || (popd & exit /b 1)
call pnpm --filter @openwork-ee/den-web deploy "%PKG_STAGE%\ee\apps\den-web" --legacy --prod || (popd & exit /b 1)
call pnpm --filter @openwork-ee/inference deploy "%PKG_STAGE%\ee\apps\inference" --legacy --prod || (popd & exit /b 1)
call pnpm --filter @openwork-ee/den-db deploy "%PKG_STAGE%\tools\den-db" --legacy || (popd & exit /b 1)

popd

echo [5/5][PACKAGE] bundling scripts, docs, installers, zipping
robocopy "%HELPER_SRC%" "%PKG_STAGE%\scripts" /E /R:1 /W:1 /NFL /NDL /NJH /NJS /XF .gitkeep >nul
if errorlevel 8 exit /b 1

if not exist "%PKG_STAGE%\docs" mkdir "%PKG_STAGE%\docs"
copy /y "%ROOT%\docs\runbook\closed-network-den-install-manual.md" "%PKG_STAGE%\docs\" >nul
if errorlevel 1 (echo [ERROR] failed to copy closed-network-den-install-manual.md & exit /b 1)

copy /y "%ROOT%\setup_offline.bat" "%PKG_STAGE%\" >nul
if errorlevel 1 (echo [ERROR] failed to copy setup_offline.bat & exit /b 1)
copy /y "%ROOT%\start_offline.bat" "%PKG_STAGE%\" >nul
if errorlevel 1 (echo [ERROR] failed to copy start_offline.bat & exit /b 1)
copy /y "%ROOT%\stop_offline.bat" "%PKG_STAGE%\" >nul
if errorlevel 1 (echo [ERROR] failed to copy stop_offline.bat & exit /b 1)

if exist "%INSTALLER_SRC%" (
  robocopy "%INSTALLER_SRC%" "%PKG_STAGE%\offline_assets\installers" /E /R:1 /W:1 /NFL /NDL /NJH /NJS /XF .gitkeep >nul
  if errorlevel 8 exit /b 1
)

REM Fail loud rather than silently shipping a ZIP missing an expected file.
if not exist "%PKG_STAGE%\docs\closed-network-den-install-manual.md" (echo [ERROR] docs\closed-network-den-install-manual.md missing from stage & exit /b 1)
if not exist "%PKG_STAGE%\setup_offline.bat" (echo [ERROR] setup_offline.bat missing from stage & exit /b 1)
if not exist "%PKG_STAGE%\start_offline.bat" (echo [ERROR] start_offline.bat missing from stage & exit /b 1)
if not exist "%PKG_STAGE%\stop_offline.bat" (echo [ERROR] stop_offline.bat missing from stage & exit /b 1)
if not exist "%PKG_STAGE%\scripts\mysql_portable.ps1" (echo [ERROR] scripts\mysql_portable.ps1 missing from stage & exit /b 1)

>"%PKG_STAGE%\offline_assets\README-OFFLINE.txt" echo OpenWork Den offline package - quick start
>>"%PKG_STAGE%\offline_assets\README-OFFLINE.txt" echo 1. (optional) Place Node.js LTS installer + MySQL 8.4 noinstall ZIP in offline_assets\installers if not already bundled.
>>"%PKG_STAGE%\offline_assets\README-OFFLINE.txt" echo 2. On the closed-network PC: run setup_offline.bat, then start_offline.bat.
>>"%PKG_STAGE%\offline_assets\README-OFFLINE.txt" echo 3. Full step-by-step manual: docs\closed-network-den-install-manual.md

if exist "%ZIP_PATH%" del /f /q "%ZIP_PATH%"
powershell -NoProfile -Command "Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::CreateFromDirectory('%PKG_STAGE%', '%ZIP_PATH%', [System.IO.Compression.CompressionLevel]::Fastest, $false)" || exit /b 1

echo [OK] offline package created: %ZIP_PATH%
exit /b 0

:help
echo Usage: offline_package.bat [--dry-run]
echo.
echo Builds and packages the Den self-host stack (den-api, den-web, inference, den-db migration
echo tooling) into a ZIP for closed-network Windows PCs. Run this on an internet-connected
echo Windows PC with pnpm/Node already installed.
echo.
echo Bundle includes: built den-api/den-web/inference with self-contained node_modules (via
echo pnpm deploy), den-db migration tooling (drizzle-kit + tsx + SQL migrations), setup/start/stop
echo scripts, the closed-network runbook, and optional Node.js/MySQL installers.
exit /b 0

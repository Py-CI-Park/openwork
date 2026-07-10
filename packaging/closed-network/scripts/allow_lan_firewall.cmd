@echo off
setlocal EnableExtensions
chcp 65001 >nul

REM OpenWork Den closed-network LAN inbound firewall helper.
REM 폐쇄망 LAN 의 다른 PC 가 이 PC 의 den-web(3005)/den-api(8790)/inference(8791) 에
REM 접속하려면 Windows 방화벽 인바운드 허용 규칙이 필요하다. 같은 PC 에서만 쓰는
REM 경우는 보통 필요 없다. start_offline.bat --allow-host=<IP> 와 짝으로 사용한다.
REM MySQL(3306)은 의도적으로 열지 않는다 — loopback 전용, 앱 서비스만 LAN 에 노출한다.

set "DEN_WEB_PORT=3005"
set "DEN_API_PORT=8790"
set "INFERENCE_PORT=8791"
set "RULE_WEB=OpenWork Den Web %DEN_WEB_PORT%"
set "RULE_API=OpenWork Den API %DEN_API_PORT%"
set "RULE_INFERENCE=OpenWork Den Inference %INFERENCE_PORT%"
set "ACTION=add"

if /I "%~1"=="--help" goto :help
if /I "%~1"=="-h" goto :help
if /I "%~1"=="/?" goto :help
if /I "%~1"=="--remove" set "ACTION=remove"

REM netsh advfirewall 은 관리자 권한이 필요하다. net session 으로 권한을 확인한다.
net session >nul 2>&1
if errorlevel 1 (
  echo [ERROR] 관리자 권한이 필요합니다. 이 스크립트를 "관리자 권한으로 실행" 하세요.
  echo [ERROR] Administrator privileges required. Re-run this script as Administrator.
  exit /b 1
)

if /I "%ACTION%"=="remove" goto :remove

echo [INFO ] Adding inbound allow rules ^(profile=any, remoteip=LocalSubnet only^).
netsh advfirewall firewall add rule name="%RULE_WEB%" dir=in action=allow protocol=TCP localport=%DEN_WEB_PORT% profile=any remoteip=LocalSubnet
if errorlevel 1 goto :fail
netsh advfirewall firewall add rule name="%RULE_API%" dir=in action=allow protocol=TCP localport=%DEN_API_PORT% profile=any remoteip=LocalSubnet
if errorlevel 1 goto :fail
netsh advfirewall firewall add rule name="%RULE_INFERENCE%" dir=in action=allow protocol=TCP localport=%INFERENCE_PORT% profile=any remoteip=LocalSubnet
if errorlevel 1 goto :fail
echo [OK   ] LAN inbound allowed for %DEN_WEB_PORT% / %DEN_API_PORT% / %INFERENCE_PORT%.
echo [OK   ] Other PCs on the same subnet can now reach http://^<this-PC-IP^>:%DEN_WEB_PORT%/
echo [INFO ] MySQL (3306) is intentionally NOT opened — it stays loopback-only.
echo [INFO ] To revert: packaging\closed-network\scripts\allow_lan_firewall.cmd --remove
exit /b 0

:remove
echo [INFO ] Removing OpenWork Den inbound firewall rules.
netsh advfirewall firewall delete rule name="%RULE_WEB%" >nul 2>&1
netsh advfirewall firewall delete rule name="%RULE_API%" >nul 2>&1
netsh advfirewall firewall delete rule name="%RULE_INFERENCE%" >nul 2>&1
echo [OK   ] Removed OpenWork Den inbound rules ^(if they existed^).
exit /b 0

:fail
echo [FAILED] netsh could not add the firewall rule.
echo [INFO  ] Re-run as Administrator and verify Windows Firewall is available.
exit /b 1

:help
echo Usage: allow_lan_firewall.cmd [--remove] [--help]
echo.
echo Adds Windows Firewall inbound allow rules so other PCs on the same closed LAN can
echo reach Den web ^(%DEN_WEB_PORT%^), Den API ^(%DEN_API_PORT%^), and inference ^(%INFERENCE_PORT%^).
echo Scope: profile=any, remoteip=LocalSubnet ^(local subnet only; not exposed beyond LAN^).
echo Must be run as Administrator. Pair with: start_offline.bat --allow-host=^<IP^>.
echo.
echo   --remove   Delete the inbound rules created by this script.
echo   --help     Show this help.
exit /b 0

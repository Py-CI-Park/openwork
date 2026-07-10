# OpenWork Den closed-network packaging — portable MySQL (noinstall ZIP) helper.
# Wraps the handful of mysqld/mysql.exe invocations setup_offline.bat / start_offline.bat /
# stop_offline.bat need, so the batch files stay thin. One action per call.
#
# Actions:
#   Init       - initialize a fresh datadir (skipped if it already has content: reuse, like
#                AeroOne reuses an existing backend\.venv instead of recreating it)
#   Start      - start mysqld detached, bound to 127.0.0.1:<Port>, write PID to <DataDir>\mysqld.pid
#   WaitReady  - poll 127.0.0.1:<Port> until mysqld accepts TCP connections (or timeout)
#   Bootstrap  - first-run only: set the root password, create the app database + app user,
#                write DataDir\.credentials (root pw + app pw), scoped to <Database>.* only
#   Shutdown   - graceful `mysqladmin shutdown` using the root password from .credentials,
#                falls back to killing the PID from mysqld.pid if that fails
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet("Init", "Start", "WaitReady", "Bootstrap", "Shutdown")]
  [string]$Action,

  [Parameter(Mandatory = $true)]
  [string]$MysqlRoot,

  [Parameter(Mandatory = $true)]
  [string]$DataDir,

  [int]$Port = 3306,
  [int]$TimeoutSeconds = 30,
  [string]$Database = "openwork_den",
  [string]$AppUser = "openwork"
)

$ErrorActionPreference = "Stop"
$mysqld = Join-Path $MysqlRoot "bin\mysqld.exe"
$mysqlCli = Join-Path $MysqlRoot "bin\mysql.exe"
$mysqladmin = Join-Path $MysqlRoot "bin\mysqladmin.exe"
$pidFile = Join-Path $DataDir "mysqld.pid"
$credsFile = Join-Path $DataDir ".credentials"

function New-Secret {
  param([int]$Bytes = 24)
  $buffer = [byte[]]::new($Bytes)
  [Security.Cryptography.RandomNumberGenerator]::Fill($buffer)
  return [BitConverter]::ToString($buffer).Replace('-', '').ToLowerInvariant()
}

switch ($Action) {
  "Init" {
    if ((Test-Path $DataDir) -and (Get-ChildItem $DataDir -ErrorAction SilentlyContinue | Select-Object -First 1)) {
      Write-Host "[INFO] MySQL datadir already initialized: $DataDir (reusing)"
      exit 0
    }
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
    & $mysqld --initialize-insecure --basedir="$MysqlRoot" --datadir="$DataDir"
    if ($LASTEXITCODE -ne 0) {
      Write-Host "[ERROR] mysqld --initialize-insecure failed (exit $LASTEXITCODE)"
      exit 1
    }
    Write-Host "[OK] MySQL datadir initialized: $DataDir"
    exit 0
  }

  "Start" {
    $proc = Start-Process -FilePath $mysqld -ArgumentList @(
      "--basedir=$MysqlRoot",
      "--datadir=$DataDir",
      "--port=$Port",
      "--bind-address=127.0.0.1",
      "--console"
    ) -PassThru -WindowStyle Hidden
    Set-Content -Path $pidFile -Value $proc.Id
    Write-Host "[OK] mysqld starting (pid $($proc.Id), port $Port)"
    exit 0
  }

  "WaitReady" {
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
      $client = New-Object System.Net.Sockets.TcpClient
      try {
        $async = $client.BeginConnect("127.0.0.1", $Port, $null, $null)
        if ($async.AsyncWaitHandle.WaitOne(1000, $false)) {
          $client.EndConnect($async)
          Write-Host "[READY] MySQL is accepting connections on port $Port."
          exit 0
        }
      } catch {
        # not ready yet
      } finally {
        $client.Close()
      }
      Start-Sleep -Seconds 1
    }
    Write-Host "[ERROR] MySQL did not become ready on port $Port within $TimeoutSeconds seconds."
    exit 1
  }

  "Bootstrap" {
    if (Test-Path $credsFile) {
      Write-Host "[INFO] Credentials file already exists: $credsFile (skipping bootstrap, reusing existing DB user)"
      exit 0
    }
    $rootPassword = New-Secret
    $appPassword = New-Secret

    $sql = @"
ALTER USER 'root'@'localhost' IDENTIFIED BY '$rootPassword';
CREATE DATABASE IF NOT EXISTS ``$Database`` CHARACTER SET utf8mb4;
CREATE USER IF NOT EXISTS '$AppUser'@'127.0.0.1' IDENTIFIED BY '$appPassword';
GRANT ALL PRIVILEGES ON ``$Database``.* TO '$AppUser'@'127.0.0.1';
FLUSH PRIVILEGES;
"@
    $sqlFile = Join-Path $env:TEMP "openwork-den-bootstrap-$([guid]::NewGuid().ToString('N')).sql"
    Set-Content -Path $sqlFile -Value $sql -Encoding ASCII
    try {
      & $mysqlCli --host=127.0.0.1 --port=$Port --user=root --execute="source $sqlFile"
      if ($LASTEXITCODE -ne 0) {
        Write-Host "[ERROR] MySQL bootstrap SQL failed (exit $LASTEXITCODE)"
        exit 1
      }
    } finally {
      Remove-Item -Force $sqlFile -ErrorAction SilentlyContinue
    }

    $lines = @(
      "ROOT_PASSWORD=$rootPassword",
      "APP_USER=$AppUser",
      "APP_PASSWORD=$appPassword",
      "DATABASE=$Database",
      "PORT=$Port"
    )
    Set-Content -Path $credsFile -Value $lines -Encoding ASCII
    Write-Host "[OK] MySQL bootstrapped. Credentials written to $credsFile (keep this file private)."
    exit 0
  }

  "Shutdown" {
    if (Test-Path $credsFile) {
      $creds = @{}
      foreach ($line in Get-Content $credsFile) {
        if ($line -match '^([A-Z_]+)=(.*)$') { $creds[$matches[1]] = $matches[2] }
      }
      if ($creds.ContainsKey("ROOT_PASSWORD")) {
        & $mysqladmin --host=127.0.0.1 --port=$Port --user=root --password="$($creds.ROOT_PASSWORD)" shutdown 2>$null
        if ($LASTEXITCODE -eq 0) {
          Write-Host "[OK] mysqld shut down cleanly."
          exit 0
        }
      }
    }
    if (Test-Path $pidFile) {
      $procId = Get-Content $pidFile | Select-Object -First 1
      Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
      Write-Host "[WARN] mysqladmin shutdown unavailable; force-stopped mysqld pid $procId instead."
      exit 0
    }
    Write-Host "[WARN] No credentials or PID file found; mysqld may not be running."
    exit 0
  }
}

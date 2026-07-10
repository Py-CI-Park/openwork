# OpenWork Den closed-network packaging — generic multi-service readiness waiter.
# Waits for each entry in -Labels/-Urls/-TimeoutsSeconds (parallel arrays, same length) to answer
# HTTP 200, in order, then optionally opens -BrowserUrl. Mirrors AeroOne's
# scripts\windows\wait_for_services.ps1 pattern but generalized from a fixed backend/frontend pair
# to an arbitrary list of HTTP health endpoints (mysqld is checked via TCP port instead, since it
# has no HTTP health endpoint — see -MysqlPort).
param(
  [Parameter(Mandatory = $true)]
  [string[]]$Labels,

  [Parameter(Mandatory = $true)]
  [string[]]$Urls,

  [Parameter(Mandatory = $true)]
  [int[]]$TimeoutsSeconds,

  [int]$MysqlPort = 0,
  [int]$MysqlTimeoutSeconds = 30,

  [string]$BrowserUrl = ""
)

$ErrorActionPreference = "Stop"

function Test-TcpPort {
  param([int]$Port, [int]$ConnectTimeoutMs = 1000)

  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $async = $client.BeginConnect("127.0.0.1", $Port, $null, $null)
    if (-not $async.AsyncWaitHandle.WaitOne($ConnectTimeoutMs, $false)) {
      return $false
    }
    $client.EndConnect($async)
    return $true
  } catch {
    return $false
  } finally {
    $client.Close()
  }
}

function Wait-TcpReady {
  param([string]$Label, [int]$Port, [int]$TimeoutSeconds)

  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  while ((Get-Date) -lt $deadline) {
    if (Test-TcpPort -Port $Port) {
      Write-Host "[READY] $Label (port $Port) is accepting TCP connections."
      return $true
    }
    Start-Sleep -Seconds 1
  }
  Write-Host "[ERROR] $Label (port $Port) did not become ready within $TimeoutSeconds seconds."
  return $false
}

function Wait-HttpReady {
  param([string]$Label, [string]$Url, [int]$TimeoutSeconds)

  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  while ((Get-Date) -lt $deadline) {
    try {
      $response = Invoke-WebRequest -UseBasicParsing -TimeoutSec 3 -Uri $Url
      if ($response.StatusCode -eq 200) {
        Write-Host "[READY] $Label ($Url) responded 200."
        return $true
      }
    } catch {
      # not ready yet, keep polling
    }
    Start-Sleep -Seconds 1
  }
  Write-Host "[ERROR] $Label ($Url) did not respond 200 within $TimeoutSeconds seconds."
  return $false
}

if ($MysqlPort -gt 0) {
  if (-not (Wait-TcpReady -Label "MySQL" -Port $MysqlPort -TimeoutSeconds $MysqlTimeoutSeconds)) {
    exit 1
  }
}

if ($Labels.Count -ne $Urls.Count -or $Labels.Count -ne $TimeoutsSeconds.Count) {
  Write-Host "[ERROR] -Labels, -Urls, and -TimeoutsSeconds must have the same number of entries."
  exit 1
}

for ($i = 0; $i -lt $Labels.Count; $i++) {
  if (-not (Wait-HttpReady -Label $Labels[$i] -Url $Urls[$i] -TimeoutSeconds $TimeoutsSeconds[$i])) {
    exit 1
  }
}

if ($BrowserUrl -ne "") {
  Start-Process $BrowserUrl | Out-Null
  Write-Host "[READY] Opened browser: $BrowserUrl"
}

exit 0

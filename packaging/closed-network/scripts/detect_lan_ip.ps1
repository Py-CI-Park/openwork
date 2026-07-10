# OpenWork Den closed-network packaging — primary LAN IPv4 autodetect (for --allow-host=auto).
# Prefers the IPv4 of an Up adapter that has a default gateway (primary uplink). If there is no
# gateway (common on a closed network), falls back to the first private IPv4 (192.168 / 10 /
# 172.16-31) that is not loopback (127.*) or APIPA (169.254.*). Prints exactly one IP on success
# and prints nothing if no candidate is found.
$ErrorActionPreference = 'SilentlyContinue'

$ip = $null

$gw = Get-NetIPConfiguration |
  Where-Object { $_.NetAdapter -and $_.NetAdapter.Status -eq 'Up' -and $_.IPv4DefaultGateway } |
  Select-Object -First 1
if ($gw -and $gw.IPv4Address) {
  $ip = @($gw.IPv4Address)[0].IPAddress
}

if (-not $ip) {
  $candidate = Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object {
      $_.IPAddress -notlike '127.*' -and
      $_.IPAddress -notlike '169.254.*' -and
      (
        $_.IPAddress -like '192.168.*' -or
        $_.IPAddress -like '10.*' -or
        $_.IPAddress -match '^172\.(1[6-9]|2[0-9]|3[0-1])\.'
      )
    } |
    Select-Object -First 1
  if ($candidate) { $ip = $candidate.IPAddress }
}

if ($ip) { Write-Output $ip }

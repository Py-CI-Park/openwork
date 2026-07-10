# OpenWork Den closed-network packaging — random secret generator.
# Prints a single lowercase hex string of the requested byte length (default 32 bytes = 64 hex
# chars, comfortably over the >=32-character minimum Den requires for BETTER_AUTH_SECRET /
# DEN_DB_ENCRYPTION_KEY / inference tokens). Uses a CSPRNG, not Get-Random.
param(
  [int]$Bytes = 32
)

$buffer = [byte[]]::new($Bytes)
[Security.Cryptography.RandomNumberGenerator]::Fill($buffer)
Write-Output ([BitConverter]::ToString($buffer).Replace('-', '').ToLowerInvariant())

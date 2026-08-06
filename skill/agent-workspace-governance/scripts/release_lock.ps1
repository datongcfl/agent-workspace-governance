param(
  [Parameter(Mandatory=$true)][string]$LockFile,
  [Parameter(Mandatory=$true)][string]$Owner,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $LockFile)) { Write-Host "lock not found: $LockFile"; exit 0 }
$payload = Get-Content -LiteralPath $LockFile -Raw | ConvertFrom-Json
if ($payload.owner -ne $Owner) {
  Write-Error "Lock owner mismatch. Expected $Owner but lock belongs to $($payload.owner)."
  exit 4
}
if ($DryRun) { Write-Output "DRY-RUN: would release $LockFile (owner=$Owner)"; exit 0 }
Remove-Item -LiteralPath $LockFile -Force
Write-Host "released: $LockFile"
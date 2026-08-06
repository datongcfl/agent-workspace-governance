param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [Parameter(Mandatory=$true)][string]$Owner,
  [Parameter(Mandatory=$true)][string]$Task,
  [ValidateSet('write-lock','review-lock','read-watch')][string]$LockType = 'write-lock',
  [ValidateSet('executor','reviewer','observer')][string]$Role = 'executor',
  [string[]]$Files = @(),
  [string]$Intent = '',
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

if ($LockType -eq 'write-lock' -and $Role -ne 'executor') { throw 'write-lock requires Role executor.' }
if ($LockType -eq 'review-lock' -and $Role -ne 'reviewer') { throw 'review-lock requires Role reviewer.' }
if ($LockType -eq 'read-watch' -and $Role -ne 'observer') { throw 'read-watch requires Role observer.' }

$lockDir = Join-Path (Join-Path $WorkspaceRoot '_locks') $ProjectName

if ($DryRun) {
  $preview = [ordered]@{ lock_type = $LockType; project = $ProjectName; owner = $Owner; task = $Task; lock_dir = $lockDir; dry_run = $true }
  $preview | ConvertTo-Json -Depth 5; exit 0
}

New-Item -ItemType Directory -Force -Path $lockDir | Out-Null

$existing = @(Get-ChildItem -LiteralPath $lockDir -Filter '*.lock.json' -File -ErrorAction SilentlyContinue | ForEach-Object {
  try {
    $payload = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
    $payload | Add-Member -NotePropertyName lock_file -NotePropertyValue $_.FullName -Force
    $payload
  } catch {
    [pscustomobject]@{ lock_file = $_.FullName; lock_type = 'unknown'; parse_error = $true }
  }
})

if ($LockType -eq 'write-lock') {
  $writeLocks = @($existing | Where-Object { $_.lock_type -eq 'write-lock' -or -not $_.lock_type })
  if ($writeLocks.Count -gt 0) {
    Write-Error "Existing write-lock found. Review before continuing: $($writeLocks[0].lock_file)"
    exit 3
  }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$safeOwner = ($Owner -replace '[^A-Za-z0-9_-]+', '-')
$safeTask = ($Task -replace '[^A-Za-z0-9_-]+', '-')
$path = Join-Path $lockDir "$stamp-$safeOwner-$LockType-$safeTask.lock.json"
$payload = [ordered]@{
  owner = $Owner
  role = $Role
  lock_type = $LockType
  task = $Task
  project = $ProjectName
  files = $Files
  started_at = (Get-Date).ToString('o')
  intent = $Intent
}
$payload | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding UTF8
Write-Output $path
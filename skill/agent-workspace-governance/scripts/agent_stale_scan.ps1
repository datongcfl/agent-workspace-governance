param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [string]$ProjectName = '',
  [int]$SessionStaleMinutes = 120,
  [int]$LockStaleMinutes = 240,
  [switch]$Json,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

if ($DryRun) {
  $preview = [ordered]@{ workspace_root = $WorkspaceRoot; project = $ProjectName; session_stale_minutes = $SessionStaleMinutes; lock_stale_minutes = $LockStaleMinutes; dry_run = $true }
  $preview | ConvertTo-Json -Depth 5; exit 0
}

$locksRoot = Join-Path $WorkspaceRoot '_locks'
$now = Get-Date

function Read-JsonFile([string]$Path) {
  try {
    $payload = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    $payload | Add-Member -NotePropertyName file -NotePropertyValue $Path -Force
    return $payload
  } catch {
    return [pscustomobject]@{
      file = $Path
      parse_error = $true
      error = $_.Exception.Message
    }
  }
}

if (-not (Test-Path -LiteralPath $locksRoot)) {
  $empty = [ordered]@{
    workspace_root = $WorkspaceRoot
    project = $ProjectName
    stale_sessions = @()
    stale_locks = @()
    parse_errors = @()
    note = 'No _locks directory found.'
  }
  if ($Json) { $empty | ConvertTo-Json -Depth 8; exit 0 }
  Write-Output $empty.note
  exit 0
}

$searchRoot = if ($ProjectName) { Join-Path $locksRoot $ProjectName } else { $locksRoot }
$sessionFiles = @(Get-ChildItem -LiteralPath $searchRoot -Filter '*.session.json' -File -Recurse -ErrorAction SilentlyContinue)
$lockFiles = @(Get-ChildItem -LiteralPath $searchRoot -Filter '*.lock.json' -File -Recurse -ErrorAction SilentlyContinue)

$sessions = @($sessionFiles | ForEach-Object { Read-JsonFile $_.FullName })
$locks = @($lockFiles | ForEach-Object { Read-JsonFile $_.FullName })

$parseErrors = @($sessions + $locks | Where-Object { $_.parse_error })

$staleSessions = @($sessions | Where-Object {
  -not $_.parse_error -and $_.started_at -and (($now - [datetime]$_.started_at).TotalMinutes -ge $SessionStaleMinutes)
} | ForEach-Object {
  [pscustomobject]@{
    session_id = $_.session_id
    agent = $_.agent
    role = $_.role
    position = $_.position
    project = $_.project
    started_at = $_.started_at
    age_minutes = [math]::Round(($now - [datetime]$_.started_at).TotalMinutes, 1)
    file = $_.file
    recommendation = 'Ask owner/user before releasing. Do not auto-delete.'
  }
})

$staleLocks = @($locks | Where-Object {
  -not $_.parse_error -and $_.started_at -and (($now - [datetime]$_.started_at).TotalMinutes -ge $LockStaleMinutes)
} | ForEach-Object {
  [pscustomobject]@{
    owner = $_.owner
    role = $_.role
    lock_type = $_.lock_type
    task = $_.task
    project = $_.project
    started_at = $_.started_at
    age_minutes = [math]::Round(($now - [datetime]$_.started_at).TotalMinutes, 1)
    file = $_.file
    recommendation = 'Requires user confirmation before release.'
  }
})

$report = [ordered]@{
  workspace_root = $WorkspaceRoot
  project = $ProjectName
  session_stale_minutes = $SessionStaleMinutes
  lock_stale_minutes = $LockStaleMinutes
  session_count = $sessions.Count
  lock_count = $locks.Count
  stale_session_count = $staleSessions.Count
  stale_lock_count = $staleLocks.Count
  parse_error_count = $parseErrors.Count
  stale_sessions = @($staleSessions)
  stale_locks = @($staleLocks)
  parse_errors = @($parseErrors | ForEach-Object {
    [pscustomobject]@{
      file = $_.file
      error = $_.error
      recommendation = 'Inspect file; likely malformed or empty session artifact. Do not delete without user approval.'
    }
  })
}

if ($Json) { $report | ConvertTo-Json -Depth 10; exit 0 }

Write-Output "Project: $ProjectName"
Write-Output "Sessions: $($report.session_count), stale: $($report.stale_session_count)"
Write-Output "Locks: $($report.lock_count), stale: $($report.stale_lock_count)"
Write-Output "Parse errors: $($report.parse_error_count)"
foreach ($item in $staleSessions) { Write-Output "STALE SESSION: $($item.session_id) $($item.age_minutes)m $($item.file)" }
foreach ($item in $staleLocks) { Write-Output "STALE LOCK: $($item.lock_type) $($item.owner) $($item.age_minutes)m $($item.file)" }
foreach ($item in $report.parse_errors) { Write-Output "PARSE ERROR: $($item.file)" }

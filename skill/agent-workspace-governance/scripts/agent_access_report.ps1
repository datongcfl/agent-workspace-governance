param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [string]$ProjectName = '',
  [int]$Tail = 50,
  [switch]$Json,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

if ($DryRun) {
  $preview = [ordered]@{ workspace_root = $WorkspaceRoot; project = $ProjectName; tail = $Tail; dry_run = $true }
  $preview | ConvertTo-Json -Depth 5; exit 0
}

$logsRoot = Join-Path $WorkspaceRoot '_logs'
$accessLog = Join-Path $logsRoot '_agent_access.jsonl'
$positionLog = Join-Path $logsRoot '_agent_positions.jsonl'
$locksRoot = Join-Path $WorkspaceRoot '_locks'

$events = @()
if (Test-Path -LiteralPath $accessLog) {
  $events = @(Get-Content -LiteralPath $accessLog -Tail $Tail -ErrorAction SilentlyContinue | Where-Object { $_.Trim() } | ForEach-Object {
    try { $_ | ConvertFrom-Json } catch { $null }
  } | Where-Object { $_ })
}
if ($ProjectName) { $events = @($events | Where-Object { $_.project -eq $ProjectName }) }

$positions = @()
if (Test-Path -LiteralPath $positionLog) {
  $positions = @(Get-Content -LiteralPath $positionLog -Tail $Tail -ErrorAction SilentlyContinue | Where-Object { $_.Trim() } | ForEach-Object {
    try { $_ | ConvertFrom-Json } catch { $null }
  } | Where-Object { $_ })
}
if ($ProjectName) { $positions = @($positions | Where-Object { $_.project -eq $ProjectName }) }

$sessions = @()
$locks = @()
if (Test-Path -LiteralPath $locksRoot) {
  $sessionFiles = if ($ProjectName) {
    Get-ChildItem -LiteralPath (Join-Path $locksRoot $ProjectName) -Filter '*.session.json' -File -ErrorAction SilentlyContinue
  } else {
    Get-ChildItem -LiteralPath $locksRoot -Filter '*.session.json' -File -Recurse -ErrorAction SilentlyContinue
  }
  $sessions = @($sessionFiles | ForEach-Object {
    try { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json } catch { [ordered]@{ session_file = $_.FullName; parse_error = $true } }
  })

  $lockFiles = if ($ProjectName) {
    Get-ChildItem -LiteralPath (Join-Path $locksRoot $ProjectName) -Filter '*.lock.json' -File -ErrorAction SilentlyContinue
  } else {
    Get-ChildItem -LiteralPath $locksRoot -Filter '*.lock.json' -File -Recurse -ErrorAction SilentlyContinue
  }
  $locks = @($lockFiles | ForEach-Object {
    try {
      $payload = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
      $payload | Add-Member -NotePropertyName lock_file -NotePropertyValue $_.FullName -Force
      $payload
    } catch { [ordered]@{ lock_file = $_.FullName; parse_error = $true } }
  })
}

$summary = [ordered]@{
  workspace_root = $WorkspaceRoot
  project = $ProjectName
  access_log = $accessLog
  position_log = $positionLog
  event_count = $events.Count
  position_count = $positions.Count
  active_session_count = $sessions.Count
  active_lock_count = $locks.Count
  write_lock_count = @($locks | Where-Object { $_.lock_type -eq 'write-lock' }).Count
  review_lock_count = @($locks | Where-Object { $_.lock_type -eq 'review-lock' }).Count
  read_watch_count = @($locks | Where-Object { $_.lock_type -eq 'read-watch' }).Count
  active_sessions = @($sessions)
  active_locks = @($locks)
  recent_events = @($events)
  recent_positions = @($positions)
}

if ($Json) { $summary | ConvertTo-Json -Depth 10; exit 0 }

Write-Output "Workspace: $WorkspaceRoot"
Write-Output "Access log: $accessLog"
Write-Output "Position log: $positionLog"
Write-Output "Recent events: $($events.Count)"
Write-Output "Recent positions: $($positions.Count)"
Write-Output "Active sessions: $($sessions.Count)"
Write-Output "Active locks: $($locks.Count) | write: $($summary.write_lock_count) | review: $($summary.review_lock_count) | watch: $($summary.read_watch_count)"
if ($sessions.Count -gt 0) {
  Write-Output ''
  Write-Output 'Active sessions:'
  $sessions | ForEach-Object { Write-Output "- $($_.session_id) | $($_.agent) | $($_.role) | $($_.position) | $($_.project) | $($_.task)" }
}
if ($locks.Count -gt 0) {
  Write-Output ''
  Write-Output 'Active locks:'
  $locks | ForEach-Object { Write-Output "- $($_.lock_type) | $($_.owner) | $($_.role) | $($_.project) | $($_.task) | $($_.lock_file)" }
}
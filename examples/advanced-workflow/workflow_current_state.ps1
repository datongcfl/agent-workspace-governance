param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [string]$CurrentTask = "",
  [switch]$DryRun,
  [switch]$Json
)

$ErrorActionPreference = "Stop"

$projectRoot = Join-Path $WorkspaceRoot $ProjectName
$logsRoot = Join-Path $WorkspaceRoot "_logs"
$locksRoot = Join-Path $WorkspaceRoot "_locks"
$projectLogRoot = Join-Path $logsRoot $ProjectName
$stateFile = Join-Path $projectRoot "CURRENT_STATE.md"
$digestFile = Join-Path $projectRoot "STATE_DIGEST.json"
$versionFile = Join-Path $projectRoot "VERSION"
$taskQueue = Join-Path $projectRoot "TASK_QUEUE.md"
$versionPlan = Join-Path $projectRoot "VERSION_PLAN.md"
$inboxState = Join-Path (Join-Path $logsRoot "_decision_inbox") "decision_inbox.json"
$healthState = Join-Path (Join-Path $logsRoot "_health") "workflow_healthcheck.json"

if (-not (Test-Path -LiteralPath $projectRoot)) { throw "Project not found: $projectRoot" }

function Get-FileStamp([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return "" }
  return (Get-Item -LiteralPath $Path).LastWriteTime.ToString("o")
}

function Get-Version([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return "" }
  return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8).Trim()
}

function Get-StatusCounts([string]$Path) {
  $counts = [ordered]@{
    todo = 0
    in_progress = 0
    review_ready = 0
    changes_requested = 0
    done = 0
    deferred = 0
    superseded = 0
  }
  if (-not (Test-Path -LiteralPath $Path)) { return $counts }
  foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
    if ($line -match "^Status:\s*(.+?)\s*$") {
      $status = $matches[1].Trim()
      if ($counts.Contains($status)) { $counts[$status] = [int]$counts[$status] + 1 }
    }
  }
  return $counts
}

function Get-CurrentTaskBlock([string]$Path, [string]$TaskId) {
  if (-not $TaskId -or -not (Test-Path -LiteralPath $Path)) { return "" }
  $lines = Get-Content -LiteralPath $Path -Encoding UTF8
  $inside = $false
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($line in $lines) {
    if ($line -match "^##\s+") {
      if ($line -match ("^##\s+" + [regex]::Escape($TaskId) + "\s*$")) {
        $inside = $true
      } elseif ($inside) {
        break
      }
    }
    if ($inside) { $out.Add($line) }
  }
  return ($out -join [Environment]::NewLine)
}

$pendingCount = 0
if (Test-Path -LiteralPath $inboxState) {
  try { $pendingCount = [int]((Get-Content -LiteralPath $inboxState -Raw -Encoding UTF8 | ConvertFrom-Json).pending_count) } catch {}
}

$healthStatus = ""
if (Test-Path -LiteralPath $healthState) {
  try { $healthStatus = [string]((Get-Content -LiteralPath $healthState -Raw -Encoding UTF8 | ConvertFrom-Json).status) } catch {}
}

$lockDir = Join-Path $locksRoot $ProjectName
$activeLocks = 0
$activeSessions = 0
if (Test-Path -LiteralPath $lockDir) {
  $activeLocks = @(Get-ChildItem -LiteralPath $lockDir -Filter "*.lock.json" -File -ErrorAction SilentlyContinue).Count
  $activeSessions = @(Get-ChildItem -LiteralPath $lockDir -Filter "*.session.json" -File -ErrorAction SilentlyContinue).Count
}

$version = Get-Version $versionFile
$counts = Get-StatusCounts $taskQueue
$taskBlock = Get-CurrentTaskBlock $taskQueue $CurrentTask
$generated = (Get-Date).ToString("o")

$digest = [ordered]@{
  schema = "fuchang.current_state.v1"
  workspace_root = $WorkspaceRoot
  project = $ProjectName
  project_root = $projectRoot
  version = $version
  current_task = $CurrentTask
  health_status = $healthStatus
  pending_decisions = $pendingCount
  active_locks = $activeLocks
  active_sessions = $activeSessions
  status_counts = $counts
  files = [ordered]@{
    version = Get-FileStamp $versionFile
    task_queue = Get-FileStamp $taskQueue
    version_plan = Get-FileStamp $versionPlan
    workspace_protocol = Get-FileStamp (Join-Path $projectRoot "WORKSPACE_PROTOCOL.md")
    agents = Get-FileStamp (Join-Path $projectRoot "AGENTS.md")
  }
  generated_at = $generated
}

$lines = @()
$lines += "# Current State"
$lines += ""
$lines += "Generated: $generated"
$lines += "Workspace: $WorkspaceRoot"
$lines += "Project: $ProjectName"
$lines += "Project Root: $projectRoot"
$lines += "Version: $version"
$lines += "Current Task: $CurrentTask"
$lines += "Health: $healthStatus"
$lines += "Pending Decisions: $pendingCount"
$lines += "Active Locks: $activeLocks"
$lines += "Active Sessions: $activeSessions"
$lines += ""
$lines += "## Continuous Work Period"
$lines += ""
$lines += "If the same agent remains in the same project and session, do not reread full protocols for every new task. Read this file, the current task block, changed target files, and lock/decision status. Reread the minimal entry set when the session restarts, project changes, VERSION/TASK_QUEUE/VERSION_PLAN/protocol timestamps change, or cwd is outside the formal workspace."
$lines += ""
$lines += "## Permission Summary"
$lines += ""
$lines += "Auto-safe: read project files, write own session/exit logs, write reviewer reports, write observer notes, generate decision packages, refresh inbox/health, run dry-run checks."
$lines += "Needs user confirmation: source edits, VERSION/TASK_QUEUE/VERSION_PLAN changes, -ConfirmedByUser, archive actions, delete/move/overwrite user files, release another agent lock, change scheduled tasks, VPS/network/secrets/external notifications."
$lines += ""
$lines += "## Status Counts"
$lines += ""
foreach ($key in $counts.Keys) {
  $lines += "- ${key}: $($counts[$key])"
}
if ($taskBlock) {
  $lines += ""
  $lines += "## Current Task Block"
  $lines += ""
  $lines += '```text'
  $lines += $taskBlock
  $lines += '```'
}

if (-not $DryRun) {
  $utf8NoBom = New-Object System.Text.UTF8Encoding $false
  [System.IO.File]::WriteAllText($stateFile, ($lines -join [Environment]::NewLine), $utf8NoBom)
  [System.IO.File]::WriteAllText($digestFile, ($digest | ConvertTo-Json -Depth 12), $utf8NoBom)
}

$result = [ordered]@{
  project = $ProjectName
  version = $version
  current_task = $CurrentTask
  current_state = $stateFile
  state_digest = $digestFile
  pending_decisions = $pendingCount
  active_locks = $activeLocks
  active_sessions = $activeSessions
  dry_run = [bool]$DryRun
  generated_at = $generated
}

if ($Json) { $result | ConvertTo-Json -Depth 8; exit 0 }
$result.GetEnumerator() | ForEach-Object { Write-Output "$($_.Key): $($_.Value)" }

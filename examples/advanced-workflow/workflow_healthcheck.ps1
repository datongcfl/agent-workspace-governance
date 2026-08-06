param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [string[]]$ProjectName = @(),
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$logsRoot = Join-Path $WorkspaceRoot "_logs"
$healthDir = Join-Path $logsRoot "_health"
$healthJson = Join-Path $healthDir "workflow_healthcheck.json"
$healthMd = Join-Path $healthDir "WORKFLOW_HEALTH.md"
$reminderFile = Join-Path $WorkspaceRoot ([string]([char]0x798F) + [string]([char]0x6636) + [string]([char]0x5F85) + [string]([char]0x51B3) + [string]([char]0x7B56) + [string]([char]0x63D0) + [string]([char]0x9192) + ".md")
$reminderFileAscii = Join-Path $WorkspaceRoot "FUCHANG_PENDING_REMINDER.md"

# ── Assignment counts ──
$assignStatusFile = Join-Path (Join-Path $logsRoot "_assignments") "assignment_status.json"
$pendingAssignCount = 0
$dispatchCount = 0
if (Test-Path -LiteralPath $assignStatusFile) {
  try {
    $assignStatus = Get-Content -LiteralPath $assignStatusFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $pendingAssignCount = [int]$assignStatus.pending_assignments_count
    $dispatchCount = [int]$assignStatus.dispatch_files_count
  } catch {}
}

$hermesBridgeFile = Join-Path (Join-Path $logsRoot "_hermes_bridge") "hermes_bridge_status.json"
$hermesAvailable = $false
$hermesPendingAssignCount = 0
$hermesDispatchReadyCount = 0
$hermesInboxDispatchedCount = 0
$hermesNewDispatchCount = 0
$hermesDuplicateSuppressedCount = 0
$hermesGeneratedAt = ""
if (Test-Path -LiteralPath $hermesBridgeFile) {
  try {
    $hermesBridge = Get-Content -LiteralPath $hermesBridgeFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $hermesAvailable = [bool]$hermesBridge.hermes_available
    $hermesPendingAssignCount = [int]$hermesBridge.pending_assignment_count
    $hermesDispatchReadyCount = [int]$hermesBridge.dispatch_ready_count
    $hermesInboxDispatchedCount = [int]$hermesBridge.agent_inbox_dispatched_count
    $hermesNewDispatchCount = [int]$hermesBridge.new_dispatch_count
    $hermesDuplicateSuppressedCount = [int]$hermesBridge.duplicate_suppressed_count
    $hermesGeneratedAt = [string]$hermesBridge.generated_at
  } catch {}}

# ── Hermes launch policy state ──
$launchStateFile = Join-Path (Join-Path $logsRoot "_hermes_bridge") "launch_ledger_state.json"
$launchPolicyExists = $false
$launchPolicyEnabled = $false
$launchKillSwitch = $false
$launchBlockedCount = 0
$launchExecutedCount = 0
if (Test-Path -LiteralPath $launchStateFile) {
  try {
    $ls = Get-Content -LiteralPath $launchStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $launchPolicyExists = [bool]$ls.policy_exists
    $launchPolicyEnabled = [bool]$ls.policy_enabled
    $launchKillSwitch = [bool]$ls.kill_switch_active
    $launchBlockedCount = [int]$ls.total_launch_entries
  } catch {}
}
$ledgerFile = Join-Path (Join-Path $logsRoot "_hermes_bridge") "launch_ledger.jsonl"
if (Test-Path -LiteralPath $ledgerFile) {
  try { $launchExecutedCount = @(Get-Content -LiteralPath $ledgerFile -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_.Trim() }).Count } catch {}
}

$runnerLog = Join-Path $logsRoot "_workflow_monitor_runner.jsonl"

if (-not $ProjectName -or $ProjectName.Count -eq 0) {
  $ProjectName = Get-ChildItem -LiteralPath $WorkspaceRoot -Directory -ErrorAction SilentlyContinue |
    Where-Object {
      (Test-Path -LiteralPath (Join-Path $_.FullName "TASK_QUEUE.md")) -or
      (Test-Path -LiteralPath (Join-Path $_.FullName "VERSION_PLAN.md"))
    } |
    Select-Object -ExpandProperty Name
}

function Count-Files([string]$Path, [string]$Filter) {
  if (-not (Test-Path -LiteralPath $Path)) { return 0 }
  return @(Get-ChildItem -LiteralPath $Path -Filter $Filter -File -ErrorAction SilentlyContinue).Count
}

$inboxStateFile = Join-Path (Join-Path $logsRoot "_decision_inbox") "decision_package_state.json"
$pendingCount = 0
$inboxGenerated = ""
if (Test-Path -LiteralPath $inboxStateFile) {
  try {
    $inbox = Get-Content -LiteralPath $inboxStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $pendingCount = [int]$inbox.pending_count
    $inboxGenerated = [string]$inbox.generated_at
  } catch {}
}

$lastRunner = ""
if (Test-Path -LiteralPath $runnerLog) {
  $lastLine = Get-Content -LiteralPath $runnerLog -Encoding UTF8 -Tail 1
  if ($lastLine) {
    try { $lastRunner = [string](($lastLine | ConvertFrom-Json).ran_at) } catch {}
  }
}

$scheduledTask = [ordered]@{
  name = "FuchangWorkspaceReviewMonitor"
  state = "missing"
  last_run_time = ""
  last_task_result = ""
  next_run_time = ""
}
try {
  $task = Get-ScheduledTask -TaskName "FuchangWorkspaceReviewMonitor" -ErrorAction Stop
  $info = Get-ScheduledTaskInfo -TaskName "FuchangWorkspaceReviewMonitor" -ErrorAction Stop
  $scheduledTask.state = $task.State.ToString()
  $scheduledTask.last_run_time = [string]$info.LastRunTime
  $scheduledTask.last_task_result = [string]$info.LastTaskResult
  $scheduledTask.next_run_time = [string]$info.NextRunTime
} catch {}

$projectResults = @()
$totalLocks = 0
$totalSessions = 0
foreach ($project in $ProjectName) {
  $projectRoot = Join-Path $WorkspaceRoot $project
  $lockDir = Join-Path (Join-Path $WorkspaceRoot "_locks") $project
  $lockCount = Count-Files $lockDir "*.lock.json"
  $sessionCount = Count-Files $lockDir "*.session.json"
  $totalLocks += $lockCount
  $totalSessions += $sessionCount

  $version = ""
  $versionFile = Join-Path $projectRoot "VERSION"
  if (Test-Path -LiteralPath $versionFile) {
    $version = (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim()
  }

  $projectResults += [pscustomobject][ordered]@{
    project = $project
    root = $projectRoot
    version = $version
    has_task_queue = Test-Path -LiteralPath (Join-Path $projectRoot "TASK_QUEUE.md")
    has_version_plan = Test-Path -LiteralPath (Join-Path $projectRoot "VERSION_PLAN.md")
    has_version = Test-Path -LiteralPath $versionFile
    active_locks = $lockCount
    active_sessions = $sessionCount
  }
}

$status = "OK"
if ($pendingCount -gt 0) { $status = "NEEDS_DECISION" }
if ($totalLocks -gt 0) { $status = "BLOCKED_LOCKS" }
if ($scheduledTask.state -ne "Ready" -and $scheduledTask.state -ne "Running") { $status = "CHECK_TRIGGER" }

$result = [ordered]@{
  workspace_root = $WorkspaceRoot
  status = $status
  pending_decisions = $pendingCount
  inbox_state = $inboxStateFile
  inbox_generated_at = $inboxGenerated
  pending_inbox = Join-Path (Join-Path $logsRoot "_decision_inbox") "PENDING_DECISIONS.md"
  reminder_file = $reminderFile
  reminder_file_ascii = $reminderFileAscii
  health_json = $healthJson
  health_markdown = $healthMd
  scheduled_task = $scheduledTask
  last_runner_at = $lastRunner
  active_locks = $totalLocks
  assignment_pending_count = $pendingAssignCount
  assignment_dispatch_count = $dispatchCount
  hermes_bridge = [ordered]@{
    status_file = $hermesBridgeFile
    available = $hermesAvailable
    pending_assignment_count = $hermesPendingAssignCount
    dispatch_ready_count = $hermesDispatchReadyCount
    agent_inbox_dispatched_count = $hermesInboxDispatchedCount
    new_dispatch_count = $hermesNewDispatchCount
    duplicate_suppressed_count = $hermesDuplicateSuppressedCount
    generated_at = $hermesGeneratedAt
    launch_policy = [ordered]@{
      policy_exists = $launchPolicyExists
      policy_enabled = $launchPolicyEnabled
      kill_switch_active = $launchKillSwitch
      ledger_blocked_count = $launchBlockedCount
      ledger_executed_count = $launchExecutedCount
    }
  }
  active_sessions = $totalSessions
  projects = $projectResults
  generated_at = (Get-Date).ToString("o")
  dry_run = [bool]$DryRun
}

$lines = @()
$lines += "# Workflow Health"
$lines += ""
$lines += "Generated: " + $result.generated_at
$lines += "Status: " + $status
$lines += "Pending Decisions: " + $pendingCount
$lines += "Active Locks: " + $totalLocks
$lines += "Active Sessions: " + $totalSessions
$lines += "Hermes Bridge: available=" + $hermesAvailable + " pending=" + $hermesPendingAssignCount + " dispatch_ready=" + $hermesDispatchReadyCount + " inbox_dispatched=" + $hermesInboxDispatchedCount + " new_dispatch=" + $hermesNewDispatchCount + " duplicate_suppressed=" + $hermesDuplicateSuppressedCount
$lines += "Scheduled Task: " + $scheduledTask.name + " / " + $scheduledTask.state
$lines += "Last Runner: " + $lastRunner
$lines += "Decision Inbox: " + $result.pending_inbox
$lines += ""
$lines += "## Projects"
$lines += ""
$lines += "| Project | Version | Task Queue | Version Plan | Active Locks | Sessions |"
$lines += "|---|---|---|---|---|---|"
foreach ($p in $projectResults) {
  $lines += "| " + $p.project + " | " + $p.version + " | " + $p.has_task_queue + " | " + $p.has_version_plan + " | " + $p.active_locks + " | " + $p.active_sessions + " |"
}

$reminder = @()
$reminder += "# Fuchang Pending Decision Reminder"
$reminder += ""
$reminder += "Status: " + $status
$reminder += "Pending Decisions: " + $pendingCount
$reminder += "Decision Inbox: " + $result.pending_inbox
$reminder += "Health Report: " + $healthMd
$reminder += "Last Runner: " + $lastRunner
$reminder += "Generated: " + $result.generated_at
$reminder += ""
$reminder += "Rule: this reminder only reports status. It does not approve, edit source, or close tasks."

if (-not $DryRun) {
  New-Item -ItemType Directory -Force -Path $healthDir | Out-Null
  $utf8NoBom = New-Object System.Text.UTF8Encoding $false
  [System.IO.File]::WriteAllText($healthJson, ($result | ConvertTo-Json -Depth 12), $utf8NoBom)
  [System.IO.File]::WriteAllText($healthMd, ($lines -join [Environment]::NewLine), $utf8NoBom)
  [System.IO.File]::WriteAllText($reminderFile, ($reminder -join [Environment]::NewLine), $utf8NoBom)
  [System.IO.File]::WriteAllText($reminderFileAscii, ($reminder -join [Environment]::NewLine), $utf8NoBom)
}

$result | ConvertTo-Json -Depth 12

param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [string[]]$ProjectName = @(),
  [switch]$DryRun,
  [switch]$Dispatch,
  [switch]$Launch,
  [string]$ClaudeCommand = "",
  [string]$CodeWhaleCommand = ""
)

$ErrorActionPreference = "Stop"

# Paths
$logsRoot = Join-Path $WorkspaceRoot "_logs"
$assignStatusFile = Join-Path (Join-Path $logsRoot "_assignments") "assignment_status.json"
$bridgeRoot = Join-Path $logsRoot "_hermes_bridge"
$bridgeJson = Join-Path $bridgeRoot "hermes_bridge_status.json"
$bridgeMd = Join-Path $bridgeRoot "HERMES_BRIDGE_STATUS.md"
$policyFile = Join-Path (Join-Path $WorkspaceRoot "Agent工作区管家") "HERMES_LAUNCH_POLICY.json"
$killSwitchFile = Join-Path $WorkspaceRoot "HERMES_LAUNCH_DISABLED"
$launchLedger = Join-Path $bridgeRoot "launch_ledger.jsonl"
$launchState = Join-Path $bridgeRoot "launch_ledger_state.json"
$agentInboxRoot = Join-Path $logsRoot "_agent_inbox"
$dispatchLedger = Join-Path $bridgeRoot "dispatch_ledger.jsonl"
$dispatchState = Join-Path $bridgeRoot "dispatch_ledger_state.json"

New-Item -ItemType Directory -Force -Path $bridgeRoot | Out-Null

# Resolve agent executables from PATH or parameter. No hardcoded user paths.
if (-not $ClaudeCommand) {
  try { $ClaudeCommand = (Get-Command "claude" -ErrorAction Stop).Source } catch { $ClaudeCommand = "" }
}
if (-not $CodeWhaleCommand) {
  try { $CodeWhaleCommand = (Get-Command "codewhale" -ErrorAction Stop).Source } catch { $CodeWhaleCommand = "" }
}

function Resolve-AgentTarget($Assignee) {
  $text = if ($Assignee) { $Assignee.ToLowerInvariant() } else { "" }
  if ($text -match "afei|af|claude code|deepseek-chat") {
    return [pscustomobject]@{ agent_id="afei"; role="executor"; position="main-executor"; platform="Claude Code"; command=$claudeCommand; can_launch=(Test-Path $claudeCommand) }
  }
  if ($text -match "xiaofei|xf|codewhale|deepseek v4|reviewer") {
    return [pscustomobject]@{ agent_id="xiaofei"; role="reviewer"; position="code-reviewer"; platform="CodeWhale"; command=$codewhaleCommand; can_launch=(Test-Path $codewhaleCommand) }
  }
  return [pscustomobject]@{ agent_id="unknown"; role="unknown"; position="unknown"; platform="unknown"; command=""; can_launch=$false }
}

function New-DispatchKey($TaskId, $AgentId) { return "$AgentId@$TaskId" }
function Read-LedgerEvents($Path) {
  $entries = @()
  if (Test-Path $Path) {
    Get-Content $Path -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_.Trim() } | ForEach-Object {
      try { $entries += $_ | ConvertFrom-Json } catch {}
    }
  }
  return $entries
}

# Read dispatch ledger
$dispatchEvents = Read-LedgerEvents $dispatchLedger

# Read pending assignments
$pendingAssignments = @()
if (Test-Path $assignStatusFile) {
  try { $as = Get-Content $assignStatusFile -Raw -Encoding UTF8 | ConvertFrom-Json; $pendingAssignments = @($as.pending_assignments) } catch {}
}

# Build routes
$routes = @()
$agentInboxDispatchedCount = 0
$newDispatchCount = 0
$duplicateSuppressedCount = 0
foreach ($a in $pendingAssignments) {
  if ($ProjectName -and $ProjectName.Count -gt 0 -and ($ProjectName -notcontains $a.project)) { continue }
  $target = Resolve-AgentTarget $a.assignee
  $dispatchKey = New-DispatchKey $a.task_id $target.agent_id
  $existing = $dispatchEvents | Where-Object { $_.dispatch_key -eq $dispatchKey }
  $isDuplicate = ($existing.Count -gt 0)
  if ($isDuplicate) { $duplicateSuppressedCount++ }

  $note = "report_only"
  if ($Dispatch -and -not $isDuplicate) {
    $note = "dispatch_ready"
    $inboxDir = Join-Path $agentInboxRoot $target.agent_id
    New-Item -ItemType Directory -Force -Path $inboxDir | Out-Null
    $inboxFile = Join-Path $inboxDir "$($a.task_id).json"
    if (-not (Test-Path $inboxFile)) {
      $inboxContent = [ordered]@{ task_id=$a.task_id; project=$a.project; assignee=$a.assignee; dispatched_at=(Get-Date).ToString("o") }
      $inboxContent | ConvertTo-Json -Depth 4 | Set-Content $inboxFile -Encoding UTF8
      $agentInboxDispatchedCount++
      if ($Dispatch) { $newDispatchCount++ }
      if (-not $DryRun) {
        $de = [ordered]@{ dispatch_key=$dispatchKey; task_id=$a.task_id; agent_id=$target.agent_id; dispatched_at=(Get-Date).ToString("o") }
        Add-Content $dispatchLedger -Encoding UTF8 -Value ($de | ConvertTo-Json -Compress)
      }
    }
  }

  $routes += [pscustomobject]@{
    task_id = $a.task_id; project = $a.project; assignment_status = $a.status
    assignee = $a.assignee; target_agent_id = $target.agent_id; target_role = $target.role
    target_position = $target.position; target_platform = $target.platform
    can_launch = $target.can_launch; dispatch_action = $note; duplicate_suppressed = $isDuplicate
  }
}

# Launch policy
$policy = $null; $policyEnabled = $false
if (Test-Path $policyFile) { try { $policy = Get-Content $policyFile -Raw -Encoding UTF8 | ConvertFrom-Json; $policyEnabled = [bool]$policy.enabled } catch {} }
$killSwitchActive = Test-Path $killSwitchFile

$launchEntries = Read-LedgerEvents $launchLedger

$launchAttempted = $false; $launchExecuted = $false; $launchBlocked = $true; $blockedReasons = @()
if ($Launch) {
  $launchAttempted = $true
  if (-not $policy) { $blockedReasons += "launch_blocked_policy_missing" }
  elseif (-not $policyEnabled) { $blockedReasons += "launch_blocked_policy_disabled" }
  elseif ($killSwitchActive) { $blockedReasons += "launch_blocked_kill_switch" }
  else {
    $coolDown = if ($policy.cooldown_seconds) { [int]$policy.cooldown_seconds } else { 300 }
    $maxLaunches = if ($policy.max_launches_per_task) { [int]$policy.max_launches_per_task } else { 1 }
    $now = Get-Date
    $launchBlocked = $false
    foreach ($route in $routes) {
      $recentLaunches = @($launchEntries | Where-Object { $_.task_id -eq $route.task_id })
      if ($recentLaunches.Count -ge $maxLaunches) { $blockedReasons += "launch_blocked_$($route.task_id)_max_reached"; $launchBlocked = $true; continue }
      $lastL = $launchEntries | Select-Object -Last 1
      if ($lastL -and $lastL.launched_at) { $t=$null; if ([DateTime]::TryParse($lastL.launched_at,[ref]$t)) { $elapsed=[int]((Get-Date)-$t).TotalSeconds; if ($elapsed -lt $coolDown) { $blockedReasons += "launch_blocked_cooldown"; $launchBlocked=$true } } }
      if (-not $launchBlocked -and $route.can_launch -and -not $DryRun) {
        $entry = [ordered]@{ launched_at=(Get-Date).ToString("o"); task_id=$route.task_id; agent_id=$route.target_agent_id }
        Add-Content $launchLedger -Encoding UTF8 -Value ($entry | ConvertTo-Json -Compress)
        $launchExecuted = $true
      }
    }
    if (-not $launchBlocked -and $routes.Count -eq 0) { $blockedReasons += "launch_blocked_no_routes" }
    $launchBlocked = ($blockedReasons.Count -gt 0)
  }
}

# Write ledger state
if (-not $DryRun) {
  $ls = [ordered]@{ generated_at=(Get-Date).ToString("o"); policy_exists=($policy -ne $null); policy_enabled=$policyEnabled; kill_switch_active=$killSwitchActive; total_launch_entries=$launchEntries.Count; blocked_reasons=$blockedReasons }
  $ls | ConvertTo-Json -Depth 6 | Set-Content $launchState -Encoding UTF8
  $ds = [ordered]@{ generated_at=(Get-Date).ToString("o"); total_dispatch_events=$dispatchEvents.Count; agent_inbox_dispatched=$agentInboxDispatchedCount; duplicate_suppressed=$duplicateSuppressedCount }
  $ds | ConvertTo-Json -Depth 6 | Set-Content $dispatchState -Encoding UTF8
}

# Result
$hermesAvailable = (Test-Path $claudeCommand) -or (Test-Path $codewhaleCommand)
$bridgeMode = if ($Dispatch) { "dispatch_gated" } else { "report_only" }
$dispatchReadyCount = @($routes | Where-Object { $_.can_launch -and $_.target_agent_id -ne "unknown" }).Count
$launchBlockedBool = ($blockedReasons.Count -gt 0)

$result = [ordered]@{
  generated_at = (Get-Date).ToString("o")
  workspace_root = $WorkspaceRoot
  hermes_available = $hermesAvailable
  bridge_mode = $bridgeMode
  dry_run = [bool]$DryRun
  pending_assignment_count = $routes.Count
  dispatch_ready_count = $dispatchReadyCount
  agent_inbox_dispatched_count = $agentInboxDispatchedCount
  new_dispatch_count = $newDispatchCount
  duplicate_suppressed_count = $duplicateSuppressedCount
  routes = $routes
  launch_attempted = $launchAttempted
  launch_executed = $launchExecuted
  launch_blocked = $launchBlockedBool
  launch_blocked_reason = $blockedReasons
}

# Markdown status
$lines = @()
$lines += "# Hermes Bridge Status"
$lines += ""
$lines += "Generated: $($result.generated_at)"
$lines += "Workspace: $WorkspaceRoot"
$lines += "Bridge Mode: $($result.bridge_mode)"
$lines += "Pending Assignments: $($result.pending_assignment_count)"
$lines += "Dispatch Ready: $($result.dispatch_ready_count)"
$lines += "Agent Inbox Dispatched: $agentInboxDispatchedCount"
$lines += "New Dispatch: $newDispatchCount"
$lines += "Duplicate Suppressed: $duplicateSuppressedCount"
$lines += "Launch Attempted: $launchAttempted"
$lines += "Launch Executed: $launchExecuted"
$lines += "Launch Blocked: $($blockedReasons.Count -gt 0)"
$lines += "Launch Blocked Reasons: $($blockedReasons -join '; ')"
$lines += ""
$lines += "## Routes"
$lines += ""
$lines += "| Task | Project | Target | Role | Action |"
$lines += "|---|---|---|---|---|"
foreach ($r in $routes) {
  $lines += "| $($r.task_id) | $($r.project) | $($r.target_agent_id) | $($r.target_role) | $($r.dispatch_action) |"
}
$lines += ""
$lines += "Rule: Hermes bridge reports and routes. It does not approve, edit, close, or override user decisions."

if (-not $DryRun) {
  $utf8NoBom = New-Object System.Text.UTF8Encoding $false
  [System.IO.File]::WriteAllText($bridgeJson, ($result | ConvertTo-Json -Depth 10), $utf8NoBom)
  [System.IO.File]::WriteAllText($bridgeMd, ($lines -join [Environment]::NewLine), $utf8NoBom)
}

$result | ConvertTo-Json -Depth 10

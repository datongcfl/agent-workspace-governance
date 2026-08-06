param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [string[]]$ProjectName = @(),
  [int]$MaxPackages = 30,
  [switch]$DryRun,
  [switch]$Json
)

$ErrorActionPreference = "Stop"

$logsRoot = Join-Path $WorkspaceRoot "_logs"
$inboxDir = Join-Path $logsRoot "_decision_inbox"
$inboxFile = Join-Path $inboxDir "PENDING_DECISIONS.md"
$stateFile = Join-Path $inboxDir "decision_inbox.json"
New-Item -ItemType Directory -Force -Path $inboxDir | Out-Null

if (-not $ProjectName -or $ProjectName.Count -eq 0) {
  $ProjectName = Get-ChildItem -LiteralPath $WorkspaceRoot -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path -LiteralPath (Join-Path (Join-Path $logsRoot $_.Name) "decision_packages") } |
    Select-Object -ExpandProperty Name
}

function Read-Field([string]$Text, [string]$Name) {
  $pattern = "(?m)^" + [regex]::Escape($Name) + ":\s*(.+?)\s*$"
  $match = [regex]::Match($Text, $pattern)
  if ($match.Success) {
    return $match.Groups[1].Value.Trim()
  }
  $tablePattern = "(?m)^\|\s*" + [regex]::Escape($Name) + "\s*\|\s*(.+?)\s*\|"
  $tableMatch = [regex]::Match($Text, $tablePattern)
  if ($tableMatch.Success) {
    return $tableMatch.Groups[1].Value.Trim()
  }
  return ""
}

function Get-DecisionStatus([string]$Text) {
  if ($Text -match "^\s*#\s+SUPERSEDED BY") { return "SUPERSEDED" }
  if ($Text -notmatch "(?m)^## Review:" -and $Text -match "No review files found") { return "NO REVIEW" }
  $conclusion = Read-Field $Text "Conclusion"
  if (-not $conclusion) { $conclusion = Read-Field $Text "结论" }
  if (-not $conclusion) { $conclusion = Read-Field $Text "Verdict" }
  if ($conclusion -match "^\s*APPROVE\b") { return "APPROVE" }
  if ($conclusion -match "^\s*REQUEST\s+CHANGES\b") { return "REQUEST CHANGES" }
  if ($Text -match "结论：\s*APPROVE") { return "APPROVE" }
  if ($Text -match "结论：\s*REQUEST CHANGES") { return "REQUEST CHANGES" }
  if ($Text -match "(?m)^\s*#{1,6}\s*Verdict:\s*APPROVE\b") { return "APPROVE" }
  if ($Text -match "(?m)^\s*#{1,6}\s*Verdict:\s*REQUEST\s+CHANGES\b") { return "REQUEST CHANGES" }
  return "PENDING REVIEW"
}

function Get-ConfirmedDecisionActions([string]$LogsRoot, [string]$Project) {
  $actionLog = Join-Path (Join-Path (Join-Path $LogsRoot $Project) "decision_actions") "decision_actions.jsonl"
  $actions = @{}
  if (-not (Test-Path -LiteralPath $actionLog)) { return $actions }

  foreach ($line in (Get-Content -LiteralPath $actionLog -Encoding UTF8 -ErrorAction SilentlyContinue)) {
    if (-not $line.Trim()) { continue }
    try {
      $event = $line | ConvertFrom-Json
      if (-not $event.confirmed_by_user) { continue }
      if (-not $event.task) { continue }
      $actions[[string]$event.task] = $event
    } catch {}
  }
  return $actions
}

$items = @()
foreach ($project in $ProjectName) {
  $decisionDir = Join-Path (Join-Path $logsRoot $project) "decision_packages"
  if (-not (Test-Path -LiteralPath $decisionDir)) { continue }
  $confirmedActions = Get-ConfirmedDecisionActions $logsRoot $project
  $packages = Get-ChildItem -LiteralPath $decisionDir -File -Filter "*.md" -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First $MaxPackages

  foreach ($package in $packages) {
    $text = Get-Content -LiteralPath $package.FullName -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if ($null -eq $text) { $text = "" }
    $task = Read-Field $text "Task"
    $version = Read-Field $text "Current Version"
    $status = Get-DecisionStatus $text
    $needsUser = $true
    if ($status -eq "NO REVIEW" -or $status -eq "SUPERSEDED") { $needsUser = $false }
    $confirmedDecision = $null
    if ($task -and $confirmedActions.ContainsKey($task)) {
      $confirmedDecision = $confirmedActions[$task]
      $status = "DECIDED: " + ([string]$confirmedDecision.action).ToUpperInvariant()
      $needsUser = $false
    }

    $items += [pscustomobject][ordered]@{
      project = $project
      task = $task
      status = $status
      current_version = $version
      needs_user_decision = $needsUser
      package = $package.FullName
      updated_at = $package.LastWriteTime.ToString("o")
      size = $package.Length
      decision_action = if ($confirmedDecision) { $confirmedDecision.action } else { "" }
      decision_applied_at = if ($confirmedDecision) { $confirmedDecision.applied_at } else { "" }
    }
  }
}

$latestByTask = @{}
foreach ($item in ($items | Sort-Object updated_at -Descending)) {
  $taskKey = $item.project + "|" + $item.task
  if (-not $item.task) {
    $taskKey = $item.project + "|" + $item.package
  }
  if (-not $latestByTask.ContainsKey($taskKey)) {
    $latestByTask[$taskKey] = $item
  }
}

$latestItems = @($latestByTask.Values | Sort-Object updated_at -Descending)
$pending = @($latestItems | Where-Object { $_.needs_user_decision } | Sort-Object updated_at -Descending)
$allSorted = @($latestItems | Sort-Object updated_at -Descending)

$lines = @()
$lines += "# Pending Decisions"
$lines += ""
$lines += "Generated: " + (Get-Date).ToString("o")
$lines += "Workspace: " + $WorkspaceRoot
$lines += ""
$lines += "This inbox is generated automatically from decision packages. It does not approve reviews, reject reviews, edit source files, close tasks, or upgrade versions."
$lines += ""
$lines += "## Needs User Decision"
$lines += ""
if ($pending.Count -eq 0) {
  $lines += "No pending decision packages found."
} else {
  $lines += "| Project | Task | Status | Version | Package | Updated |"
  $lines += "|---|---|---|---|---|---|"
  foreach ($item in $pending) {
    $lines += "| " + $item.project + " | " + $item.task + " | " + $item.status + " | " + $item.current_version + " | " + $item.package + " | " + $item.updated_at + " |"
  }
}
$lines += ""
$lines += "## Recent Packages"
$lines += ""
if ($allSorted.Count -eq 0) {
  $lines += "No decision packages found."
} else {
  $lines += "| Project | Task | Status | User Decision Needed | Package |"
  $lines += "|---|---|---|---|---|"
  foreach ($item in $allSorted) {
    $lines += "| " + $item.project + " | " + $item.task + " | " + $item.status + " | " + $item.needs_user_decision + " | " + $item.package + " |"
  }
}
$lines += ""
$lines += "## Decision Rule"
$lines += ""
$lines += "User confirmation is required before adopting reviewer suggestions, editing source files, closing tasks, or upgrading versions."

$result = [ordered]@{
  workspace_root = $WorkspaceRoot
  inbox = $inboxFile
  state = $stateFile
  project_count = $ProjectName.Count
  package_count = $items.Count
  latest_package_count = $latestItems.Count
  pending_count = $pending.Count
  dry_run = [bool]$DryRun
  generated_at = (Get-Date).ToString("o")
  pending = $pending
}

if (-not $DryRun) {
  $utf8NoBom = New-Object System.Text.UTF8Encoding $false
  [System.IO.File]::WriteAllText($inboxFile, ($lines -join [Environment]::NewLine), $utf8NoBom)
  [System.IO.File]::WriteAllText($stateFile, ($result | ConvertTo-Json -Depth 12), $utf8NoBom)
}

if ($Json) {
  $result | ConvertTo-Json -Depth 12
  exit 0
}
$result | ConvertTo-Json -Depth 12

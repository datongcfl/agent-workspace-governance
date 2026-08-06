param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [Parameter(Mandatory=$true)][string]$TaskId,
  [Parameter(Mandatory=$true)]
  [ValidateSet("approve","request_changes","defer","close_done","supersede")]
  [string]$Action,
  [string]$Reason = "",
  [string]$DecisionPackage = "",
  [string]$TargetVersion = "",
  [switch]$ConfirmedByUser,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$projectRoot = Join-Path $WorkspaceRoot $ProjectName
$taskQueue = Join-Path $projectRoot "TASK_QUEUE.md"
$operationsLog = Join-Path $projectRoot "OPERATIONS_LOG.md"
$versionFile = Join-Path $projectRoot "VERSION"
$decisionLogDir = Join-Path (Join-Path (Join-Path $WorkspaceRoot "_logs") $ProjectName) "decision_actions"
$inboxScript = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "workflow_decision_inbox.ps1"

if (-not (Test-Path -LiteralPath $projectRoot)) { throw "Project not found: $projectRoot" }
if (-not (Test-Path -LiteralPath $taskQueue)) { throw "TASK_QUEUE.md not found: $taskQueue" }
if (-not $DryRun -and -not $ConfirmedByUser) {
  throw "Real decision apply requires -ConfirmedByUser. Use -DryRun to preview."
}

function New-Status([string]$ActionName) {
  if ($ActionName -eq "approve") { return "approved" }
  if ($ActionName -eq "request_changes") { return "changes_requested" }
  if ($ActionName -eq "defer") { return "deferred" }
  if ($ActionName -eq "close_done") { return "done" }
  if ($ActionName -eq "supersede") { return "superseded" }
  return $ActionName
}

function Update-TaskStatus([string]$Text, [string]$Task, [string]$NewStatus) {
  $lines = $Text -split "`r?`n"
  $inside = $false
  $found = $false
  $updated = $false
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($line in $lines) {
    if ($line -match "^##\s+") {
      if ($line -match ("^##\s+" + [regex]::Escape($Task) + "(\s|/|$)")) {
        $inside = $true
        $found = $true
      } else {
        $inside = $false
      }
    }
    if ($inside -and -not $updated -and $line -match "^(\s*-\s*)?Status:\s*") {
      $prefix = if ($matches[1]) { $matches[1] } else { "" }
      $out.Add($prefix + "Status: " + $NewStatus)
      $updated = $true
    } else {
      $out.Add($line)
    }
  }
  if (-not $found) { throw "Task not found in TASK_QUEUE.md: $Task" }
  if (-not $updated) { throw "Task status line not found for: $Task" }
  return ($out -join [Environment]::NewLine)
}

$newStatus = New-Status $Action
$mutex = $null
$hasMutex = $false

try {
  if (-not $DryRun) {
    $safeProject = ($ProjectName -replace '[^A-Za-z0-9_-]+', '_')
    $mutexName = "Global\FuchangDecisionApply_" + $safeProject
    $mutex = New-Object System.Threading.Mutex($false, $mutexName)
    $hasMutex = $mutex.WaitOne(30000)
    if (-not $hasMutex) { throw "Timed out waiting for project decision apply mutex: $mutexName" }
  }

  $currentVersion = ""
  if (Test-Path -LiteralPath $versionFile) {
    $currentVersion = (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim()
  }

  $taskText = Get-Content -LiteralPath $taskQueue -Raw -Encoding UTF8
  $updatedTaskText = Update-TaskStatus $taskText $TaskId $newStatus

  $event = [ordered]@{
    event = "decision_apply"
    workspace_root = $WorkspaceRoot
    project = $ProjectName
    task = $TaskId
    action = $Action
    new_status = $newStatus
    reason = $Reason
    decision_package = $DecisionPackage
    current_version = $currentVersion
    target_version = $TargetVersion
    confirmed_by_user = [bool]$ConfirmedByUser
    dry_run = [bool]$DryRun
    applied_at = (Get-Date).ToString("o")
  }

  if (-not $DryRun) {
    New-Item -ItemType Directory -Force -Path $decisionLogDir | Out-Null
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($taskQueue, $updatedTaskText, $utf8NoBom)
    Add-Content -LiteralPath (Join-Path $decisionLogDir "decision_actions.jsonl") -Encoding UTF8 -Value (($event | ConvertTo-Json -Depth 10 -Compress))
    $opLines = @()
    $opLines += ""
    $opLines += "# " + (Get-Date -Format "yyyy-MM-dd") + " Decision " + $Action + " " + $TaskId
    $opLines += ""
    $opLines += "- Project: " + $ProjectName
    $opLines += "- Task: " + $TaskId
    $opLines += "- New Status: " + $newStatus
    $opLines += "- Reason: " + $Reason
    if ($DecisionPackage) { $opLines += "- Decision Package: " + $DecisionPackage }
    if ($TargetVersion) { $opLines += "- Target Version: " + $TargetVersion }
    $opLines += "- Confirmed By User: true"
    Add-Content -LiteralPath $operationsLog -Encoding UTF8 -Value ($opLines -join [Environment]::NewLine)

    if (Test-Path -LiteralPath $inboxScript) {
      & $inboxScript -WorkspaceRoot $WorkspaceRoot | Out-Null
    }
  }

  $event | ConvertTo-Json -Depth 10
} finally {
  if ($hasMutex -and $mutex) { $mutex.ReleaseMutex() | Out-Null }
  if ($mutex) { $mutex.Dispose() }
}

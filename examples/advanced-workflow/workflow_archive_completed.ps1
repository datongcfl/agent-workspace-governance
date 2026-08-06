param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [string[]]$Statuses = @("done","deferred","superseded"),
  [switch]$ConfirmedByUser,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$projectRoot = Join-Path $WorkspaceRoot $ProjectName
$taskQueue = Join-Path $projectRoot "TASK_QUEUE.md"
$taskArchive = Join-Path $projectRoot "TASK_ARCHIVE.md"
$operationsLog = Join-Path $projectRoot "OPERATIONS_LOG.md"
$decisionStateDir = Join-Path (Join-Path $WorkspaceRoot "_logs") "_decision_inbox"
$decisionStateFile = Join-Path $decisionStateDir "decision_package_state.json"
$inboxScript = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "workflow_decision_inbox.ps1"

if (-not (Test-Path -LiteralPath $taskQueue)) { throw "TASK_QUEUE.md not found: $taskQueue" }
if (-not $DryRun -and -not $ConfirmedByUser) {
  throw "Real archive requires -ConfirmedByUser. Use -DryRun to preview."
}

function Parse-Tasks([string]$Text) {
  $lines = $Text -split "`r?`n"
  $intro = New-Object System.Collections.Generic.List[string]
  $tasks = New-Object System.Collections.Generic.List[object]
  $current = $null

  foreach ($line in $lines) {
    if ($line -match "^##\s+(.+?)\s*$") {
      if ($current) { $tasks.Add($current) }
      $current = [ordered]@{
        id = $matches[1].Trim()
        lines = New-Object System.Collections.Generic.List[string]
        status = ""
      }
      $current.lines.Add($line)
      continue
    }
    if ($current) {
      $current.lines.Add($line)
      if (-not $current.status -and $line -match "^(\s*-\s*)?Status:\s*(.+?)\s*$") {
        $current.status = $matches[2].Trim()
      }
    } else {
      $intro.Add($line)
    }
  }
  if ($current) { $tasks.Add($current) }
  return [ordered]@{ intro = $intro; tasks = $tasks }
}

$raw = Get-Content -LiteralPath $taskQueue -Raw -Encoding UTF8
$parsed = Parse-Tasks $raw
$toArchive = @()
$toKeep = @()
foreach ($task in $parsed.tasks) {
  if ($Statuses -contains $task.status) {
    $toArchive += $task
  } else {
    $toKeep += $task
  }
}

$event = [ordered]@{
  event = "archive_completed"
  workspace_root = $WorkspaceRoot
  project = $ProjectName
  statuses = $Statuses
  archive_count = $toArchive.Count
  keep_count = $toKeep.Count
  dry_run = [bool]$DryRun
  confirmed_by_user = [bool]$ConfirmedByUser
  ran_at = (Get-Date).ToString("o")
  archived_tasks = @($toArchive | ForEach-Object { [ordered]@{ id = $_.id; status = $_.status } })
}

if (-not $DryRun) {
  $utf8NoBom = New-Object System.Text.UTF8Encoding $false
  $queueLines = New-Object System.Collections.Generic.List[string]
  foreach ($line in $parsed.intro) { $queueLines.Add($line) }
  foreach ($task in $toKeep) {
    if ($queueLines.Count -gt 0 -and $queueLines[$queueLines.Count - 1] -ne "") { $queueLines.Add("") }
    foreach ($line in $task.lines) { $queueLines.Add($line) }
  }
  [System.IO.File]::WriteAllText($taskQueue, ($queueLines -join [Environment]::NewLine), $utf8NoBom)

  $archiveLines = New-Object System.Collections.Generic.List[string]
  if (Test-Path -LiteralPath $taskArchive) {
    $existing = Get-Content -LiteralPath $taskArchive -Raw -Encoding UTF8
    if ($existing.Trim()) {
      foreach ($line in ($existing -split "`r?`n")) { $archiveLines.Add($line) }
    }
  } else {
    $archiveLines.Add("# " + $ProjectName + " TASK_ARCHIVE")
  }
  $archiveLines.Add("")
  $archiveLines.Add("## Archive Batch " + (Get-Date -Format "yyyyMMdd-HHmmss"))
  $archiveLines.Add("")
  foreach ($task in $toArchive) {
    $archiveLines.Add("<!-- archived_at: " + (Get-Date).ToString("o") + " -->")
    foreach ($line in $task.lines) { $archiveLines.Add($line) }
    $archiveLines.Add("")
  }
  [System.IO.File]::WriteAllText($taskArchive, ($archiveLines -join [Environment]::NewLine), $utf8NoBom)

  New-Item -ItemType Directory -Force -Path $decisionStateDir | Out-Null
  $state = [ordered]@{
    project = $ProjectName
    updated_at = (Get-Date).ToString("o")
    archived_tasks = $event.archived_tasks
  }
  [System.IO.File]::WriteAllText($decisionStateFile, ($state | ConvertTo-Json -Depth 10), $utf8NoBom)

  $logLines = @()
  $logLines += ""
  $logLines += "# " + (Get-Date -Format "yyyy-MM-dd") + " Archive Completed Tasks"
  $logLines += ""
  $logLines += "- Project: " + $ProjectName
  $logLines += "- Archived Count: " + $toArchive.Count
  $logLines += "- Statuses: " + ($Statuses -join ", ")
  $logLines += "- Archive: " + $taskArchive
  $logLines += "- Decision State: " + $decisionStateFile
  Add-Content -LiteralPath $operationsLog -Encoding UTF8 -Value ($logLines -join [Environment]::NewLine)

  if (Test-Path -LiteralPath $inboxScript) {
    & $inboxScript -WorkspaceRoot $WorkspaceRoot | Out-Null
  }
}

$event | ConvertTo-Json -Depth 12

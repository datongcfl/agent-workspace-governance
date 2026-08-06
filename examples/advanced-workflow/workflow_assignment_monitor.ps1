param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [string[]]$ProjectName = @(),
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$logsRoot = Join-Path $WorkspaceRoot "_logs"
$assignRoot = Join-Path $logsRoot "_assignments"
$pendingFile = Join-Path $WorkspaceRoot "PENDING_ASSIGNMENTS.md"

$results = @()

if (-not $ProjectName -or $ProjectName.Count -eq 0) {
  $ProjectName = Get-ChildItem -LiteralPath $WorkspaceRoot -Directory -ErrorAction SilentlyContinue |
    Where-Object {
      (Test-Path -LiteralPath (Join-Path $_.FullName "TASK_QUEUE.md")) -or
      (Test-Path -LiteralPath (Join-Path $_.FullName "VERSION_PLAN.md"))
    } |
    Select-Object -ExpandProperty Name
}

# ── Parse PENDING_ASSIGNMENTS.md ──
$pendingAssignments = @()
if (Test-Path -LiteralPath $pendingFile) {
  $content = Get-Content -LiteralPath $pendingFile -Raw -Encoding UTF8
  $lines = $content -split "`n"
  $current = $null
  foreach ($line in $lines) {
    if ($line -match "^##\s+\d+\.\s+(.+?)\s*/\s*(AWG-\S+|MEM-\S+)") {
      if ($current) { $pendingAssignments += $current }
      $current = [pscustomobject]@{
        source = "PENDING_ASSIGNMENTS.md"
        project = $matches[1]
        task_id = $matches[2]
        assignee = ""
        status = "pending"
        dispatch_file = ""
      }
    }
    elseif ($line -match "Assignee:\s*(.+)") {
      if ($current) { $current.assignee = $matches[1].Trim() }
    }
    elseif ($line -match "Status:\s*(.+)") {
      if ($current) { $current.status = $matches[1].Trim() }
    }
    elseif ($line -match "Assignment File:\s*(.+)") {
      if ($current) { $current.dispatch_file = $matches[1].Trim() }
    }
  }
  if ($current) { $pendingAssignments += $current }
}

# ── Scan project assignment directories ──
$dispatchAssignments = @()
$projectsWithDir = Get-ChildItem -LiteralPath $logsRoot -Directory -ErrorAction SilentlyContinue |
  Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "assignments") }
foreach ($projDir in $projectsWithDir) {
  $projName = $projDir.Name
  $assignDir = Join-Path $projDir.FullName "assignments"
  $files = Get-ChildItem -LiteralPath $assignDir -File -ErrorAction SilentlyContinue
  foreach ($file in $files) {
    $content = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    $taskIdFromName = ""
    if ($file.BaseName -match '(AWG-\d{6,10}-\d{3,10}|MEM-\d{6,10}-\d{3,10})') {
      $taskIdFromName = $matches[1]
    }
    $dispatchAssignments += [pscustomobject]@{
      source = "dispatch_file"
      project = $projName
      task_id = $taskIdFromName
      file_path = $file.FullName
      file_size = $file.Length
      last_modified = $file.LastWriteTime.ToString("o")
      content_length = if ($content) { $content.Length } else { 0 }
    }
  }
}

# ── Build status ──
$status = [pscustomobject]@{
  generated_at = (Get-Date).ToString("o")
  workspace = $WorkspaceRoot
  pending_assignments_count = $pendingAssignments.Count
  pending_assignments = $pendingAssignments
  dispatch_files_count = $dispatchAssignments.Count
  dispatch_files = $dispatchAssignments
  stale_dispatch_files = @($dispatchAssignments | Where-Object { $_.file_size -le 1 })
  healthy = ($pendingAssignments.Count -gt 0) -or ($dispatchAssignments.Count -gt 0)
}

$statusMd = @"
# Assignment Status

Generated: $($status.generated_at)
Workspace: $WorkspaceRoot

## Summary

- Pending Assignments: $($status.pending_assignments_count)
- Dispatch Files: $($status.dispatch_files_count)
- Stale/Empty Dispatch Files: $($status.stale_dispatch_files.Count)

## Pending Assignments

"@

foreach ($a in $pendingAssignments) {
  $statusMd += @"

### $($a.task_id) ($($a.project))

- Assignee: $($a.assignee)
- Status: $($a.status)
- Source: $($a.source)
"@
}

$statusMd += @"

## Dispatch Files

"@

foreach ($d in $dispatchAssignments) {
  $statusMd += @"

### $($d.file_path)
- Project: $($d.project)
- Size: $($d.file_size) bytes
- Last Modified: $($d.last_modified)
- Content Length: $($d.content_length)
"@
}

if ($DryRun) {
  $status | ConvertTo-Json -Depth 6
  Write-Output "---"
  Write-Output $statusMd
  exit 0
}

# ── Write output ──
New-Item -ItemType Directory -Force -Path $assignRoot | Out-Null
$statusJsonPath = Join-Path $assignRoot "assignment_status.json"
$statusMdPath = Join-Path $assignRoot "ASSIGNMENT_STATUS.md"

$status | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $statusJsonPath -Encoding UTF8
Set-Content -LiteralPath $statusMdPath -Encoding UTF8 -Value $statusMd

Write-Output "assignment_status: $statusJsonPath"
Write-Output "assignment_status_md: $statusMdPath"
Write-Output "pending: $($status.pending_assignments_count)"
Write-Output "dispatch_files: $($status.dispatch_files_count)"

param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [Parameter(Mandatory=$true)][string]$TaskId,
  [string]$OutFile = '',
  [switch]$Json
)

$ErrorActionPreference = 'Stop'

$projectRoot = Join-Path $WorkspaceRoot $ProjectName
$taskQueue = Join-Path $projectRoot 'TASK_QUEUE.md'
$versionPlan = Join-Path $projectRoot 'VERSION_PLAN.md'
$versionFile = Join-Path $projectRoot 'VERSION'
$versionRecords = Join-Path $projectRoot 'VERSION_RECORDS'
$logRoot = Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName
$bundleDir = Join-Path $logRoot 'review_bundles'
$watchDir = Join-Path $logRoot 'watch_notes'
$entryPacketDir = Join-Path $logRoot 'entry_packets'
New-Item -ItemType Directory -Force -Path $bundleDir | Out-Null

if (-not $OutFile) {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $safeTask = $TaskId -replace '[^A-Za-z0-9_-]+','-'
  $OutFile = Join-Path $bundleDir "$stamp-$safeTask-review-bundle.md"
}

function Read-Text([string]$Path) {
  if (Test-Path -LiteralPath $Path) { return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 }
  return ''
}

function Read-Limited([string]$Path, [int]$Limit = 5000) {
  $text = Read-Text $Path
  if ($text.Length -gt $Limit) { return $text.Substring(0, $Limit) + "`n...[truncated]" }
  return $text
}

function Get-TaskBlock([string]$Path, [string]$Task) {
  if (-not (Test-Path -LiteralPath $Path)) { return '' }
  $lines = Get-Content -LiteralPath $Path -Encoding UTF8
  $inside = $false
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($line in $lines) {
    if ($line -match '^##\s+') {
      if ($line -match ('^##\s+' + [regex]::Escape($Task) + '\s*$')) {
        $inside = $true
      } elseif ($inside) {
        break
      }
    }
    if ($inside) { $out.Add($line) }
  }
  return ($out -join [Environment]::NewLine)
}

function Get-Field([string]$Text, [string]$Name) {
  $match = [regex]::Match($Text, '(?m)^' + [regex]::Escape($Name) + ':\s*(.+?)\s*$')
  if ($match.Success) { return $match.Groups[1].Value.Trim() }
  return ''
}

$version = (Read-Text $versionFile).Trim()
$taskBlock = Get-TaskBlock $taskQueue $TaskId
$targetVersion = Get-Field $taskBlock 'Target Version'
$status = Get-Field $taskBlock 'Status'
$assignedAgent = Get-Field $taskBlock 'Assigned Agent'
$versionRecord = ''
if ($targetVersion -and (Test-Path -LiteralPath $versionRecords)) {
  $record = Get-ChildItem -LiteralPath $versionRecords -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like "V$targetVersion*" } |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1
  if ($record) { $versionRecord = $record.FullName }
}

$watchFiles = @()
if (Test-Path -LiteralPath $watchDir) {
  $watchFiles = @(Get-ChildItem -LiteralPath $watchDir -File -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 5)
}

$packetFiles = @()
if (Test-Path -LiteralPath $entryPacketDir) {
  $packetFiles = @(Get-ChildItem -LiteralPath $entryPacketDir -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like '*entry-packet.md' } |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 6)
}

$artifactLines = New-Object System.Collections.Generic.List[string]
foreach ($path in @($taskQueue, $versionPlan, $versionFile, $versionRecord)) {
  if ($path -and (Test-Path -LiteralPath $path)) {
    $item = Get-Item -LiteralPath $path
    $artifactLines.Add("| $($item.Name) | $($item.FullName) | $($item.Length) | $($item.LastWriteTime.ToString('o')) |")
  }
}
foreach ($item in $watchFiles) {
  $artifactLines.Add("| watch_note | $($item.FullName) | $($item.Length) | $($item.LastWriteTime.ToString('o')) |")
}
foreach ($item in $packetFiles) {
  $artifactLines.Add("| entry_packet | $($item.FullName) | $($item.Length) | $($item.LastWriteTime.ToString('o')) |")
}

$latestWatchPreview = ''
if ($watchFiles.Count -gt 0) {
  $latestWatchPreview = Read-Limited $watchFiles[0].FullName 3500
}
if (-not $latestWatchPreview) {
  $latestWatchPreview = 'No watch_notes found.'
}

$versionRecordPreview = 'No version record found.'
if ($versionRecord) {
  $versionRecordPreview = Read-Limited $versionRecord 3500
}

$latestPacketPreviews = @()
foreach ($packet in $packetFiles | Select-Object -First 2) {
  $latestPacketPreviews += @(
    "### $($packet.Name)"
    ''
    '```text'
    (Read-Limited $packet.FullName 2200)
    '```'
  ) -join "`n"
}

$lines = @(
  '# Review Bundle'
  ''
  "Project: $ProjectName"
  "Task: $TaskId"
  "Current Version: $version"
  "Target Version: $targetVersion"
  "Task Status: $status"
  "Assigned Agent: $assignedAgent"
  "Generated: $(Get-Date -Format o)"
  ''
  '## Purpose'
  ''
  'This bundle gives the reviewer a bounded evidence set. The reviewer may approve, request changes, or ask for clarification. This bundle does not close tasks.'
  ''
  '## Reviewer Instruction'
  ''
  '- Do not use pseudo tool calls such as `<read_file>` or JSON tool descriptions.'
  '- Review this bundle first.'
  '- If evidence is insufficient, return `REQUEST CHANGES` with missing evidence.'
  '- If evidence is enough, write a formal review to `_logs/<project>/reviews` with `Conclusion: APPROVE` or `Conclusion: REQUEST CHANGES`.'
  ''
  '## Artifact Evidence'
  ''
  '| Artifact | Path | Size | Last Modified |'
  '|---|---|---:|---|'
  ($artifactLines -join "`n")
  ''
  '## Task Block'
  ''
  '```text'
  $taskBlock
  '```'
  ''
  '## Version Plan'
  ''
  '```text'
  (Read-Limited $versionPlan 3500)
  '```'
  ''
  '## Version Record'
  ''
  '```text'
  $versionRecordPreview
  '```'
  ''
  '## Latest Watch Note Preview'
  ''
  '```text'
  $latestWatchPreview
  '```'
  ''
  '## Latest Entry Packet Preview'
  ''
  ($latestPacketPreviews -join "`n")
  ''
  '## Acceptance Checklist For Reviewer'
  ''
  '- Entry packet includes Agent ID, Platform, Runtime / Client, Current Model, and TEAM.md identity source path.'
  '- Entry packet includes `## Identity Match` and mismatch handling.'
  '- Report-back sentence includes AgentID, Platform, and Model.'
  '- Identity fields match `TEAM.md`.'
  '- Watch note evidence exists under the formal `watch_notes` directory.'
  ''
  '## Formal Review Header Template'
  ''
  '```text'
  "Project: $ProjectName"
  "Task: $TaskId"
  "Version: $targetVersion"
  'Reviewer: 小查 / xiaocha / Continue / QWEN3.7-MAX'
  'Role: reviewer'
  'Position: workflow-reviewer'
  'Conclusion: APPROVE'
  '```'
)

$utf8NoBom = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllText($OutFile, ($lines -join "`n"), $utf8NoBom)

$result = [ordered]@{
  project = $ProjectName
  task = $TaskId
  version = $version
  target_version = $targetVersion
  bundle = $OutFile
  watch_count = $watchFiles.Count
  packet_count = $packetFiles.Count
  generated_at = (Get-Date).ToString('o')
}

if ($Json) { $result | ConvertTo-Json -Depth 8; exit 0 }
$result.GetEnumerator() | ForEach-Object { Write-Output "$($_.Key): $($_.Value)" }

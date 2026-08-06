param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [string]$TaskId = '',
  [string]$OutFile = '',
  [int]$MaxReviews = 5,
  [switch]$Json
)

$ErrorActionPreference = 'Stop'

$projectRoot = Join-Path $WorkspaceRoot $ProjectName
$taskQueue = Join-Path $projectRoot 'TASK_QUEUE.md'
$versionPlan = Join-Path $projectRoot 'VERSION_PLAN.md'
$versionFile = Join-Path $projectRoot 'VERSION'
$reviewDir = Join-Path (Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName) 'reviews'
$decisionDir = Join-Path (Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName) 'decision_packages'
New-Item -ItemType Directory -Force -Path $decisionDir | Out-Null

if (-not $OutFile) {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $safeTask = if ($TaskId) { $TaskId -replace '[^A-Za-z0-9_-]+','-' } else { 'all-review-ready' }
  $OutFile = Join-Path $decisionDir "$stamp-$safeTask-decision-package.md"
}

$reviews = @()
if (Test-Path -LiteralPath $reviewDir) {
  $reviews = @(Get-ChildItem -LiteralPath $reviewDir -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First $MaxReviews)
}

function Read-Preview([string]$Path) {
  $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
  if ($null -eq $raw) { return '' }
  if ($raw.Length -gt 4000) { return $raw.Substring(0, 4000) + "`n...[truncated]" }
  return $raw
}

$version = if (Test-Path -LiteralPath $versionFile) { (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim() } else { '' }
$taskText = if (Test-Path -LiteralPath $taskQueue) { Read-Preview $taskQueue } else { '' }
$planText = if (Test-Path -LiteralPath $versionPlan) { Read-Preview $versionPlan } else { '' }

if ($TaskId -and $reviews.Count -gt 0) {
  $matchedReviews = @()
  foreach ($review in $reviews) {
    $previewForMatch = Read-Preview $review.FullName
    if ($review.Name -like "*$TaskId*" -or $previewForMatch -like "*$TaskId*") {
      $matchedReviews += $review
    }
  }
  $reviews = @($matchedReviews)
}

$reviewBlocks = @()
foreach ($review in $reviews) {
  $preview = Read-Preview $review.FullName
  $reviewBlocks += @(
    "## Review: $($review.Name)"
    ""
    "Path: ``$($review.FullName)``"
    "Updated: $($review.LastWriteTime.ToString('o'))"
    ""
    '```text'
    $preview
    '```'
  ) -join "`n"
}

if ($reviewBlocks.Count -eq 0) {
  if ($TaskId) {
    $reviewBlocks += "No review files found for task $TaskId in: $reviewDir"
  } else {
    $reviewBlocks += "No review files found in: $reviewDir"
  }
}

$packageLines = @(
  '# Review Adoption Decision Package'
  ''
  "Project: $ProjectName"
  "Task: $TaskId"
  "Current Version: $version"
  "Generated: $(Get-Date -Format o)"
  ''
  '## Purpose'
  ''
  'This package collects WorkBuddy/reviewer opinions for Codex and the user to discuss. It does not approve changes, reject changes, edit source files, or close the task.'
  ''
  '## Current Queue Snapshot'
  ''
  '```text'
  $taskText
  '```'
  ''
  '## Current Version Plan Snapshot'
  ''
  '```text'
  $planText
  '```'
  ''
  ($reviewBlocks -join "`n")
  ''
  '## Codex Adoption Draft'
  ''
  'Fill this section during user discussion:'
  ''
  '| Item | Source Review | Proposed Decision | Modify Direction | Target Version | User Decision |'
  '|------|---------------|-------------------|------------------|----------------|---------------|'
  '| 1 |  | adopt / reject / defer / needs clarification |  |  | pending |'
  ''
  '## Decision Rules'
  ''
  '- User approval is required before applying reviewer suggestions.'
  '- Codex may summarize and propose adoption decisions, but must not silently mark the task `done`.'
  '- Accepted items become a concrete task or version upgrade.'
  '- Rejected items stay recorded with reason.'
  '- Deferred items move to a later `TASK_QUEUE.md` entry.'
)
$package = $packageLines -join "`n"

$utf8NoBom = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllText($OutFile, $package, $utf8NoBom)

$result = [ordered]@{
  project = $ProjectName
  task = $TaskId
  decision_package = $OutFile
  review_dir = $reviewDir
  review_count = $reviews.Count
  generated_at = (Get-Date).ToString('o')
}

if ($Json) { $result | ConvertTo-Json -Depth 6; exit 0 }
$result.GetEnumerator() | ForEach-Object { Write-Output "$($_.Key): $($_.Value)" }

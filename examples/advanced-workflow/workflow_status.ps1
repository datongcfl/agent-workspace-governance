param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [switch]$Json
)

$ErrorActionPreference = 'Stop'

$projectRoot = Join-Path $WorkspaceRoot $ProjectName
$taskQueue = Join-Path $projectRoot 'TASK_QUEUE.md'
$versionPlan = Join-Path $projectRoot 'VERSION_PLAN.md'
$versionFile = Join-Path $projectRoot 'VERSION'
$reviewDir = Join-Path (Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName) 'reviews'
$lockDir = Join-Path (Join-Path $WorkspaceRoot '_locks') $ProjectName

function Count-Pattern([string]$Path, [string]$Pattern) {
  if (-not (Test-Path -LiteralPath $Path)) { return 0 }
  return @((Select-String -LiteralPath $Path -Pattern $Pattern -SimpleMatch -ErrorAction SilentlyContinue)).Count
}

$locks = @()
if (Test-Path -LiteralPath $lockDir) {
  $locks = @(Get-ChildItem -LiteralPath $lockDir -Filter '*.lock.json' -File -ErrorAction SilentlyContinue | ForEach-Object {
    try {
      $payload = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
      $payload | Add-Member -NotePropertyName lock_file -NotePropertyValue $_.FullName -Force
      $payload
    } catch {
      [pscustomobject]@{ lock_file = $_.FullName; parse_error = $true }
    }
  })
}

$reviews = @()
if (Test-Path -LiteralPath $reviewDir) {
  $reviews = @(Get-ChildItem -LiteralPath $reviewDir -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 10 | ForEach-Object {
    [pscustomobject]@{
      name = $_.Name
      path = $_.FullName
      updated_at = $_.LastWriteTime.ToString('o')
      size = $_.Length
    }
  })
}

$status = [ordered]@{
  workspace_root = $WorkspaceRoot
  project = $ProjectName
  project_root = $projectRoot
  version = if (Test-Path -LiteralPath $versionFile) { (Get-Content -LiteralPath $versionFile -Raw).Trim() } else { $null }
  has_task_queue = Test-Path -LiteralPath $taskQueue
  has_version_plan = Test-Path -LiteralPath $versionPlan
  task_queue = $taskQueue
  version_plan = $versionPlan
  todo_count = Count-Pattern $taskQueue 'Status: todo'
  in_progress_count = Count-Pattern $taskQueue 'Status: in_progress'
  review_ready_count = Count-Pattern $taskQueue 'Status: review_ready'
  changes_requested_count = Count-Pattern $taskQueue 'Status: changes_requested'
  deferred_count = Count-Pattern $taskQueue 'Status: deferred'
  active_lock_count = $locks.Count
  write_lock_count = @($locks | Where-Object { $_.lock_type -eq 'write-lock' }).Count
  review_count = $reviews.Count
  review_dir = $reviewDir
  recent_reviews = @($reviews)
  needs_executor = (Count-Pattern $taskQueue 'Status: todo') -gt 0 -or (Count-Pattern $taskQueue 'Status: changes_requested') -gt 0
  needs_reviewer = (Count-Pattern $taskQueue 'Status: review_ready') -gt 0
  needs_user_decision = $reviews.Count -gt 0 -and (Count-Pattern $taskQueue 'Status: review_ready') -gt 0
  active_locks = @($locks)
}

if ($Json) {
  $status | ConvertTo-Json -Depth 8
  exit 0
}

Write-Output "Project: $ProjectName"
Write-Output "Version: $($status.version)"
Write-Output "Task queue: $($status.has_task_queue)"
Write-Output "Version plan: $($status.has_version_plan)"
Write-Output "Todo: $($status.todo_count)"
Write-Output "In progress: $($status.in_progress_count)"
Write-Output "Review ready: $($status.review_ready_count)"
Write-Output "Changes requested: $($status.changes_requested_count)"
Write-Output "Active locks: $($status.active_lock_count), write locks: $($status.write_lock_count)"
Write-Output "Recent reviews: $($status.review_count)"
Write-Output "Needs executor: $($status.needs_executor)"
Write-Output "Needs reviewer: $($status.needs_reviewer)"
Write-Output "Needs user decision: $($status.needs_user_decision)"

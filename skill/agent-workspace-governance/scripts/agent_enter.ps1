param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$Agent,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [Parameter(Mandatory=$true)][string]$Task,
  [ValidateSet('executor','observer','reviewer')][string]$Role = 'executor',
  [string]$Position = '',
  [string]$Responsibility = '',
  [string[]]$AllowedActions = @(),
  [string[]]$ForbiddenActions = @(),
  [string]$CurrentPath = (Get-Location).Path,
  [string[]]$Files = @(),
  [string]$Intent = '',
  [switch]$RequireLock,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
if (-not $Position) {
  $Position = switch ($Role) {
    'executor' { 'main-executor' }
    'observer' { 'observer' }
    'reviewer' { 'reviewer' }
  }
}

$resolvedRoot = [System.IO.Path]::GetFullPath($WorkspaceRoot)
$resolvedCurrent = [System.IO.Path]::GetFullPath($CurrentPath)
$underWorkspace = $resolvedCurrent.StartsWith($resolvedRoot, [System.StringComparison]::OrdinalIgnoreCase)
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$safeAgent = ($Agent -replace '[^A-Za-z0-9_-]+', '-')
$safeProject = ($ProjectName -replace '[^A-Za-z0-9_\-]+', '-')
$safePosition = ($Position -replace '[^A-Za-z0-9_\-]+', '-')
$sessionId = "$stamp-$safeAgent-$Role-$safePosition-$safeProject"

$logsRoot = Join-Path $resolvedRoot '_logs'
$projectLogDir = Join-Path $logsRoot $ProjectName
$reviewDir = Join-Path $projectLogDir 'reviews'
$watchDir = Join-Path $projectLogDir 'watch_notes'
$sessionDir = Join-Path (Join-Path $resolvedRoot '_locks') $ProjectName
$accessLog = Join-Path $logsRoot '_agent_access.jsonl'
$positionLog = Join-Path $logsRoot '_agent_positions.jsonl'
$projectLog = Join-Path $projectLogDir 'agent_sessions.jsonl'
$projectPositionLog = Join-Path $projectLogDir 'agent_positions.jsonl'
$sessionFile = Join-Path $sessionDir "$sessionId.session.json"

$required = @('WORKSPACE_REGISTRY.md', 'WORKSPACE_PROTOCOL.md', 'AGENTS.md')
$requiredState = [ordered]@{}
foreach ($name in $required) {
  $requiredState[$name] = Test-Path -LiteralPath (Join-Path $resolvedRoot $name)
}

$projectLockDir = Join-Path (Join-Path $resolvedRoot '_locks') $ProjectName
$activeLocks = @()
if (Test-Path -LiteralPath $projectLockDir) {
  $activeLocks = @(Get-ChildItem -LiteralPath $projectLockDir -Filter '*.lock.json' -File -ErrorAction SilentlyContinue | ForEach-Object {
    try { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json } catch { [ordered]@{ lock_file = $_.FullName; parse_error = $true } }
  })
}

$blockingWriteLocks = @($activeLocks | Where-Object { $_.lock_type -eq 'write-lock' })
$ok = $underWorkspace -and (-not ($requiredState.Values -contains $false))
if ($RequireLock -and $Role -eq 'executor' -and $blockingWriteLocks.Count -gt 0) { $ok = $false }

$event = [ordered]@{
  event = 'enter'
  session_id = $sessionId
  session_file = $sessionFile
  access_log = $accessLog
  position_log = $positionLog
  project_log = $projectLog
  project_position_log = $projectPositionLog
  agent = $Agent
  role = $Role
  position = $Position
  responsibility = $Responsibility
  allowed_actions = $AllowedActions
  forbidden_actions = $ForbiddenActions
  project = $ProjectName
  task = $Task
  intent = $Intent
  cwd = $resolvedCurrent
  workspace_root = $resolvedRoot
  under_workspace = $underWorkspace
  required_files = $requiredState
  require_lock = [bool]$RequireLock
  active_locks = $activeLocks
  blocking_write_locks = $blockingWriteLocks
  files = $Files
  started_at = (Get-Date).ToString('o')
  ok = $ok
}
$json = $event | ConvertTo-Json -Depth 10 -Compress

if ($DryRun) {
  Write-Output $json
  if (-not $ok) { exit 2 }
  exit 0
}

New-Item -ItemType Directory -Force -Path $logsRoot, $projectLogDir, $reviewDir, $watchDir, $sessionDir | Out-Null
Add-Content -LiteralPath $accessLog -Encoding UTF8 -Value $json
Add-Content -LiteralPath $projectLog -Encoding UTF8 -Value $json
Add-Content -LiteralPath $positionLog -Encoding UTF8 -Value $json
Add-Content -LiteralPath $projectPositionLog -Encoding UTF8 -Value $json
$event | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $sessionFile -Encoding UTF8

Write-Output $json
if (-not $ok) { exit 2 }
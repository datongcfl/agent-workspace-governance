param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$Agent,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [Parameter(Mandatory=$true)][ValidateSet('executor','observer','reviewer')][string]$Role,
  [Parameter(Mandatory=$true)][string]$Position,
  [Parameter(Mandatory=$true)][string]$Responsibility,
  [string[]]$AllowedActions = @(),
  [string[]]$ForbiddenActions = @(),
  [string]$SessionId = '',
  [string]$Status = 'active',
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

if ($DryRun) {
  $preview = [ordered]@{ agent = $Agent; project = $ProjectName; role = $Role; position = $Position; dry_run = $true }
  $preview | ConvertTo-Json -Depth 5; exit 0
}

$logsRoot = Join-Path $WorkspaceRoot '_logs'
$projectLogDir = Join-Path $logsRoot $ProjectName
New-Item -ItemType Directory -Force -Path $logsRoot, $projectLogDir | Out-Null
$record = [ordered]@{
  event = 'position_register'
  agent = $Agent
  role = $Role
  position = $Position
  project = $ProjectName
  responsibility = $Responsibility
  allowed_actions = $AllowedActions
  forbidden_actions = $ForbiddenActions
  session_id = $SessionId
  status = $Status
  workspace_root = $WorkspaceRoot
  registered_at = (Get-Date).ToString('o')
}
$json = $record | ConvertTo-Json -Depth 8 -Compress
Add-Content -LiteralPath (Join-Path $logsRoot '_agent_positions.jsonl') -Encoding UTF8 -Value $json
Add-Content -LiteralPath (Join-Path $projectLogDir 'agent_positions.jsonl') -Encoding UTF8 -Value $json
$record | ConvertTo-Json -Depth 8
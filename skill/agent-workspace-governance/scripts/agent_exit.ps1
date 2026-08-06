param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [Parameter(Mandatory=$true)][string]$SessionId,
  [Parameter(Mandatory=$true)][ValidateSet('completed','partial','blocked','failed')][string]$Status,
  [string[]]$ChangedFiles = @(),
  [string[]]$Checks = @(),
  [string[]]$Skipped = @(),
  [string]$Summary = '',
  [switch]$ReleaseSession,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$resolvedRoot = [System.IO.Path]::GetFullPath($WorkspaceRoot)
$logsRoot = Join-Path $resolvedRoot '_logs'
$projectLogDir = Join-Path $logsRoot $ProjectName
$sessionDir = Join-Path (Join-Path $resolvedRoot '_locks') $ProjectName
$sessionFile = Join-Path $sessionDir "$SessionId.session.json"
$accessLog = Join-Path $logsRoot '_agent_access.jsonl'
$projectLog = Join-Path $projectLogDir 'agent_sessions.jsonl'

$enterEvent = $null
if (Test-Path -LiteralPath $sessionFile) {
  $enterEvent = Get-Content -LiteralPath $sessionFile -Raw | ConvertFrom-Json
}

$event = [ordered]@{
  event = 'exit'
  session_id = $SessionId
  project = $ProjectName
  agent = if ($enterEvent) { $enterEvent.agent } else { $null }
  task = if ($enterEvent) { $enterEvent.task } else { $null }
  status = $Status
  changed_files = $ChangedFiles
  checks = $Checks
  skipped = $Skipped
  summary = $Summary
  session_file_found = [bool]$enterEvent
  ended_at = (Get-Date).ToString('o')
}
$json = $event | ConvertTo-Json -Depth 8 -Compress

if ($DryRun) {
  Write-Host $json
  exit 0
}

New-Item -ItemType Directory -Force -Path $logsRoot, $projectLogDir | Out-Null
Add-Content -LiteralPath $accessLog -Encoding UTF8 -Value $json
Add-Content -LiteralPath $projectLog -Encoding UTF8 -Value $json

if ($ReleaseSession -and (Test-Path -LiteralPath $sessionFile)) {
  Remove-Item -LiteralPath $sessionFile -Force
}

Write-Host $json
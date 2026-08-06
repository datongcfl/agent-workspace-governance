param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [ValidateSet('executor','reviewer','observer')][string]$Role = 'reviewer',
  [string]$Agent = '',
  [string]$AgentId = '',
  [string]$Position = '',
  [string]$TaskId = '',
  [string]$OutFile = '',
  [switch]$Json
)

$ErrorActionPreference = 'Stop'

$positionProvided = -not [string]::IsNullOrWhiteSpace($Position)

$projectRoot = Join-Path $WorkspaceRoot $ProjectName
$versionFile = Join-Path $projectRoot 'VERSION'
$taskQueue = Join-Path $projectRoot 'TASK_QUEUE.md'
$versionPlan = Join-Path $projectRoot 'VERSION_PLAN.md'
$teamFile = Join-Path $projectRoot 'TEAM.md'
$currentStateScript = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) 'workflow_current_state.ps1'
$packetDir = Join-Path (Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName) 'entry_packets'
New-Item -ItemType Directory -Force -Path $packetDir | Out-Null

if (-not $Position) {
  $Position = switch ($Role) {
    'executor' { 'implementer' }
    'reviewer' { 'workflow-reviewer' }
    'observer' { 'observer' }
  }
}

if (-not $OutFile) {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $safeAgent = if ($Agent) { $Agent -replace '[^A-Za-z0-9_-]+','-' } else { 'agent' }
  $safeRole = $Role -replace '[^A-Za-z0-9_-]+','-'
  $OutFile = Join-Path $packetDir "$stamp-$safeAgent-$safeRole-entry-packet.md"
}

function Read-Text([string]$Path) {
  if (Test-Path -LiteralPath $Path) { return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 }
  return ''
}

function Count-Pattern([string]$Path, [string]$Pattern) {
  if (-not (Test-Path -LiteralPath $Path)) { return 0 }
  return @((Select-String -LiteralPath $Path -Pattern $Pattern -SimpleMatch -ErrorAction SilentlyContinue)).Count
}

function Parse-AgentIdentitySource([string]$Path) {
  $records = @()
  if (-not (Test-Path -LiteralPath $Path)) { return $records }
  $lines = Get-Content -LiteralPath $Path -Encoding UTF8
  $current = $null
  $inTable = $false
  $mode = ''
  foreach ($line in $lines) {
    if ($line -match '^##\s+(.+?)\s+[—-]\s+(.+?)\s*$' -or $line -match '^##\s+\d+\.\s+(.+?)\s*$') {
      if ($current) {
        $records += [pscustomobject]$current
      }
      $current = [ordered]@{
        section_name = $matches[1].Trim()
        display_name = ''
        agent_id = ''
        platform = ''
        runtime_client = ''
        current_model = ''
        default_role = ''
        default_position = ''
        known_runtime_names = @()
        project_identity_rule = @()
      }
      $inTable = $false
      continue
    }
    if (-not $current) { continue }
    if ($line -match '^\|\s+\*\*Display Name\*\*\s+\|\s+(.+?)\s+\|') { $current.display_name = $matches[1].Trim(); $inTable = $true; continue }
    if ($line -match '^\|\s+\*\*Agent ID\*\*\s+\|\s+(.+?)\s+\|') { $current.agent_id = $matches[1].Trim(); $inTable = $true; continue }
    if ($line -match '^\|\s+\*\*Platform\*\*\s+\|\s+(.+?)\s+\|') {
      $current.platform = $matches[1].Trim()
      if (-not $current.runtime_client) { $current.runtime_client = $current.platform }
      $inTable = $true
      continue
    }
    if ($line -match '^\|\s+\*\*Model\*\*\s+\|\s+(.+?)\s+\|') { $current.current_model = $matches[1].Trim(); $inTable = $true; continue }
    if ($line -match '^\|\s+\*\*Role\*\*\s+\|\s+(.+?)\s+\|') { $current.default_role = $matches[1].Trim(); $inTable = $true; continue }
    if ($line -match '^\|\s+\*\*Position\*\*\s+\|\s+(.+?)\s+\|') { $current.default_position = $matches[1].Trim(); $inTable = $true; continue }
    if ($line -match '^\|\s+\*\*Status\*\*\s+\|\s+(.+?)\s+\|') { $inTable = $true; continue }
    if ($inTable -and $line.Trim() -eq '---') { $inTable = $false; continue }
    if ($line -match '^- Display Name:\s*`?(.+?)`?\s*$') { $current.display_name = $matches[1].Trim(); $mode = ''; continue }
    if ($line -match '^- Agent ID:\s*`?(.+?)`?\s*$') { $current.agent_id = $matches[1].Trim(); $mode = ''; continue }
    if ($line -match '^- Platform:\s*`?(.+?)`?\s*$') { $current.platform = $matches[1].Trim(); $mode = ''; continue }
    if ($line -match '^- Runtime / Client:\s*`?(.+?)`?\s*$') { $current.runtime_client = $matches[1].Trim(); $mode = ''; continue }
    if ($line -match '^- Current Model:\s*`?(.+?)`?\s*$') { $current.current_model = $matches[1].Trim(); $mode = ''; continue }
    if ($line -match '^- Default Role:\s*`?(.+?)`?\s*$') { $current.default_role = $matches[1].Trim(); $mode = ''; continue }
    if ($line -match '^- Default Position:\s*`?(.+?)`?\s*$') { $current.default_position = $matches[1].Trim(); $mode = ''; continue }
    if ($line -match '^- Known Runtime Names:\s*$') { $mode = 'known_runtime_names'; continue }
    if ($line -match '^- Project Identity Rule:\s*$') { $mode = 'project_identity_rule'; continue }
    if ($mode -eq 'known_runtime_names' -and $line -match '^\s*-\s*`?(.+?)`?\s*$') {
      $current.known_runtime_names += $matches[1].Trim()
      continue
    }
    if ($mode -eq 'project_identity_rule' -and $line -match '^\s*-\s+(.+?)\s*$') {
      $current.project_identity_rule += $matches[1].Trim()
      continue
    }
    if ($line.Trim() -eq '') { $mode = ''; continue }
  }
  if ($current) {
    $records += [pscustomobject]$current
  }
  return $records
}

function Resolve-AgentIdentity([string]$Path, [string]$AgentName, [string]$RequestedAgentId, [string]$RoleName, [string]$PositionName) {
  $records = Parse-AgentIdentitySource $Path
  if (-not $records -or $records.Count -eq 0) { return $null }
  $candidates = @()
  foreach ($record in $records) {
    $score = 0
    if ($RequestedAgentId -and $record.agent_id -and $record.agent_id -ieq $RequestedAgentId) { $score += 100 }
    if ($AgentName -and $record.display_name -and $record.display_name -ieq $AgentName) { $score += 50 }
    foreach ($runtimeName in $record.known_runtime_names) {
      if ($AgentName -and $runtimeName -and $runtimeName -ieq $AgentName) { $score += 30 }
    }
    if ($RoleName -and $record.default_role -and $record.default_role -ieq $RoleName) { $score += 10 }
    if ($PositionName -and $record.default_position -and $record.default_position -ieq $PositionName) { $score += 5 }
    if ($score -gt 0) {
      $candidates += [pscustomobject]@{
        score = $score
        record = $record
      }
    }
  }
  if (-not $candidates -or $candidates.Count -eq 0) { return $null }
  return ($candidates | Sort-Object score -Descending | Select-Object -First 1).record
}

$version = if (Test-Path -LiteralPath $versionFile) { (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim() } else { '' }
$reviewDir = Join-Path (Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName) 'reviews'
$decisionDir = Join-Path (Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName) 'decision_packages'
$currentStateFile = Join-Path $projectRoot 'CURRENT_STATE.md'
$stateDigestFile = Join-Path $projectRoot 'STATE_DIGEST.json'
if (-not $AgentId -and $Agent) {
  $AgentId = $Agent
}
$identity = Resolve-AgentIdentity -Path $teamFile -AgentName $Agent -RequestedAgentId $AgentId -RoleName $Role -PositionName $Position
if ($identity -and -not $positionProvided -and $identity.default_position) {
  $Position = $identity.default_position
}
if (Test-Path -LiteralPath $currentStateScript) {
  & $currentStateScript -WorkspaceRoot $WorkspaceRoot -ProjectName $ProjectName -CurrentTask $TaskId | Out-Null
}

$roleRules = switch ($Role) {
  'executor' {
    @(
      'Role: executor'
      "Position: $Position"
      'Must register with agent_enter.ps1 before work.'
      'Must create write-lock before editing files.'
      'May only edit files allowed by project AGENTS.md and the claimed task.'
      'Do not claim review_ready tasks unless they are changed to changes_requested or todo by coordinator/user.'
    )
  }
  'reviewer' {
    @(
      'Role: reviewer'
      "Position: $Position"
      'Must register with agent_enter.ps1 before review.'
      'Do not edit project source files.'
      "Write review reports only to: $reviewDir"
      'Review current review_ready tasks and cite file/version evidence.'
    )
  }
  'observer' {
    @(
      'Role: observer'
      "Position: $Position"
      'Read-only unless writing watch notes.'
      "Write watch notes only to: $(Join-Path (Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName) 'watch_notes')"
    )
  }
}

$lines = @(
  '# Agent Entry Packet'
  ''
  "Generated: $(Get-Date -Format o)"
  "Workspace: $WorkspaceRoot"
  "Project: $ProjectName"
  "Project Root: $projectRoot"
  "Agent: $Agent"
  "Agent ID: $(if ($identity) { $identity.agent_id } else { $AgentId })"
  "Platform: $(if ($identity) { $identity.platform } else { 'unknown' })"
  "Runtime / Client: $(if ($identity) { $identity.runtime_client } else { 'unknown' })"
  "Current Model: $(if ($identity) { $identity.current_model } else { 'unknown' })"
  "Role: $Role"
  "Position: $Position"
  "Task Hint: $TaskId"
  "Current VERSION: $version"
  "Current State: $currentStateFile"
  "State Digest: $stateDigestFile"
  "Identity Source: $teamFile"
  ''
  '## Identity Match'
  ''
  "Expected Display Name: $(if ($identity) { $identity.display_name } else { $Agent })"
  "Expected Agent ID: $(if ($identity) { $identity.agent_id } else { $AgentId })"
  "Expected Platform: $(if ($identity) { $identity.platform } else { 'unknown' })"
  "Expected Model: $(if ($identity) { $identity.current_model } else { 'unknown' })"
  "Expected Role: $Role"
  "Expected Position: $Position"
  'If your runtime identity does not match these fields, do not claim this task. Report mismatch first.'
  ''
  '## Required Read Order'
  ''
  "1. $currentStateFile"
  "2. $stateDigestFile"
  "3. $WorkspaceRoot\WORKSPACE_PROTOCOL.md when this is a new session or digest changed"
  "4. $projectRoot\AGENTS.md when this is a new session or digest changed"
  "5. $projectRoot\VERSION"
  "6. Current task block in $projectRoot\TASK_QUEUE.md"
  "7. $projectRoot\VERSION_PLAN.md when version scope is needed"
  ''
  '## Current Status Summary'
  ''
  "Todo: $(Count-Pattern $taskQueue 'Status: todo')"
  "In Progress: $(Count-Pattern $taskQueue 'Status: in_progress')"
  "Review Ready: $(Count-Pattern $taskQueue 'Status: review_ready')"
  "Deferred: $(Count-Pattern $taskQueue 'Status: deferred')"
  "Reviews Directory: $reviewDir"
  "Decision Packages Directory: $decisionDir"
  ''
  '## Role Rules'
  ''
  ($roleRules -join "`n")
  ''
  '## Must Report Back'
  ''
  "I have entered $ProjectName. AgentID=$(if ($identity) { $identity.agent_id } else { $AgentId }). Platform=$(if ($identity) { $identity.platform } else { 'unknown' }). Model=$(if ($identity) { $identity.current_model } else { 'unknown' }). Role=$Role. Position=$Position. VERSION=$version. I have read CURRENT_STATE.md and the current task block."
  ''
  '## Current VERSION_PLAN Snapshot'
  ''
  '```text'
  (Read-Text $versionPlan)
  '```'
  ''
  '## Current TASK_QUEUE Snapshot'
  ''
  '```text'
  (Read-Text $taskQueue)
  '```'
)

$content = $lines -join "`n"
Set-Content -LiteralPath $OutFile -Encoding UTF8 -Value $content

$result = [ordered]@{
  project = $ProjectName
  agent = $Agent
  agent_id = $(if ($identity) { $identity.agent_id } else { $AgentId })
  platform = $(if ($identity) { $identity.platform } else { 'unknown' })
  model = $(if ($identity) { $identity.current_model } else { 'unknown' })
  role = $Role
  position = $Position
  version = $version
  packet = $OutFile
  generated_at = (Get-Date).ToString('o')
}

if ($Json) { $result | ConvertTo-Json -Depth 6; exit 0 }
$result.GetEnumerator() | ForEach-Object { Write-Output "$($_.Key): $($_.Value)" }

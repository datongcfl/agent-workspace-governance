param(
  [string[]]$ProjectName = @(),
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$skillRoot = Split-Path -Parent $scriptRoot
$skillDir = Split-Path -Parent $skillRoot
$governanceProject = Split-Path -Parent $skillDir
$workspaceRoot = Split-Path -Parent $governanceProject
$governanceProjectName = Split-Path -Leaf $governanceProject
$monitorScript = Join-Path $scriptRoot "workflow_monitor.ps1"
$inboxScript = Join-Path $scriptRoot "workflow_decision_inbox.ps1"
$healthScript = Join-Path $scriptRoot "workflow_healthcheck.ps1"
$currentStateScript = Join-Path $scriptRoot "workflow_current_state.ps1"
$runnerLog = Join-Path (Join-Path $workspaceRoot "_logs") "_workflow_monitor_runner.jsonl"

if (-not $ProjectName -or $ProjectName.Count -eq 0) {
  $projects = @($governanceProjectName)
  $skillProjects = Get-ChildItem -LiteralPath $workspaceRoot -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like "*SKILL" } |
    Select-Object -ExpandProperty Name
  foreach ($name in $skillProjects) {
    if ($projects -notcontains $name) {
      $projects += $name
    }
  }
} else {
  $projects = $ProjectName
}

$results = @()
foreach ($project in $projects) {
  if (-not (Test-Path -LiteralPath (Join-Path $workspaceRoot $project))) {
    continue
  }
  if ($DryRun) {
    $raw = & $monitorScript -WorkspaceRoot $workspaceRoot -ProjectName $project -DryRun
  } else {
    $raw = & $monitorScript -WorkspaceRoot $workspaceRoot -ProjectName $project
  }
  try {
    $result = $raw | ConvertFrom-Json
  } catch {
    $result = [pscustomobject]@{
      project = $project
      parse_error = $true
      raw = ($raw -join [Environment]::NewLine)
    }
  }
  $results += $result
}

$inbox = $null
if (Test-Path -LiteralPath $inboxScript) {
  if ($DryRun) {
    $rawInbox = & $inboxScript -WorkspaceRoot $workspaceRoot -ProjectName $projects -DryRun
  } else {
    $rawInbox = & $inboxScript -WorkspaceRoot $workspaceRoot -ProjectName $projects
  }
  try {
    $inbox = $rawInbox | ConvertFrom-Json
  } catch {
    $inbox = [pscustomobject]@{
      parse_error = $true
      raw = ($rawInbox -join [Environment]::NewLine)
    }
  }
}

$assignScript = Join-Path $scriptRoot "workflow_assignment_monitor.ps1"
$assignmentResult = $null
if (Test-Path -LiteralPath $assignScript) {
  if ($DryRun) {
    $rawAssign = & $assignScript -WorkspaceRoot $workspaceRoot -ProjectName $projects -DryRun 2>&1
  } else {
    $rawAssign = & $assignScript -WorkspaceRoot $workspaceRoot -ProjectName $projects 2>&1
  }
  $assignmentResult = [pscustomobject]@{
    raw_output = ($rawAssign -join [Environment]::NewLine)
  }
}

$hermesBridgeScript = Join-Path $scriptRoot "workflow_hermes_bridge.ps1"
$hermesBridgeResult = $null
if (Test-Path -LiteralPath $hermesBridgeScript) {
  if ($DryRun) {
    $rawHermes = & $hermesBridgeScript -WorkspaceRoot $workspaceRoot -ProjectName $projects -DryRun -Dispatch 2>&1
  } else {
    $rawHermes = & $hermesBridgeScript -WorkspaceRoot $workspaceRoot -ProjectName $projects -Dispatch 2>&1
  }
  try {
    $hermesBridgeResult = $rawHermes | ConvertFrom-Json
  } catch {
    $hermesBridgeResult = [pscustomobject]@{
      parse_error = $true
      raw = ($rawHermes -join [Environment]::NewLine)
    }
  }
}

$health = $null
if (Test-Path -LiteralPath $healthScript) {
  if ($DryRun) {
    $rawHealth = & $healthScript -WorkspaceRoot $workspaceRoot -ProjectName $projects -DryRun
  } else {
    $rawHealth = & $healthScript -WorkspaceRoot $workspaceRoot -ProjectName $projects
  }
  try {
    $health = $rawHealth | ConvertFrom-Json
  } catch {
    $health = [pscustomobject]@{
      parse_error = $true
      raw = ($rawHealth -join [Environment]::NewLine)
    }
  }
}

$currentStates = @()
if (Test-Path -LiteralPath $currentStateScript) {
  foreach ($project in $projects) {
    if (-not (Test-Path -LiteralPath (Join-Path $workspaceRoot $project))) { continue }
    if ($DryRun) {
      $rawState = & $currentStateScript -WorkspaceRoot $workspaceRoot -ProjectName $project -DryRun -Json
    } else {
      $rawState = & $currentStateScript -WorkspaceRoot $workspaceRoot -ProjectName $project -Json
    }
    try {
      $currentStates += ($rawState | ConvertFrom-Json)
    } catch {
      $currentStates += [pscustomobject]@{
        project = $project
        parse_error = $true
        raw = ($rawState -join [Environment]::NewLine)
      }
    }
  }
}

# ── hima_monitor 快速扫描 ──────────────────────────────
$himaScript = Join-Path (Join-Path $workspaceRoot "_queue") "hima_monitor.py"
if (-not $DryRun -and (Test-Path -LiteralPath $himaScript)) {
  & python $himaScript --once 2>&1 | Out-Null
}

$event = [ordered]@{
  event = "workflow_monitor_runner"
  workspace_root = $workspaceRoot
  projects = $projects
  dry_run = [bool]$DryRun
  results = $results
  inbox = $inbox
  health = $health
  hermes_bridge = $hermesBridgeResult
  current_states = $currentStates
  ran_at = (Get-Date).ToString("o")
}

if (-not $DryRun) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $runnerLog) | Out-Null
  Add-Content -LiteralPath $runnerLog -Encoding UTF8 -Value (($event | ConvertTo-Json -Depth 12 -Compress))
}

$event | ConvertTo-Json -Depth 12

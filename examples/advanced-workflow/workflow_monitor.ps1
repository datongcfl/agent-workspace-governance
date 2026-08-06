param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [int]$MaxReviews = 20,
  [switch]$All,
  [switch]$DryRun,
  [switch]$Json
)

$ErrorActionPreference = "Stop"

$projectRoot = Join-Path $WorkspaceRoot $ProjectName
$logRoot = Join-Path (Join-Path $WorkspaceRoot "_logs") $ProjectName
$reviewDir = Join-Path $logRoot "reviews"
$decisionDir = Join-Path $logRoot "decision_packages"
$monitorDir = Join-Path $logRoot "monitors"
$stateFile = Join-Path $monitorDir "workflow_monitor_state.json"
$monitorLog = Join-Path $monitorDir "workflow_monitor.jsonl"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$captureScript = Join-Path $scriptRoot "workflow_review_capture.ps1"
$versionFile = Join-Path $projectRoot "VERSION"

New-Item -ItemType Directory -Force -Path $decisionDir, $monitorDir | Out-Null

function Get-TaskId([string]$Text) {
  $taskLine = [regex]::Match($Text, "(?m)^Task:\s*((MEM|AWG|LOT|RECON)-[0-9]{8}-[0-9]{3})\s*$")
  if ($taskLine.Success) {
    return $taskLine.Groups[1].Value
  }
  $taskTable = [regex]::Match($Text, "(?m)^\|\s*Task\s*\|\s*((MEM|AWG|LOT|RECON)-[0-9]{8}-[0-9]{3})\s*\|")
  if ($taskTable.Success) {
    return $taskTable.Groups[1].Value
  }
  $m = [regex]::Match($Text, "(MEM|AWG|LOT|RECON)-[0-9]{8}-[0-9]{3}")
  if ($m.Success) {
    return $m.Value
  }
  return ""
}

function Load-Processed([string]$Path) {
  $map = @{}
  if (-not (Test-Path -LiteralPath $Path)) {
    return $map
  }
  try {
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if (-not $raw.Trim()) {
      return $map
    }
    $state = $raw | ConvertFrom-Json
    if ($state.processed_reviews) {
      foreach ($p in $state.processed_reviews.PSObject.Properties) {
        $map[$p.Name] = $p.Value
      }
    }
  } catch {
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    Copy-Item -LiteralPath $Path -Destination ($Path + ".parse-error." + $stamp + ".bak") -Force
  }
  return $map
}

function Save-Processed([hashtable]$Processed, [string]$Path, [string]$Version) {
  $payload = [ordered]@{
    project = $ProjectName
    version = $Version
    last_run_at = (Get-Date).ToString("o")
    processed_reviews = $Processed
  }
  $utf8NoBom = New-Object System.Text.UTF8Encoding $false
  [System.IO.File]::WriteAllText($Path, ($payload | ConvertTo-Json -Depth 20), $utf8NoBom)
}

$processed = Load-Processed $stateFile
$events = @()
$reviews = @()
if (Test-Path -LiteralPath $reviewDir) {
  $reviews = Get-ChildItem -LiteralPath $reviewDir -File -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First $MaxReviews
}

foreach ($review in $reviews) {
  $key = $review.FullName
  if ((-not $All) -and $processed.ContainsKey($key)) {
    continue
  }

  $text = ""
  try {
    $text = Get-Content -LiteralPath $review.FullName -Raw -Encoding UTF8
  } catch {
    $text = ""
  }

  $taskId = Get-TaskId ($review.Name + [Environment]::NewLine + $text)
  $action = "skipped_no_task_id"
  $outFile = ""

  if ($taskId) {
    if (Test-Path -LiteralPath $captureScript) {
      $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
      $safeTask = $taskId -replace "[^A-Za-z0-9_-]+", "-"
      $outFile = Join-Path $decisionDir ($stamp + "-monitor-" + $safeTask + "-decision-package.md")
      if ($DryRun) {
        $action = "would_capture"
      } else {
        & $captureScript -WorkspaceRoot $WorkspaceRoot -ProjectName $ProjectName -TaskId $taskId -OutFile $outFile | Out-Null
        $action = "captured"
      }
    } else {
      $action = "skipped_missing_capture_script"
    }
  }

  $event = [ordered]@{
    event = "review_detected"
    project = $ProjectName
    review = $review.FullName
    task = $taskId
    action = $action
    decision_package = $outFile
    processed_at = (Get-Date).ToString("o")
  }
  $eventObject = [pscustomobject]$event
  $events += $eventObject

  if (-not $DryRun) {
    $processed[$key] = [ordered]@{
      task = $taskId
      action = $action
      decision_package = $outFile
      processed_at = $event.processed_at
      last_write_time = $review.LastWriteTime.ToString("o")
    }
    Add-Content -LiteralPath $monitorLog -Encoding UTF8 -Value ($eventObject | ConvertTo-Json -Depth 8 -Compress)
  }
}

$version = ""
if (Test-Path -LiteralPath $versionFile) {
  $version = (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim()
}
if (-not $DryRun) {
  Save-Processed $processed $stateFile $version
}

$captured = 0
$skipped = 0
foreach ($event in $events) {
  if ($event.action -eq "captured") {
    $captured += 1
  }
  if ($event.action.StartsWith("skipped_")) {
    $skipped += 1
  }
}

$result = [ordered]@{
  project = $ProjectName
  review_dir = $reviewDir
  decision_dir = $decisionDir
  monitor_dir = $monitorDir
  detected = $events.Count
  captured = $captured
  skipped = $skipped
  dry_run = [bool]$DryRun
  events = $events
}

$result | ConvertTo-Json -Depth 12

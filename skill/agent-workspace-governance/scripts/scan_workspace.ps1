param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [string]$OutFile = '',
  [switch]$IncludeHidden,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = [System.IO.Path]::GetFullPath($WorkspaceRoot)

if ($DryRun) { Write-Output "DRY-RUN: scanning $root (include-hidden=$IncludeHidden)"; exit 0 }
$items = Get-ChildItem -LiteralPath $root -Recurse -File -Force:$IncludeHidden -ErrorAction SilentlyContinue
$report = foreach ($item in $items) {
  $relative = $item.FullName.Substring($root.Length).TrimStart('\')
  $risk = 'medium'
  $action = 'needs_review'
  $reason = 'unclassified file'

  if ($relative -match '(^|\\)(\.env|.*secret.*|.*key.*)$') { $risk = 'high'; $action = 'keep'; $reason = 'possible secret or environment file' }
  elseif ($item.Extension -match '\.(db|sqlite|sqlite3)$') { $risk = 'high'; $action = 'keep'; $reason = 'database file' }
  elseif ($relative -match '(^|\\)(_backups|_archive|\.git|node_modules|\.venv|venv)(\\|$)') { $risk = 'high'; $action = 'keep'; $reason = 'protected directory' }
  elseif ($item.Extension -match '\.(tmp|log|bak)$') { $risk = 'low'; $action = 'delete_candidate'; $reason = 'temporary or generated extension; requires approval before deletion' }
  elseif ($relative -match '(^|\\)(_tmp|_logs)(\\|$)') { $risk = 'low'; $action = 'keep'; $reason = 'already in managed transient/report directory' }

  [ordered]@{
    path = $item.FullName
    relative_path = $relative
    action = $action
    risk = $risk
    reason = $reason
    size_bytes = $item.Length
    last_write_time = $item.LastWriteTime.ToString('s')
  }
}

$json = $report | ConvertTo-Json -Depth 4
if ($OutFile) {
  $outDir = Split-Path -Parent $OutFile
  if ($outDir) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }
  Set-Content -LiteralPath $OutFile -Encoding UTF8 -Value $json
}
$json
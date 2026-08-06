param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [string]$ProjectName = '',
  [string]$CurrentPath = (Get-Location).Path,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$resolvedRoot = [System.IO.Path]::GetFullPath($WorkspaceRoot)
$resolvedCurrent = [System.IO.Path]::GetFullPath($CurrentPath)

$result = [ordered]@{
  workspace_root = $resolvedRoot
  current_path = $resolvedCurrent
  under_workspace = $resolvedCurrent.StartsWith($resolvedRoot, [System.StringComparison]::OrdinalIgnoreCase)
  required_files = @{}
  lock_files = @()
  ok = $true
  dry_run = [bool]$DryRun
}

if ($DryRun) { $result | ConvertTo-Json -Depth 10; exit 0 }

foreach ($name in @('WORKSPACE_REGISTRY.md', 'WORKSPACE_PROTOCOL.md', 'AGENTS.md')) {
  $path = Join-Path $resolvedRoot $name
  $exists = Test-Path -LiteralPath $path
  $result.required_files[$name] = $exists
  if (-not $exists) { $result.ok = $false }
}

if (-not $result.under_workspace) { $result.ok = $false }

$lockRoot = Join-Path $resolvedRoot '_locks'
if ($ProjectName) { $lockRoot = Join-Path $lockRoot $ProjectName }
if (Test-Path -LiteralPath $lockRoot) {
  $result.lock_files = @(Get-ChildItem -LiteralPath $lockRoot -Filter '*.lock.json' -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
}

$result | ConvertTo-Json -Depth 5
if (-not $result.ok) { exit 2 }
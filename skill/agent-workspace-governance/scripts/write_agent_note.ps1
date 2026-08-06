param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [Parameter(Mandatory=$true)][string]$ProjectName,
  [Parameter(Mandatory=$true)][string]$Agent,
  [Parameter(Mandatory=$true)][ValidateSet('observer','reviewer')][string]$Role,
  [Parameter(Mandatory=$true)][string]$Title,
  [Parameter(Mandatory=$true)][string]$Body,
  [string[]]$Files = @(),
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

if ($DryRun) {
  $preview = [ordered]@{ agent = $Agent; project = $ProjectName; role = $Role; title = $Title; dry_run = $true }
  $preview | ConvertTo-Json -Depth 5; exit 0
}

$projectLogDir = Join-Path (Join-Path $WorkspaceRoot '_logs') $ProjectName
$targetDir = if ($Role -eq 'observer') { Join-Path $projectLogDir 'watch_notes' } else { Join-Path $projectLogDir 'reviews' }
New-Item -ItemType Directory -Force -Path $targetDir | Out-Null

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$safeAgent = ($Agent -replace '[^A-Za-z0-9_-]+', '-')
$suffix = if ($Role -eq 'observer') { 'watch' } else { 'review' }
$path = Join-Path $targetDir "$stamp-$safeAgent-$suffix.md"

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("# $Title") | Out-Null
$lines.Add('') | Out-Null
$lines.Add("- Agent: $Agent") | Out-Null
$lines.Add("- Role: $Role") | Out-Null
$lines.Add("- Project: $ProjectName") | Out-Null
$lines.Add("- Created at: $((Get-Date).ToString('o'))") | Out-Null
if ($Files.Count -gt 0) {
  $lines.Add("- Files: $($Files -join ', ')") | Out-Null
}
$lines.Add('') | Out-Null
$lines.Add('## Note') | Out-Null
$lines.Add('') | Out-Null
$lines.Add($Body) | Out-Null

Set-Content -LiteralPath $path -Encoding UTF8 -Value $lines
[ordered]@{ written=$true; role=$Role; path=$path } | ConvertTo-Json -Depth 5
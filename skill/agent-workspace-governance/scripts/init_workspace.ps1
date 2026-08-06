param(
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$standardDirs = @('_inbox', '_tmp', '_logs', '_locks', '_backups', '_archive')

Write-Host "Workspace root: $WorkspaceRoot"
foreach ($dir in $standardDirs) {
  $path = Join-Path $WorkspaceRoot $dir
  if ($DryRun) {
    Write-Host "DRY-RUN create directory: $path"
  } else {
    New-Item -ItemType Directory -Force -Path $path | Out-Null
    Write-Host "created/exists: $path"
  }
}

$registry = Join-Path $WorkspaceRoot 'WORKSPACE_REGISTRY.md'
$protocol = Join-Path $WorkspaceRoot 'WORKSPACE_PROTOCOL.md'
$agents = Join-Path $WorkspaceRoot 'AGENTS.md'

if ($DryRun) {
  Write-Host "DRY-RUN ensure file: $registry"
  Write-Host "DRY-RUN ensure file: $protocol"
  Write-Host "DRY-RUN ensure file: $agents"
  exit 0
}

if (-not (Test-Path -LiteralPath $registry)) {
  Set-Content -LiteralPath $registry -Encoding UTF8 -Value "# Workspace Registry`n`nFormal workspace: ``$WorkspaceRoot```n"
}
if (-not (Test-Path -LiteralPath $protocol)) {
  Set-Content -LiteralPath $protocol -Encoding UTF8 -Value "# Workspace Protocol`n`nFormal workspace: ``$WorkspaceRoot```n`nUse _tmp, _logs, _locks, _backups, _archive, and _inbox for fixed placement.`n"
}
if (-not (Test-Path -LiteralPath $agents)) {
  Set-Content -LiteralPath $agents -Encoding UTF8 -Value "# Agent Rules`n`nWork only under: ``$WorkspaceRoot```n`nRead WORKSPACE_PROTOCOL.md before file operations.`n"
}
param(
  [Parameter(Mandatory=$true)][string]$OldPath,
  [Parameter(Mandatory=$true)][string]$WorkspaceRoot,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$message = @"
# Old Workspace Entry Guard

This is not the formal workspace entry.

Use this workspace instead:

````text
$WorkspaceRoot
````

Do not create new project files here unless the user explicitly approves.
"@

foreach ($name in @('AGENTS.md', 'CLAUDE.md')) {
  $path = Join-Path $OldPath $name
  if ($DryRun) {
    Write-Host "DRY-RUN write guard: $path"
  } else {
    New-Item -ItemType Directory -Force -Path $OldPath | Out-Null
    Set-Content -LiteralPath $path -Encoding UTF8 -Value $message
    Write-Host "wrote guard: $path"
  }
}
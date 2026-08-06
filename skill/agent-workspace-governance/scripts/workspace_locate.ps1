param(
  [string]$StartPath = (Get-Location).Path,
  [switch]$Json,
  [switch]$DryRun,
  [string]$DriveRootLocator = ""
)

$ErrorActionPreference = 'Stop'

if ($DryRun) {
  $preview = [ordered]@{ start_path = $StartPath; drive_root_locator = $DriveRootLocator; dry_run = $true }
  $preview | ConvertTo-Json -Depth 5; exit 0
}

$utf8 = [System.Text.UTF8Encoding]::new($false)
$candidates = New-Object System.Collections.Generic.List[string]

$current = [System.IO.Path]::GetFullPath($StartPath)
while ($current) {
  $candidates.Add((Join-Path $current 'WORKSPACE_HOME.json')) | Out-Null
  $parent = Split-Path -Parent $current
  if (-not $parent -or $parent -eq $current) { break }
  $current = $parent
}

# Optionally check a drive-level locator (e.g. "D:\WORKSPACE_HOME.json")
if ($DriveRootLocator) { $candidates.Add($DriveRootLocator) | Out-Null }

$found = $null
foreach ($candidate in $candidates | Select-Object -Unique) {
  if (Test-Path -LiteralPath $candidate) {
    try {
      $raw = [System.IO.File]::ReadAllText($candidate, $utf8)
      $data = $raw | ConvertFrom-Json
      if ($data.workspace_root -and (Test-Path -LiteralPath $data.workspace_root)) {
        $found = [ordered]@{
          found = $true
          home_file = $candidate
          workspace_root = $data.workspace_root
          registry = $data.registry
          protocol = $data.protocol
          agent_rules = $data.agent_rules
        }
        break
      }
    } catch {}
  }
}

if (-not $found) {
  $found = [ordered]@{ found = $false; start_path = $StartPath; checked = @($candidates | Select-Object -Unique) }
}

if ($Json) { $found | ConvertTo-Json -Depth 6 } else { $found.GetEnumerator() | ForEach-Object { "{0}: {1}" -f $_.Key,$_.Value } }
<#
.SYNOPSIS
Dry-run tests for core agent-workspace-governance scripts.
Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests/test_dry_run_core.ps1
#>

$script:passed = 0
$script:failed = 0
$script:total = 0
$script:scriptsDir = Join-Path (Split-Path -Parent $PSScriptRoot) "scripts"

function Test-DryRun($Name, $Params) {
    $script:total++
    $path = Join-Path $script:scriptsDir $Name
    if (-not (Test-Path $path)) { Write-Host "[FAIL] $Name — not found" -ForegroundColor Red; $script:failed++; return }
    try {
        $null = & $path @Params -DryRun 2>&1
        Write-Host "[PASS] $Name" -ForegroundColor Green
        $script:passed++
    } catch {
        Write-Host "[FAIL] $Name — $_" -ForegroundColor Red
        $script:failed++
    }
}

function Test-Exists($Name) {
    $script:total++
    if (Test-Path (Join-Path $script:scriptsDir $Name)) { Write-Host "[PASS] $Name" -ForegroundColor Green; $script:passed++ }
    else { Write-Host "[FAIL] $Name" -ForegroundColor Red; $script:failed++ }
}

$ws = $script:scriptsDir

Write-Host "=== Agent Workspace Governance — Core Script Tests ===" -ForegroundColor Cyan
Write-Host "`n-- Script Existence (13 core) --" -ForegroundColor Yellow
foreach ($s in @("agent_enter.ps1","agent_exit.ps1","agent_preflight.ps1","create_lock.ps1","release_lock.ps1","scan_workspace.ps1","workspace_locate.ps1","init_workspace.ps1","agent_access_report.ps1","agent_position_register.ps1","agent_stale_scan.ps1","write_agent_note.ps1","write_guard_files.ps1")) { Test-Exists $s }

Write-Host "`n-- Dry-Run Tests --" -ForegroundColor Yellow
Test-DryRun "agent_preflight.ps1" @{WorkspaceRoot=$ws}
Test-DryRun "scan_workspace.ps1" @{WorkspaceRoot=$ws}
Test-DryRun "workspace_locate.ps1" @{}
Test-DryRun "agent_enter.ps1" @{WorkspaceRoot=$ws; Agent="t"; Role="executor"; Position="t"; ProjectName="t"; Task="t"}
Test-DryRun "agent_exit.ps1" @{WorkspaceRoot=$ws; ProjectName="t"; SessionId="t"; Status="completed"}
Test-DryRun "create_lock.ps1" @{WorkspaceRoot=$ws; ProjectName="t"; Owner="t"; Task="t"}
Test-DryRun "agent_access_report.ps1" @{WorkspaceRoot=$ws}
Test-DryRun "agent_stale_scan.ps1" @{WorkspaceRoot=$ws}
Test-DryRun "init_workspace.ps1" @{WorkspaceRoot="$env:TEMP\test-ws"}
Test-DryRun "write_agent_note.ps1" @{WorkspaceRoot=$ws; ProjectName="t"; Agent="t"; Role="observer"; Title="t"; Body="t"}
Test-DryRun "agent_position_register.ps1" @{WorkspaceRoot=$ws; Agent="t"; ProjectName="t"; Role="executor"; Position="t"; Responsibility="t"}
Test-DryRun "write_guard_files.ps1" @{WorkspaceRoot=$ws; OldPath="$env:TEMP\old"}
Test-DryRun "release_lock.ps1" @{LockFile="nonexistent"; Owner="t"}

Write-Host "`n=== Results ===" -ForegroundColor Cyan
$c = if ($script:failed -eq 0) { "Green" } else { "Red" }
Write-Host "Total: $($script:total) | Passed: $($script:passed) | Failed: $($script:failed)" -ForegroundColor $c
if ($script:failed -gt 0) { exit 1 }

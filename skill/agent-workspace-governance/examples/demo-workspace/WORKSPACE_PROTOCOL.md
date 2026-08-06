# Demo Workspace Protocol

## Entry Sequence

```powershell
scripts/agent_enter.ps1 -WorkspaceRoot "{{WORKSPACE_ROOT}}" -Agent "<agent>" -Role executor -ProjectName "my-project" -Task "<task-id>"
```

## Lock Rules

- `write-lock`: exclusive, only one executor at a time per file set
- `review-lock`: non-blocking, reviewer is reading
- `read-watch`: non-blocking, observer is watching

## Exit Sequence

```powershell
scripts/agent_exit.ps1 -WorkspaceRoot "{{WORKSPACE_ROOT}}" -ProjectName "my-project" -SessionId "<session-id>" -Status completed
```

## Safety

- Default to dry-run
- Never auto-delete `.env`, databases, backups, dependencies, or source repos
- Unknown files go to `_inbox/`

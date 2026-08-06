# Demo Workspace Agent Rules

## Formal Workspace

```text
{{WORKSPACE_ROOT}}
```

## Required Start

1. Read `WORKSPACE_HOME.json`, `WORKSPACE_REGISTRY.md`, `WORKSPACE_PROTOCOL.md`, and `AGENTS.md`.
2. Register entry: `scripts/agent_enter.ps1 -Agent "<name>" -Role executor -Project "my-project" -Task "<task>"`
3. Choose role: `executor`, `observer`, or `reviewer`.

## Directories

- `_inbox/` — unclassified files
- `_logs/<project>/` — logs, reviews, watch notes
- `_locks/<project>/` — write locks
- `_backups/<project>/` — backups
- `_tmp/<project>/` — temporary outputs
- `_archive/<project>/` — old versions

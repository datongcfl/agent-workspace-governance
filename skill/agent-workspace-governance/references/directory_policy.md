# Directory Policy

Use this policy when creating or repairing a workspace structure.

## Standard Root Directories

```text
_inbox      Unknown or unclassified files awaiting human decision
_tmp        Temporary scripts, probes, generated one-off outputs
_logs       Agent logs, scan reports, cleanup reports, audit JSONL
_locks      Operation locks for multi-agent coordination
_backups    Backups created before active changes
_archive    Old versions, historical packages, superseded materials
```

## Project Entries

Each active project should have a stable entry under the workspace root. Project entries may be real directories or junctions/symlinks if the physical storage cannot be moved.

Each project should contain or reference:

```text
AGENTS.md
WORKSPACE_PROTOCOL.md or project protocol
VERSION when versioned
OPERATIONS_LOG.md when operational history matters
```

## Placement Rules

- Put new work only under the formal workspace root or a registered project entry.
- Put temporary artifacts under `_tmp/<project>`.
- Put reports under `_logs/<project>`.
- Put backups under `_backups/<project>/<timestamp-task>`.
- Put unclear files under `_inbox` or leave them in place with a report.
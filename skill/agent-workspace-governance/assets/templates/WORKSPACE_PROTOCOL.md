# Workspace Protocol Quick Reference

## Workspace Locator

```text
{{WORKSPACE_ROOT}}\WORKSPACE_HOME.json
```

Agents that cannot locate the project should read the locator first, then switch to the formal workspace.

## Workspace Root

```text
{{WORKSPACE_ROOT}}
```

## 30-Second Start

1. Confirm path is under the workspace or a registered project.
2. Read `WORKSPACE_HOME.json`, `WORKSPACE_REGISTRY.md`, `WORKSPACE_PROTOCOL.md`, and `AGENTS.md`.
3. Register `agent_enter` with role and position.
4. Choose role: `executor`, `observer`, or `reviewer`.
5. Register position: `主执行`, `代码审核`, `事实观察`, `运维`, `记忆维护`, or `文档整理`.
6. Create `write-lock` before edits.
7. Register `agent_exit` before handoff.

## Continuous Work Period

If the same agent stays in the same project and active session, later tasks should read `CURRENT_STATE.md`, `STATE_DIGEST.json`, the current task block, target files, and lock/decision status instead of rereading every long protocol file.

Full entry read is required again after exit/restart, project change, digest timestamp change, protocol/version/task change, or wrong cwd.

## Roles

```text
executor: edit files with write-lock
observer: read-only, write watch_notes only
reviewer: review-only, write reviews only (temporary fallback to `_reviewer_output/` allowed if `_logs/<project>/reviews` is not writable; file only counts after coordinator lands it)
```

## Position Logs

```text
_logs/_agent_positions.jsonl
_logs/<project>/agent_positions.jsonl
```

## Standard Directories

```text
_tmp/<project>
_logs/<project>
_logs/<project>/reviews
_logs/<project>/watch_notes
_locks/<project>
_backups/<project>
_archive/<project>
_inbox
```

## Safety

Use dry-run before cleanup. Do not delete secrets, databases, original data, backups, archives, dependencies, or source repositories without explicit approval.

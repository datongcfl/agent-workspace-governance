# Workspace Agent Rules

## Workspace Locator

Agents that cannot find their working directory should read this locator first:

```text
{{WORKSPACE_ROOT}}\WORKSPACE_HOME.json
```

If a drive-level pointer exists, read it first, then switch to the formal workspace.

## Formal Workspace

```text
{{WORKSPACE_ROOT}}
```

## Required Start

1. Confirm current path is under the formal workspace or a registered project entry.
2. Read `WORKSPACE_HOME.json`, `WORKSPACE_REGISTRY.md`, `WORKSPACE_PROTOCOL.md`, and `AGENTS.md`.
3. Register entry with the workspace gate before meaningful work.
4. Choose one role: `executor`, `observer`, or `reviewer`.
5. Register a position such as `主执行`, `代码审核`, `事实观察`, `运维`, `记忆维护`, or `文档整理`.
6. Put backups, logs, locks, temp files, and archives in their fixed directories.

## Low-Token Continuous Work

In the same agent, same project, and same active session, later tasks may use `CURRENT_STATE.md` and `STATE_DIGEST.json` instead of rereading every long protocol file. Reread the minimal entry set after restart, project change, digest timestamp change, task/version/protocol change, or wrong cwd.

## Three-Agent Collaboration

```text
executor  may edit files; must hold write-lock
observer  read-only; writes only watch_notes
reviewer  writes only review reports; does not edit target files
```

Only one executor may hold a `write-lock` for the same target file set. Observers and reviewers can work in parallel without blocking the executor.

## Position Logs

```text
_logs/_agent_positions.jsonl
_logs/<project>/agent_positions.jsonl
```

## Output Locations

```text
_logs/<project>/watch_notes/   observer notes
_logs/<project>/reviews/       reviewer reports
_locks/<project>/              sessions and locks
_backups/<project>/            backups before changes
_tmp/<project>/                temporary probes and outputs
```

## Forbidden By Default

Do not write new project files outside the formal workspace. Do not delete `.env`, databases, secrets, original user files, backups, archives, dependencies, or source repositories without explicit approval.

# Multi-Agent Protocol

Use this policy when more than one agent may operate in the same workspace.

## Locator Rule

Agents that cannot locate their work directory should read a workspace locator first:

```text
D:\WORKSPACE_HOME.json
<workspace>\WORKSPACE_HOME.json
```

The locator points to the formal workspace root and the required registry/protocol files.

## Roles And Positions

```text
role      permission level: executor | observer | reviewer
position  job assignment: 主执行 | 代码审核 | 事实观察 | 运维 | 记忆维护 | 文档整理
```

Recommended combinations:

```text
executor + 主执行
reviewer + 代码审核
observer + 事实观察
```

Only one executor may hold a `write-lock` for the same target file set. Observers and reviewers may work in parallel.

## Gatekeeping Rule

Every agent should register entry before meaningful work and register exit before handing back to the user.

Entry records answer:

- who entered
- role and position
- which workspace and project they entered
- what task they intend to perform
- which files they expect to touch
- whether conflicting write locks already exist
- when the session started

## Continuous Work Period

A continuous work period means the same agent remains in the same project and the same active session without exiting or restarting.

During a continuous work period, do not reread all long protocol files before every task. Read:

- `CURRENT_STATE.md`
- `STATE_DIGEST.json`
- the current task block
- target files for the current task
- lock and pending-decision status

Reread the minimal entry set when the session restarts, the project changes, `VERSION` / `_queue/tasks.jsonl` / `VERSION_PLAN.md` / protocol timestamps change, or the current path is outside the formal workspace.

## Position Logs

```text
_logs/_agent_positions.jsonl
_logs/<project>/agent_positions.jsonl
```

Use `scripts/agent_position_register.ps1` when an existing session needs a position update without creating a new session.

## Access Log Locations

```text
_logs/_agent_access.jsonl
_logs/<project>/agent_sessions.jsonl
_locks/<project>/<session_id>.session.json
```

The JSONL logs are permanent audit traces. The `.session.json` file is an active presence marker and may be released on normal exit.

## Note Locations

```text
_logs/<project>/watch_notes/   observer notes
_logs/<project>/reviews/       reviewer reports
```

Use `scripts/write_agent_note.ps1` to write observer and reviewer output into the correct directory.

## Session vs Lock

A session records presence. It does not claim exclusive control.

A lock claims coordination intent:

```text
read-watch   observer is watching; does not block executor
review-lock  reviewer is reviewing; does not block executor
write-lock   executor is editing; blocks other writers on the target file set
```

## Conflict Behavior

If a relevant `write-lock` exists, read it and stop before writing. Report owner, role, position, task, files, and started time. Do not override unless the user explicitly approves.

## Handoff

At the end of work, update the project operation log or handoff file with:

- role and position used
- what changed, watched, or reviewed
- what was verified
- what remains
- any lock released or left in place
- where access logs, position logs, watch notes, or reviews were written

Reviewer handoff must also include review report absolute path, file exists, file size, last modified time, and conclusion. A chat statement without a real file in `_logs/<project>/reviews` is not a completed review.

# Task, Version, And Review Workflow

Use this reference when a project needs a repeatable loop for new tasks, version upgrades, executor handoff, reviewer feedback, and user decisions.

## Core Rule

Agents do not rely on chat memory to discover work. They discover work by entering the project and reading fixed project files.

The project should contain:

```text
_queue/tasks.jsonl
VERSION_PLAN.md
OPERATIONS_LOG.md
VERSION
VERSION_RECORDS/
```

If these files are missing and the user asks to formalize the workflow, create them in the project root after taking a write-lock.

## Manual Trigger, Automatic Read

The stable first version is:

1. User or coordinator manually starts an agent.
2. The agent automatically reads the fixed entry files.
3. The agent claims only a task it is allowed to perform.
4. The agent writes all progress to project files and logs.

Do not assume dormant agents will wake themselves. Add automation only when the platform explicitly supports it.

## Entry Read Order

Coordinator 按 `assets/templates/ENTRY_PACKET_TEMPLATE.md` 生成入场包后，Agent 按以下分层读取：

### 必读（3 项，接单前必须读完）

1. **入场包本身** — 任务 ID、身份核对、变更范围、验收标准、开工步骤
2. **Project `VERSION`** — 确认目标版本
3. **Project `VERSION_PLAN.md`** — 确认升级计划和协作分工

### 参考（按需查阅，不强制）

| 文件 | 何时读 |
|------|--------|
| 工作区 `WORKSPACE_PROTOCOL.md` | 新项目首次进入 |
| Project `AGENTS.md` | 新项目首次进入 |
| Project `CURRENT_STATE.md` / `STATE_DIGEST.json` | 连续工作期重入时优先 |
| `_queue/tasks.jsonl` | 需要查看完整任务状态（替代已废弃的 TASK_QUEUE.md） |
| Project `OPERATIONS_LOG.md` | 怀疑状态不一致 |
| Project `TEAM.md` | 不确定其他 agent 职责 |

> ⚠️ 连续工作期内，同一 Agent 不要重复读取全部参考文件。优先读 `CURRENT_STATE.md` + 入场包即可开工。

## Low-Token Continuous Entry

After the first full entry read in a continuous work period, later tasks in the same session should start from:

1. `CURRENT_STATE.md`
2. `STATE_DIGEST.json`
3. current task block only
4. target files only
5. lock and pending-decision status

Do not reread full `OPERATIONS_LOG.md`, `TASK_ARCHIVE.md`, all `VERSION_RECORDS`, all reviews, or all decision packages unless the current task requires them.

Full minimal entry read is required again when the agent exits/restarts, changes project, sees digest timestamp changes, sees task/version/protocol changes, or finds cwd outside the formal workspace.

## Task Statuses

Use these statuses:

```text
todo
claimed
in_progress
blocked
review_ready
changes_requested
approved
done
deferred
cancelled
```

Meaning:

- `todo`: available for an allowed role to claim.
- `claimed`: assigned, but no file edits have started.
- `in_progress`: active executor work is underway.
- `blocked`: cannot proceed without user input or external state.
- `review_ready`: executor finished and reviewer should inspect.
- `changes_requested`: reviewer or user asked for changes.
- `approved`: user accepted the result.
- `done`: approved work is closed and recorded.
- `deferred`: valid work postponed to a later version.
- `cancelled`: no longer needed.

## Executor Loop

Executor steps:

1. Enter the project and register `role=executor` plus a concrete `position`.
2. Read `_queue/tasks.jsonl` and pick a `todo`, `claimed`, or assigned task.
3. Create a `write-lock` for the declared file set.
4. Back up the files that will be changed.
5. Move task status to `in_progress`.
6. Implement changes only inside the project and approved workspace directories.
7. Run validation appropriate to the project.
8. Update `VERSION`, `VERSION_RECORDS`, and `OPERATIONS_LOG.md` when the change is versioned.
9. Move task status to `review_ready`.
10. Write a handoff summary with changed files, checks, skipped checks, and known risks.
11. Release the write-lock and exit the session if the turn is finished.

## Reviewer Loop

> **模板**：审查者必须使用 `assets/templates/REVIEW_REPORT_TEMPLATE.md` 输出审查报告。
> 不兼容模板格式的报告将被 parser（`workflow_decision_inbox.ps1`）拒绝。

### 审查步骤

1. 以 `role=reviewer` + 具体 `position`（如 `code-reviewer`）登记进入。
2. 读取 `VERSION_PLAN.md`、最新 `VERSION_RECORDS`、executor 交审摘要。如果 reviewer 运行时工具受限，coordinator 先用 `workflow/workflow_review_bundle.ps1` 生成审查包。
3. **禁止编辑项目源文件。**
4. 按 `REVIEW_REPORT_TEMPLATE.md` 输出审查报告，写入 `_logs/<项目>/reviews/`。

### 审查结论格式（硬性）

| 字段 | 要求 |
|------|------|
| **Conclusion** | **只允许** `APPROVE` 或 `REQUEST CHANGES` |
| 禁止别名 | `Verdict`、`## Verdict`、`结论`、`Approved`、`pass`、`LGTM` 等一律无效 |

### Findings 分类

| 级别 | 含义 | 行为 |
|------|------|------|
| `Must-Fix` | 阻塞通过 | 必须修复，否则结论为 REQUEST CHANGES |
| `Should-Fix` | 建议修复 | 用户可豁免 |
| `Later` | 后续迭代 | 不阻塞当前版本 |
| `Accepted` | 确认通过 | 无问题 |

### 审查退出检查

退出前确认：

- 审查报告文件存在且非空
- `Conclusion` 字段为 `APPROVE` 或 `REQUEST CHANGES`
- 报告落入正式目录 `_logs/<项目>/reviews/`（非临时目录）

## Review Bundle Loop

Use a review bundle when a reviewer can reason well but should not freely gather many files or orchestrate many tools.

Coordinator steps:

1. Generate a review bundle under `_logs/<project>/review_bundles`.
2. Include the task block, version plan, version record, artifact paths, latest watch note, and relevant entry packet previews.
3. Give the reviewer the bundle path and the formal review output path.
4. Do not treat the bundle as a review. It is only evidence.

Reviewer steps:

1. Read the review bundle first.
2. If evidence is insufficient, write `REQUEST CHANGES` and list missing evidence.
3. If evidence is sufficient, write the formal review to `_logs/<project>/reviews`.
4. Do not close the task.

## Observer Loop

Observer steps:

1. Enter with `role=observer`.
2. Read only the required files for the observation task.
3. Write watch notes to `_logs/<project>/watch_notes/`.
4. Do not change project files, versions, queues, or locks.

## User Decision Loop

After review:

1. Coordinator summarizes reviewer findings for the user.
2. User decides:
   - approve and close
   - request changes in the same version
   - defer findings to a later version
   - cancel the task
3. Coordinator updates `_queue/tasks.jsonl` and `VERSION_PLAN.md`.
4. Next executor reads the updated queue instead of relying on chat history.

## Controlled Automation Loop

Use automation to reduce missed handoffs, not to replace user decisions.

Allowed automation:

1. Run `scripts/workflow_status.ps1` to find:
   - `todo` or `changes_requested` tasks that need an executor.
   - `review_ready` tasks that need WorkBuddy/reviewer.
   - existing review files that need user decision.
   - active locks that may block work.
2. Run `scripts/workflow_review_capture.ps1` after WorkBuddy/reviewer writes opinions.
3. Generate a decision package under `_logs/<project>/decision_packages`.
4. Codex reads that package with the user, proposes:
   - adopt
   - reject
   - defer
   - ask reviewer for clarification
   - convert into a new version task
5. The user decides whether to accept Codex's proposed adoption plan.
6. Only after user approval may Codex update task status, modify files, or create the next version plan.

`scripts/workflow_decision_apply.ps1 -ConfirmedByUser` is only a technical guard. An agent may pass it only after the user has explicitly approved the concrete action in the current workflow.

## Entry Packet Loop

Use `scripts/workflow_entry_packet.ps1` before sending another agent into a project.

The entry packet must include:

- formal workspace root
- project root
- current `VERSION`
- required read order
- role and position
- task hint
- current task counts
- review and decision package directories
- role rules and forbidden actions
- exact sentence the agent must report back after reading files

This prevents stale screenshots or old chat context from becoming the agent's working truth.

Recommended usage:

```powershell
scripts/workflow_entry_packet.ps1 -WorkspaceRoot <root> -ProjectName <project> -Agent <agent> -Role reviewer -Position workflow-reviewer
```

The user may forward the generated packet to the agent. The agent is still not considered active until it registers with `agent_enter.ps1`.

## Stale Session And Lock Scan

Use `scripts/agent_stale_scan.ps1` when an agent appears stuck, repeats old state, or leaves several sessions open.

Default thresholds:

- session older than 120 minutes: stale session candidate
- lock older than 240 minutes: stale lock candidate
- malformed or empty `.session.json`: parse error candidate

The scanner reports only. It must not delete session files, release locks, or mark another agent exited unless the user explicitly approves the concrete cleanup.

Forbidden automation:

- Do not auto-approve reviewer opinions.
- Do not auto-edit source files from reviewer comments.
- Do not auto-close tasks as `done`.
- Do not auto-upgrade versions without user approval.
- Do not auto-release another agent's stale write-lock without user approval.
- Do not delete stale session artifacts without user approval.

## Version Plan

`VERSION_PLAN.md` should show:

```text
Current Version:
Next Version:
Upgrade Status:
Coordinator:
Executor:
Reviewer:
User Decision Needed:
Scope:
Acceptance:
Review Entry:
```

Keep the active plan short. Move historical details to `VERSION_RECORDS/`.

## Queue Item Template

```text
## TASK-ID

Status:
Project:
Target Version:
Owner Role:
Assigned Agent:
Position:
Created:
Updated:
Source:
Goal:
Files:
Acceptance:
Review:
Decision:
Notes:
```

## Review-Ready Handoff Template

```text
Task:
Target Version:
Executor:
Status: review_ready
Changed Files:
Checks:
Skipped Checks:
Backup:
Lock:
Review Request:
Known Risks:
```

## Reviewer Fallback Landing Rule

When a reviewer cannot write directly to `_logs/<project>/reviews` (due to environment constraints, missing directories, or permission issues), the reviewer may write inside the active project workspace as a **temporary fallback**.

**Fallback rules:**

1. The temporary file must be placed at `<project-root>/_reviewer_output/<reviewer>-<task-id>-<timestamp>.md`.
2. The file must contain the same standard metadata header as a formal review:
   ```
   Project:
   Task:
   Version:
   Reviewer:
   Role: reviewer
   Position:
   Conclusion:
   ```
3. The temporary file **does not count** as a completed review. It is a draft.
4. Only after the **coordinator** (or authorized agent) physically lands the file into `_logs/<project>/reviews/` does the review become a **workflow fact**.
5. The coordinator may:
   - Land: copy/rename the file into the formal reviews directory → the review now counts.
   - Reject: delete or leave the temporary file → the review does not count.
   - Request re-review: inform the reviewer that changes are needed.
6. Workflow automation (monitor, capture, decision inbox) must only read from `_logs/<project>/reviews/`, not from the fallback directory.
7. The fallback directory `<project-root>/_reviewer_output/` is git-ignored and may be cleaned up after all files there have been landed or rejected.

## Safety

- Never let a reviewer silently modify source files while reviewing.
- Never close a task as `done` until the user or project coordinator accepts the result.
- Never treat chat history as the only source of a task or version decision.
- Never auto-release another agent's stale write-lock without user approval.

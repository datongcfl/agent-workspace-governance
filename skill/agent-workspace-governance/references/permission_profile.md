# Permission Profile

Use this profile to reduce unnecessary approval prompts while preserving user control over risky actions.

## Auto-Safe Actions

These actions may run without asking again after the agent is inside the formal workspace and following the active project protocol:

- Read files under the formal workspace.
- Read `CURRENT_STATE.md`, `STATE_DIGEST.json`, `VERSION`, `_queue/tasks.jsonl`, and `VERSION_PLAN.md`.
- Write the agent's own session and exit traces.
- Reviewer writes a review report to `_logs/<project>/reviews`.
- Reviewer writes a **temporary fallback** review to `<project-root>/_reviewer_output/` when the formal reviews directory is not directly writable. The temporary file does not count as a completed review until the coordinator lands it into `_logs/<project>/reviews`.
- Observer writes a watch note to `_logs/<project>/watch_notes`.
- Generate decision packages under `_logs/<project>/decision_packages`.
- Refresh `_logs/_decision_inbox`.
- Refresh `_logs/_health`.
- Run dry-run validation scripts.
- Create read-watch or review-lock records for the agent's own observation or review.

## User Confirmation Required

These actions require explicit user confirmation for the concrete action:

- Edit project source or product files.
- Modify `VERSION`, `_queue/tasks.jsonl`, `VERSION_PLAN.md`, `VERSION_RECORDS`, or project protocol files.
- Run any command with `-ConfirmedByUser`.
- Archive active task queue entries.
- Delete, move, overwrite, or bulk-clean user files.
- Release or delete another agent's lock/session.
- Change Windows scheduled tasks or external automations.
- Access VPS, network services, secrets, credentials, or external notification channels.

## Continuous Work Period

Within the same agent, same project, and same unbroken session:

- Do not repeat full protocol reads for every new task.
- Read `CURRENT_STATE.md` and `STATE_DIGEST.json` first.
- Read the current task block and target files only.
- Reread the minimal entry set if the digest timestamps changed, the task changed, the project changed, the session restarted, or the current path is outside the formal workspace.

## Reviewer Completion Proof

Before exiting, a reviewer must report:

- review report absolute path
- file exists: true/false
- file size
- last modified time
- conclusion

Only review files that exist under `_logs/<project>/reviews` are workflow facts. Chat statements alone do not count as completed reviews.

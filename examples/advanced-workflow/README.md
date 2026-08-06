# Advanced Workflow Automation (User-Specific)

This directory contains **user-specific workflow automation scripts** for the
本机工作区. They are **not part of the core agent-workspace-governance skill**.

## Contents

- `workflow_status.ps1` — inspect task, lock, review, and decision state
- `workflow_entry_packet.ps1` — generate fresh entry instructions for agents
- `workflow_review_capture.ps1` — collect reviewer reports into decision packages
- `workflow_review_bundle.ps1` — bounded evidence bundles for tool-sensitive reviewers
- `workflow_monitor.ps1` — detect new reviews and generate decision packages
- `workflow_monitor_runner.ps1` — run monitor across projects (for scheduled tasks)
- `workflow_decision_inbox.ps1` — consolidate packages into pending-decision inbox
- `workflow_decision_apply.ps1` — apply user decisions (requires `-ConfirmedByUser`)
- `workflow_archive_completed.ps1` — archive done/deferred/superseded tasks
- `workflow_healthcheck.ps1` — summarize triggers, locks, sessions
- `workflow_current_state.ps1` — generate `CURRENT_STATE.md` and `STATE_DIGEST.json`
- `workflow_hermes_bridge.ps1` — dispatch and launch bridge (requires local runtime config)
- `workflow_assignment_monitor.ps1` — monitor pending assignments
- `run_workflow_monitor_hidden.vbs` — hidden-launch VBS for Windows scheduled task

## Notes

- These scripts contain machine-specific paths and agent identity mappings.
- They depend on Windows scheduled tasks (`Get-ScheduledTask`) for automation.
- Review each script before enabling scheduled execution.
- All scripts default to read-only or dry-run; destructive actions require `-ConfirmedByUser`.

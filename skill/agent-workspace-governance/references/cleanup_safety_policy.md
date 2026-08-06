# Cleanup Safety Policy

Use this policy before classifying, moving, archiving, or deleting files.

## Default Mode

Default to dry-run. Produce a report first. Do not delete or move files until the user approves a concrete list.

## Never Auto-Delete

```text
.env and secret files
Databases and data directories
Original user uploads or source data
Backups and archives
Dependency folders and virtual environments
Git repositories and source trees
Configuration files used by active services
```

## Risk Levels

- Low risk: empty directories, cache files, obvious temporary outputs, generated reports that can be reproduced.
- Medium risk: old packages, dated exports, duplicate documents, one-off scripts.
- High risk: databases, source code, credentials, user originals, backups, production config.

## Required Report Fields

For each suggested action, include:

```text
path
action: keep | move | archive | delete_candidate | needs_review
risk: low | medium | high
reason
target path if action is move/archive
```
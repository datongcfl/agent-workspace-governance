# Platform Adapters

Use this reference when creating rule files for different agents.

## Codex

Create or update `AGENTS.md`. Include:

- workspace root
- required files to read before work
- project entry paths
- preflight command if any
- forbidden paths
- logging and backup locations

## Claude Code

Create or update `CLAUDE.md`. Keep the same workspace root and forbidden path rules as `AGENTS.md`.

## Cursor

Use the repository's existing Cursor rules format if present. If absent, create a concise project rule file only when the user asks.

## Dify

Dify usually consumes plugins/workflows rather than local rule files. Keep Dify adaptation separate from the core Skill and do not assume local filesystem control.

## CodeWhale

CodeWhale runs as a CLI/TUI agent. It reads project files and has shell access, but may be restricted by sandbox policies.

Create or update `AGENTS.md` with the same workspace root, project entry paths, and preflight rules as Codex. CodeWhale respects the same protocol files. Note: CodeWhale's sandbox may block writes to `_logs/` — use the reviewer fallback landing rule (write to `<project>/_reviewer_output/` first, coordinator lands to `_logs/`).

## Continue

Continue runs as a VS Code extension. It can read project files and make code suggestions but tool invocation may be unstable.

Continue is best suited for non-blocking advisory roles or lightweight code review. Do not place Continue as a gate in critical workflow paths (approve, close, deploy). If used for review, always use the Review Bundle workflow (`workflow/workflow_review_bundle.ps1`) to limit tool orchestration requirements.
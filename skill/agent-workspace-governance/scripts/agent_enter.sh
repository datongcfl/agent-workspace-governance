#!/usr/bin/env bash
# agent_enter.sh — Register agent workspace entry
# Usage: ./agent_enter.sh --workspace-root <root> --agent <name> --role <role> --project <project> --task <task> [--dry-run]
set -euo pipefail

WORKSPACE_ROOT=""
AGENT=""
ROLE=""
PROJECT=""
TASK=""
POSITION=""
DRY_RUN=false

while [ $# -gt 0 ]; do
  case "$1" in
    --workspace-root) shift; WORKSPACE_ROOT="$1";;
    --agent) shift; AGENT="$1";;
    --role) shift; ROLE="$1";;
    --project|--project-name) shift; PROJECT="$1";;
    --task) shift; TASK="$1";;
    --position) shift; POSITION="$1";;
    --dry-run) DRY_RUN=true;;
  esac
  shift
done

if [ -z "$WORKSPACE_ROOT" ] || [ -z "$AGENT" ] || [ -z "$ROLE" ] || [ -z "$PROJECT" ] || [ -z "$TASK" ]; then
  echo '{"error":"Missing required params: --workspace-root, --agent, --role, --project, --task"}' >&2
  exit 1
fi

SESSION_ID="$(date +%s)-$$-$(echo $RANDOM | md5sum 2>/dev/null | head -c8 || echo $RANDOM)"
TIMESTAMP="$(date -Iseconds 2>/dev/null || date +%Y-%m-%dT%H:%M:%S%z)"
LOGS_DIR="$WORKSPACE_ROOT/_logs/$PROJECT"
SESSION_DIR="$WORKSPACE_ROOT/_locks/$PROJECT"

mkdir -p "$LOGS_DIR" "$SESSION_DIR"

ACCESS_LOG="$WORKSPACE_ROOT/_logs/_agent_access.jsonl"
SESSION_FILE="$SESSION_DIR/$SESSION_ID.session.json"

RECORD="{\"event\":\"enter\",\"session_id\":\"$SESSION_ID\",\"agent\":\"$AGENT\",\"role\":\"$ROLE\",\"position\":\"$POSITION\",\"project\":\"$PROJECT\",\"task\":\"$TASK\",\"timestamp\":\"$TIMESTAMP\"}"

if $DRY_RUN; then
  echo "$RECORD"
  exit 0
fi

echo "$RECORD" >> "$ACCESS_LOG"
echo "$RECORD" >> "$LOGS_DIR/agent_sessions.jsonl"
echo "$RECORD" > "$SESSION_FILE"

echo "{\"session_id\":\"$SESSION_ID\",\"session_file\":\"$SESSION_FILE\",\"access_log\":\"$ACCESS_LOG\",\"project_log\":\"$LOGS_DIR/agent_sessions.jsonl\"}"

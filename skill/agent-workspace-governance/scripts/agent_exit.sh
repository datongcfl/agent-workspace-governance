#!/usr/bin/env bash
# agent_exit.sh — Register agent workspace exit
# Usage: ./agent_exit.sh --workspace-root <root> --project <project> --session-id <id> --status <status> [--dry-run]
set -euo pipefail

WORKSPACE_ROOT=""
PROJECT=""
SESSION_ID=""
STATUS=""
DRY_RUN=false

while [ $# -gt 0 ]; do
  case "$1" in
    --workspace-root) shift; WORKSPACE_ROOT="$1";;
    --project|--project-name) shift; PROJECT="$1";;
    --session-id) shift; SESSION_ID="$1";;
    --status) shift; STATUS="$1";;
    --dry-run) DRY_RUN=true;;
  esac
  shift
done

if [ -z "$WORKSPACE_ROOT" ] || [ -z "$PROJECT" ] || [ -z "$SESSION_ID" ] || [ -z "$STATUS" ]; then
  echo '{"error":"Missing required params: --workspace-root, --project, --session-id, --status"}' >&2
  exit 1
fi

TIMESTAMP="$(date -Iseconds 2>/dev/null || date +%Y-%m-%dT%H:%M:%S%z)"
LOGS_DIR="$WORKSPACE_ROOT/_logs/$PROJECT"
SESSION_FILE="$WORKSPACE_ROOT/_locks/$PROJECT/$SESSION_ID.session.json"

RECORD="{\"event\":\"exit\",\"session_id\":\"$SESSION_ID\",\"project\":\"$PROJECT\",\"status\":\"$STATUS\",\"timestamp\":\"$TIMESTAMP\"}"

if $DRY_RUN; then
  echo "$RECORD"
  exit 0
fi

echo "$RECORD" >> "$LOGS_DIR/agent_sessions.jsonl"
echo "$RECORD" >> "$WORKSPACE_ROOT/_logs/_agent_access.jsonl"

# Release session file
if [ -f "$SESSION_FILE" ]; then
  rm "$SESSION_FILE"
fi

echo "{\"session_id\":\"$SESSION_ID\",\"project\":\"$PROJECT\",\"status\":\"$STATUS\",\"session_released\":true}"

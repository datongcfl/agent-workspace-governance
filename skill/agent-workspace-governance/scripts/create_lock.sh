#!/usr/bin/env bash
# create_lock.sh — Create a write/review/watch coordination lock
# Usage: ./create_lock.sh --workspace-root <root> --project <project> --owner <name> --task <id> [--lock-type write-lock] [--dry-run]
set -euo pipefail

WORKSPACE_ROOT=""
PROJECT=""
OWNER=""
TASK=""
LOCK_TYPE="write-lock"
DRY_RUN=false

while [ $# -gt 0 ]; do
  case "$1" in
    --workspace-root) shift; WORKSPACE_ROOT="$1";;
    --project|--project-name) shift; PROJECT="$1";;
    --owner) shift; OWNER="$1";;
    --task) shift; TASK="$1";;
    --lock-type) shift; LOCK_TYPE="$1";;
    --dry-run) DRY_RUN=true;;
  esac
  shift
done

if [ -z "$WORKSPACE_ROOT" ] || [ -z "$PROJECT" ] || [ -z "$OWNER" ] || [ -z "$TASK" ]; then
  echo '{"error":"Missing required params: --workspace-root, --project, --owner, --task"}' >&2
  exit 1
fi

LOCK_DIR="$WORKSPACE_ROOT/_locks/$PROJECT"
mkdir -p "$LOCK_DIR"

TIMESTAMP="$(date -Iseconds 2>/dev/null || date +%Y-%m-%dT%H:%M:%S%z)"

# Check for existing write-locks
EXISTING=$(find "$LOCK_DIR" -name "*.write-lock.json" -mmin -240 2>/dev/null || true)
if [ -n "$EXISTING" ] && [ "$LOCK_TYPE" = "write-lock" ]; then
  echo "{\"error\":\"existing write-lock found\",\"conflicting_lock\":\"$EXISTING\"}" >&2
  exit 1
fi

LOCK_ID="$(echo $RANDOM | md5sum 2>/dev/null | head -c12 || echo $RANDOM-$TIMESTAMP)"
LOCK_FILE="$LOCK_DIR/$LOCK_ID.$LOCK_TYPE.json"

LOCK_DATA="{\"lock_id\":\"$LOCK_ID\",\"lock_type\":\"$LOCK_TYPE\",\"owner\":\"$OWNER\",\"task\":\"$TASK\",\"project\":\"$PROJECT\",\"created_at\":\"$TIMESTAMP\"}"

if $DRY_RUN; then
  echo "$LOCK_DATA"
  exit 0
fi

echo "$LOCK_DATA" > "$LOCK_FILE"
echo "{\"lock_file\":\"$LOCK_FILE\",\"lock_type\":\"$LOCK_TYPE\",\"owner\":\"$OWNER\",\"task\":\"$TASK\"}"

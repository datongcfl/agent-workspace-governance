#!/usr/bin/env bash
# release_lock.sh — Release a coordination lock
# Usage: ./release_lock.sh --lock-file <path> --owner <name> [--dry-run]
set -euo pipefail

LOCK_FILE=""
OWNER=""
DRY_RUN=false

while [ $# -gt 0 ]; do
  case "$1" in
    --lock-file) shift; LOCK_FILE="$1";;
    --owner) shift; OWNER="$1";;
    --dry-run) DRY_RUN=true;;
  esac
  shift
done

if [ -z "$LOCK_FILE" ] || [ -z "$OWNER" ]; then
  echo '{"error":"Missing required params: --lock-file, --owner"}' >&2
  exit 1
fi

if [ ! -f "$LOCK_FILE" ]; then
  echo "{\"warning\":\"lock not found\",\"lock_file\":\"$LOCK_FILE\"}"
  exit 0
fi

# Verify owner
if command -v jq &>/dev/null; then
  FILE_OWNER=$(jq -r '.owner // ""' "$LOCK_FILE")
  if [ "$FILE_OWNER" != "$OWNER" ]; then
    echo "{\"error\":\"owner mismatch\",\"expected\":\"$OWNER\",\"actual\":\"$FILE_OWNER\"}" >&2
    exit 4
  fi
fi

if $DRY_RUN; then
  echo "{\"dry_run\":true,\"lock_file\":\"$LOCK_FILE\",\"owner\":\"$OWNER\"}"
  exit 0
fi

rm "$LOCK_FILE"
echo "{\"released\":\"$LOCK_FILE\",\"owner\":\"$OWNER\"}"

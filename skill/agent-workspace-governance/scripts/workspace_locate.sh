#!/usr/bin/env bash
# workspace_locate.sh — Find the formal workspace from WORKSPACE_HOME.json
# Usage: ./workspace_locate.sh [--start-path <path>] [--dry-run]
set -euo pipefail

START_PATH="${1:-$(pwd)}"
DRY_RUN=false
[[ "$*" == *--dry-run* ]] && DRY_RUN=true

if $DRY_RUN; then
  echo "{\"start_path\": \"$START_PATH\", \"dry_run\": true}"
  exit 0
fi

CURRENT="$(cd "$START_PATH" 2>/dev/null && pwd || echo "$START_PATH")"
while [ -n "$CURRENT" ]; do
  CANDIDATE="$CURRENT/WORKSPACE_HOME.json"
  if [ -f "$CANDIDATE" ]; then
    if command -v jq &>/dev/null; then
      ROOT=$(jq -r '.workspace_root // empty' "$CANDIDATE" 2>/dev/null)
      if [ -n "$ROOT" ] && [ -d "$ROOT" ]; then
        echo "{\"found\":true,\"home_file\":\"$CANDIDATE\",\"workspace_root\":\"$ROOT\"}"
        exit 0
      fi
    else
      ROOT=$(grep -o '"workspace_root"[[:space:]]*:[[:space:]]*"[^"]*"' "$CANDIDATE" 2>/dev/null | sed 's/.*"workspace_root"[[:space:]]*:[[:space:]]*"//;s/"//')
      if [ -n "$ROOT" ] && [ -d "$ROOT" ]; then
        echo "{\"found\":true,\"home_file\":\"$CANDIDATE\",\"workspace_root\":\"$ROOT\"}"
        exit 0
      fi
    fi
  fi
  PARENT="$(dirname "$CURRENT")"
  [ "$PARENT" = "$CURRENT" ] && break
  CURRENT="$PARENT"
done

echo "{\"found\":false,\"start_path\":\"$START_PATH\"}"
exit 1

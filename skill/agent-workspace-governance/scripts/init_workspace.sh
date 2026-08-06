#!/usr/bin/env bash
# init_workspace.sh — Create standard workspace directory structure
# Usage: ./init_workspace.sh --workspace-root <path> [--dry-run]
set -euo pipefail

WORKSPACE_ROOT=""
DRY_RUN=false

while [ $# -gt 0 ]; do
  case "$1" in
    --workspace-root|-w) shift; WORKSPACE_ROOT="$1";;
    --dry-run) DRY_RUN=true;;
  esac
  shift
done

if [ -z "$WORKSPACE_ROOT" ]; then
  echo '{"error":"--workspace-root is required"}' >&2
  exit 1
fi

mkdir -p "$WORKSPACE_ROOT"
DIRS="_inbox _tmp _logs _locks _backups _archive"

for d in $DIRS; do
  TARGET="$WORKSPACE_ROOT/$d"
  if $DRY_RUN; then
    echo "DRY-RUN create directory: $TARGET"
  else
    mkdir -p "$TARGET"
  fi
done

# Create protocol files if not exist
for f in WORKSPACE_REGISTRY.md WORKSPACE_PROTOCOL.md AGENTS.md; do
  TARGET="$WORKSPACE_ROOT/$f"
  if $DRY_RUN; then
    echo "DRY-RUN ensure file: $TARGET"
  elif [ ! -f "$TARGET" ]; then
    echo "# $f" > "$TARGET"
    echo "" >> "$TARGET"
    echo "Workspace root: $WORKSPACE_ROOT" >> "$TARGET"
  fi
done

echo "{\"workspace_root\":\"$WORKSPACE_ROOT\",\"directories\":[\"$DIRS\"],\"dry_run\":$DRY_RUN}"

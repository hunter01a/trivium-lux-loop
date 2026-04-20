#!/usr/bin/env bash
# new-task.sh — Generate the Executor prompt for a task file.
#
# Usage:
#   ./scripts/new-task.sh <slug> [previous-slug]
#
# The script assumes:
#   - docs/TASK-<slug>.md already exists (created by the Architect)
#   - CLAUDE.md is at the repo root
#   - If <previous-slug> is provided, its RPT-<previous-slug>-VERIFY.md is loaded as context

set -euo pipefail

SLUG="${1:-}"
PREV_SLUG="${2:-}"

if [[ -z "$SLUG" ]]; then
  echo "Usage: $0 <slug> [previous-slug]" >&2
  echo "Example: $0 fix-auth-jwt prev-task-slug" >&2
  exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
TASK_FILE="$REPO_ROOT/docs/TASK-$SLUG.md"

if [[ ! -f "$TASK_FILE" ]]; then
  echo "Error: $TASK_FILE not found." >&2
  echo "The Architect must produce this file first." >&2
  exit 1
fi

if [[ ! -f "$REPO_ROOT/CLAUDE.md" ]]; then
  echo "Warning: CLAUDE.md not found at repo root." >&2
  echo "Copy rules/CLAUDE.md.template to CLAUDE.md and customize it first." >&2
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Copy the prompt below into Claude Code (Sonnet recommended):"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

PROMPT="Read $REPO_ROOT/CLAUDE.md, "

if [[ -n "$PREV_SLUG" ]]; then
  PREV_VERIFY="docs/RPT-$PREV_SLUG-VERIFY.md"
  if [[ -f "$REPO_ROOT/$PREV_VERIFY" ]]; then
    PROMPT+="then read $PREV_VERIFY, "
  else
    echo "(Note: previous verify report $PREV_VERIFY not found — continuing without it)" >&2
  fi
fi

PROMPT+="then read docs/TASK-$SLUG.md.

Execute the subtasks in order. Stop between subtasks if context gets tight.

ONLY AFTER the requested subtasks are complete: scrutinize undocumented adjacent code for bonus findings. Never start bonus-hunting before primary work is done.

Tag findings: [FIXED] [TODO] [BONUS] [CRITICAL] [HIGH] [MEDIUM] [LOW].

Use compact format for the RPT file (see docs/compact-protocol.md).

Stop at 50% context left → write docs/RPT-$SLUG.md and stop."

echo "$PROMPT"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "After the session ends, run:"
echo "  ./scripts/start-audit.sh $SLUG"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

#!/usr/bin/env bash
# start-audit.sh — Generate the Auditor prompt for a completed Executor session.
#
# Usage:
#   ./scripts/start-audit.sh <slug>

set -euo pipefail

SLUG="${1:-}"

if [[ -z "$SLUG" ]]; then
  echo "Usage: $0 <slug>" >&2
  exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
RPT_FILE="$REPO_ROOT/docs/RPT-$SLUG.md"
TASK_FILE="$REPO_ROOT/docs/TASK-$SLUG.md"

if [[ ! -f "$RPT_FILE" ]]; then
  echo "Error: $RPT_FILE not found." >&2
  echo "The Executor must finish its session and write the report first." >&2
  exit 1
fi

if [[ ! -f "$TASK_FILE" ]]; then
  echo "Error: $TASK_FILE not found." >&2
  exit 1
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Start a FRESH Claude Code session (Opus 4.x recommended)"
echo "  and paste the prompt below:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

cat <<EOF
Read $REPO_ROOT/CLAUDE.md, then read docs/RPT-$SLUG.md, then read docs/TASK-$SLUG.md.

Verify every fix claimed in RPT-$SLUG.md. Use git diff, grep, and direct file reads — don't trust the report.

If you find bugs, regressions, or incomplete fixes, fix them now.

ONLY AFTER verification is complete: scrutinize undocumented adjacent code, related modules, call sites. Tag anything you find with [BONUS]. Never start bonus-hunting before the primary verification work is done.

Tag findings: [FIXED] [TODO] [BONUS] [CRITICAL] [HIGH] [MEDIUM] [LOW] [REGRESSION].

Also produce a "Rule candidates" section: any recurring patterns worth encoding as rules in CLAUDE.md, each with a VERIFY directive.

Use compact format for the RPT-VERIFY file (see docs/compact-protocol.md).

Stop at 40% context left → write docs/RPT-$SLUG-VERIFY.md and stop.
EOF

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Recommended command:"
echo "  claude --model claude-opus-4-7 --dangerously-skip-permissions"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

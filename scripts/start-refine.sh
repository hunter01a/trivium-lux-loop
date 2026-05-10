#!/usr/bin/env bash
#
# start-refine.sh — manual-mode launcher for the Refiner (P3, v0.3+).
#
# Usage:
#   ./scripts/start-refine.sh SESSION-ID

set -euo pipefail

SESSION_ID="${1:?session id required}"

if [[ ! -f "docs/${SESSION_ID}.md" ]]; then
  echo "docs/${SESSION_ID}.md not found" >&2
  exit 1
fi

if [[ ! -f ".reports/RPT-${SESSION_ID}-VERIFY.md" ]]; then
  echo "warning: .reports/RPT-${SESSION_ID}-VERIFY.md not found — has the Auditor run with PASSED?" >&2
  echo "         The Refiner only adds value AFTER the Auditor reports green." >&2
fi

mkdir -p .flags .reports

PROJECT_NAME="${PROJECT_NAME:-$(basename "$PWD")}"
WORKING_DIR="$PWD"

cat <<EOF
═══════════════════════════════════════════════════════════════════
PASTE THE FOLLOWING INTO A FRESH CLAUDE CODE SESSION (Sonnet ok)
═══════════════════════════════════════════════════════════════════

You are the Refiner agent for Trivium Lux Loop, pass 3 of 3:
  Project: $PROJECT_NAME
  Session: $SESSION_ID
  Working directory: $WORKING_DIR

Read prompts/p3-refiner.md and follow it strictly.

CRITICAL: you read ONLY:
  - docs/${SESSION_ID}.md
  - the codebase at HEAD, focused on files changed in this session
    (use \`git log --name-only -1\` to find them)

You do NOT read:
  - CLAUDE.md
  - docs/HINT-${SESSION_ID}.md
  - .reports/RPT-${SESSION_ID}.md
  - .reports/RPT-${SESSION_ID}-VERIFY.md
  - the git log beyond the latest commit
  - retired-rules.md

Write .reports/RPT-${SESSION_ID}-REFINE.md with refinement findings.
DO NOT MODIFY ANY FILE. Findings are recommendations, not commands.

When done:
  touch .flags/${SESSION_ID}-REFINE.done
  stat -c %s .reports/RPT-${SESSION_ID}-REFINE.md

Say "Refine done." and stop.

═══════════════════════════════════════════════════════════════════
EOF

#!/usr/bin/env bash
#
# start-audit.sh — manual-mode launcher for the Auditor (P2).
#
# Usage:
#   ./scripts/start-audit.sh SESSION-ID
#
# Prints the prompt to paste into a fresh Claude Code session.
# (We don't auto-launch in manual mode — the human pastes by design.)

set -euo pipefail

SESSION_ID="${1:?session id required (e.g. SESSION-AUTH-LOGIN)}"

if [[ ! -f "docs/${SESSION_ID}.md" ]]; then
  echo "docs/${SESSION_ID}.md not found" >&2
  exit 1
fi

if [[ ! -f ".reports/RPT-${SESSION_ID}.md" ]]; then
  echo "warning: .reports/RPT-${SESSION_ID}.md not found — has the Executor run yet?" >&2
fi

mkdir -p .flags .reports

PROJECT_NAME="${PROJECT_NAME:-$(basename "$PWD")}"
WORKING_DIR="$PWD"

cat <<EOF
═══════════════════════════════════════════════════════════════════
PASTE THE FOLLOWING INTO A FRESH CLAUDE CODE SESSION (Opus recommended)
═══════════════════════════════════════════════════════════════════

You are the Auditor agent for Trivium Lux Loop, verifying:
  Project: $PROJECT_NAME
  Session: $SESSION_ID
  Working directory: $WORKING_DIR

Read prompts/auditor.md and follow it for SESSION $SESSION_ID.

Specifically:
  1. Read CLAUDE.md, docs/${SESSION_ID}.md, docs/HINT-${SESSION_ID}.md
  2. Read .reports/RPT-${SESSION_ID}.md
  3. Run \`git diff\` for the commits in this session, read each changed file
  4. Run every smoke test in the Definition of Done
  5. Write .reports/RPT-${SESSION_ID}-VERIFY.md with PASSED or FAILED + DoD checklist + any issues
  6. Then run:
       touch .flags/${SESSION_ID}-VERIFY.done
       stat -c %s .reports/RPT-${SESSION_ID}-VERIFY.md
  7. Say "Audit done." and stop.

Do NOT silently fix any issue. Document, return verdict, stop.

═══════════════════════════════════════════════════════════════════
EOF

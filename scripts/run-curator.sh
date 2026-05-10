#!/usr/bin/env bash
#
# run-curator.sh — launches the Curator agent off-loop.
#
# Usage:
#   ./scripts/run-curator.sh
#
# The Curator reads CLAUDE.md and produces:
#   - CLAUDE.md.proposed
#   - retired-rules.md.proposed
#
# YOU review the .proposed files manually, then accept or reject.
# This script does NOT auto-apply the proposal.

set -euo pipefail

if [[ ! -f CLAUDE.md ]]; then
  echo "CLAUDE.md not found — Curator has nothing to prune" >&2
  exit 1
fi

mkdir -p .flags

PROJECT_NAME="${PROJECT_NAME:-$(basename "$PWD")}"
WORKING_DIR="$PWD"
DATE=$(date +%Y-%m-%d)

# Pre-create retired-rules.md if it doesn't exist (Curator appends, doesn't create)
if [[ ! -f retired-rules.md ]]; then
  cat > retired-rules.md <<RR
# Retired Rules

Rules retired by the Curator over time. Append-only history.

---
RR
fi

cat <<EOF
═══════════════════════════════════════════════════════════════════
PASTE THE FOLLOWING INTO A FRESH CLAUDE CODE SESSION (Sonnet)
═══════════════════════════════════════════════════════════════════

You are the Curator agent for Trivium Lux Loop, off-loop pass:
  Project: $PROJECT_NAME
  Working directory: $WORKING_DIR
  Today's date: $DATE

Read prompts/curator.md and follow it strictly.

You do NOT modify CLAUDE.md or retired-rules.md in place.
You write CLAUDE.md.proposed and retired-rules.md.proposed.

Be conservative: when in doubt, KEEP. Never retire a rule younger than 30 days.

When done:
  touch .flags/CURATOR-${DATE}.done
  stat -c %s CLAUDE.md.proposed retired-rules.md.proposed

Say "Curator done. Review .proposed files." and stop.

═══════════════════════════════════════════════════════════════════

After the Curator finishes, review:

  git diff --no-index CLAUDE.md CLAUDE.md.proposed
  git diff --no-index retired-rules.md retired-rules.md.proposed

Accept (atomic):
  mv CLAUDE.md.proposed CLAUDE.md
  mv retired-rules.md.proposed retired-rules.md
  git add CLAUDE.md retired-rules.md
  git commit -m "chore: curator prune"

Reject:
  rm CLAUDE.md.proposed retired-rules.md.proposed
EOF

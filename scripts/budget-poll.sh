#!/usr/bin/env bash
#
# budget-poll.sh — manual-mode context budget watchdog.
#
# Usage:
#   ./scripts/budget-poll.sh [THRESHOLD_PCT]
#
# Default threshold: 50%. Use 40 for Opus.
# Run in a separate tmux pane while you work in Claude Code.
# Loud-prints when context_used_pct in ~/.claude/status.json crosses threshold.

set -euo pipefail

THRESHOLD="${1:-50}"
STATUS="${HOME}/.claude/status.json"

echo "Polling context budget (threshold: ${THRESHOLD}%)"
echo "Press Ctrl-C to stop."
echo

LAST_PCT=-1
ALERTED=0

while true; do
  if [[ -f "$STATUS" ]]; then
    PCT=$(python3 -c "
import json
try:
    with open('$STATUS') as f:
        d=json.load(f)
    print(int(d.get('context_used_pct', 0)))
except Exception:
    print(0)
" 2>/dev/null || echo 0)

    if (( PCT != LAST_PCT )); then
      printf '\r[%s]  context: %3d%%  (threshold %d%%)' "$(date +%H:%M:%S)" "$PCT" "$THRESHOLD"
      LAST_PCT=$PCT
    fi

    if (( PCT >= THRESHOLD )) && (( ALERTED == 0 )); then
      echo
      echo
      printf '\033[1;31m'
      echo "═══════════════════════════════════════════════════════════════════"
      echo "  ⚠  CONTEXT BUDGET CROSSED (${PCT}% >= ${THRESHOLD}%)"
      echo "═══════════════════════════════════════════════════════════════════"
      echo "  STOP STARTING NEW WORK."
      echo "  WRITE THE SESSION REPORT FIRST."
      echo "  Then commit. Then exit."
      echo "═══════════════════════════════════════════════════════════════════"
      printf '\033[0m'
      ALERTED=1
      # Try to ring the terminal bell
      printf '\a'
    fi

    if (( PCT < THRESHOLD - 10 )); then
      ALERTED=0   # reset for next session
    fi
  else
    printf '\r[%s]  status.json not found yet (Claude Code not started?)' "$(date +%H:%M:%S)"
  fi

  sleep 5
done

#!/usr/bin/env bash
#
# watcher.sh — companion to pilot.sh. Monitors one Worker session.
#
# Usage:
#   ./scripts/watcher.sh SESSION_ID WORKER_TMUX_SESSION TIMEOUT_MIN [BUDGET_PCT]
#
# Polls every 10 seconds:
#   - Has .flags/{SESSION_ID}.done been touched?
#   - Is .reports/RPT-{SESSION_ID}.md ≥ 1000 bytes?
#   - Has Claude Code's status.json crossed the context budget threshold?
#   - Has the timeout elapsed?
#
# On clean completion: kills the Worker tmux session, exits 0.
# On budget overrun: sends SIGUSR2 to the Worker (Claude Code traps as
#   "write partial report and exit cleanly"), waits up to 90s for partial
#   report, then kills the Worker, exits 2.
# On timeout: kills the Worker, exits 3.
#
# Notes:
#   - We poll the FILESYSTEM, never the tmux pane buffer (see lessons.md L1).
#   - Both conditions (flag + report size) must hold for completion.

set -euo pipefail

SESSION_ID="${1:?session id required}"
WORKER="${2:?worker tmux session name required}"
TIMEOUT_MIN="${3:-30}"
BUDGET_PCT="${4:-50}"   # 50 default, drop to 40 for Opus

POLL_INTERVAL=10
MIN_REPORT_SIZE=1000

FLAG=".flags/${SESSION_ID}.done"
REPORT=".reports/RPT-${SESSION_ID}.md"
STATUS_FILE="${HOME}/.claude/status.json"

START=$(date +%s)
DEADLINE=$(( START + TIMEOUT_MIN * 60 ))

log() {
  printf '[watcher %s] %s\n' "$SESSION_ID" "$*"
}

log "watching: timeout=${TIMEOUT_MIN}m budget=${BUDGET_PCT}%"

while true; do

  # 1. Worker tmux still alive?
  if ! tmux has-session -t "$WORKER" 2>/dev/null; then
    log "worker tmux session ended unexpectedly"
    if [[ -f "$FLAG" && -f "$REPORT" ]] && (( $(stat -c %s "$REPORT") >= MIN_REPORT_SIZE )); then
      log "✓ but flag + report look good — counting as complete"
      exit 0
    fi
    log "✗ worker died without producing complete output"
    exit 4
  fi

  # 2. Completion check (FILESYSTEM only, never pane buffer)
  if [[ -f "$FLAG" ]]; then
    if [[ -f "$REPORT" ]]; then
      SIZE=$(stat -c %s "$REPORT")
      if (( SIZE >= MIN_REPORT_SIZE )); then
        log "✓ complete (report ${SIZE}b ≥ ${MIN_REPORT_SIZE})"
        # Give the worker a few seconds to finish whatever it was doing
        sleep 3
        tmux kill-session -t "$WORKER" 2>/dev/null || true
        exit 0
      else
        # flag set but report too small — keep polling, this is unusual
        log "  flag set, report only ${SIZE}b, waiting for more"
      fi
    else
      log "  flag set but report file missing, waiting"
    fi
  fi

  # 3. Context budget check
  if [[ -f "$STATUS_FILE" ]]; then
    USED_PCT=$(python3 -c "
import json,sys
try:
    with open('$STATUS_FILE') as f:
        d=json.load(f)
    print(int(d.get('context_used_pct', 0)))
except Exception:
    print(0)
")
    if (( USED_PCT >= BUDGET_PCT )); then
      log "  context at ${USED_PCT}% ≥ budget ${BUDGET_PCT}%, sending SIGUSR2 to worker"
      # SIGUSR2 → claude traps as "write partial report and exit"
      # Find the claude PID inside the tmux session
      CLAUDE_PID=$(tmux list-panes -t "$WORKER" -F '#{pane_pid}' 2>/dev/null | head -1)
      if [[ -n "$CLAUDE_PID" ]]; then
        # Send to children of the tmux pane (claude itself)
        pkill -USR2 -P "$CLAUDE_PID" 2>/dev/null || true
      fi

      # Wait up to 90s for partial report
      WAIT_DEADLINE=$(( $(date +%s) + 90 ))
      while (( $(date +%s) < WAIT_DEADLINE )); do
        if [[ -f "$REPORT" ]] && (( $(stat -c %s "$REPORT") >= MIN_REPORT_SIZE )); then
          log "  partial report written (${SIZE}b), killing worker, signaling pilot to split"
          tmux kill-session -t "$WORKER" 2>/dev/null || true
          exit 2  # Pilot will read this exit code as "needs split"
        fi
        sleep 5
      done

      log "  worker did not produce partial report after SIGUSR2 + 90s"
      tmux kill-session -t "$WORKER" 2>/dev/null || true
      exit 5
    fi
  fi

  # 4. Timeout check
  NOW=$(date +%s)
  if (( NOW > DEADLINE )); then
    log "✗ timeout (${TIMEOUT_MIN}m elapsed)"
    tmux kill-session -t "$WORKER" 2>/dev/null || true
    exit 3
  fi

  sleep "$POLL_INTERVAL"
done

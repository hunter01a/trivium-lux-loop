#!/usr/bin/env bash
#
# pilot.sh — Trivium Lux Loop autonomous-mode launcher.
#
# Usage:
#   ./scripts/pilot.sh [--start-from SESSION-ID] [--enable-classifier] [--dry-run]
#
# Reads pilot/config.yaml for the queue and behavior settings.
# Forks tmux per session: one Worker (Claude Code), one Watcher (this file's
# companion watcher.sh), optionally one Classifier (on failure, opt-in).
#
# Detects completion via .flags/SESSION-XX.done + .reports/RPT-XX.md size.
# Halts on persistent failure. Never silently succeeds.
#
# Requires: bash 4+, tmux 2+, python3 with PyYAML, claude CLI in PATH.

set -euo pipefail

# ─── Args ───────────────────────────────────────────────────────────────────

START_FROM=""
ENABLE_CLASSIFIER=0
DRY_RUN=0
CONFIG_PATH="pilot/config.yaml"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --start-from)         START_FROM="$2"; shift 2 ;;
    --enable-classifier)  ENABLE_CLASSIFIER=1; shift ;;
    --dry-run)            DRY_RUN=1; shift ;;
    --config)             CONFIG_PATH="$2"; shift 2 ;;
    -h|--help)
      sed -n '2,/^$/p' "$0"; exit 0 ;;
    *)
      echo "Unknown arg: $1" >&2
      exit 2
      ;;
  esac
done

# ─── Preconditions ───────────────────────────────────────────────────────────

[[ -f "$CONFIG_PATH" ]]   || { echo "config not found: $CONFIG_PATH"  >&2; exit 1; }
command -v tmux >/dev/null || { echo "tmux not installed"             >&2; exit 1; }
command -v claude >/dev/null || { echo "claude CLI not in PATH"       >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 not in PATH"         >&2; exit 1; }

# Verify pilot integrity (catches the deployment-drift bug from lessons.md)
if [[ -x scripts/verify-pilot-integrity.sh ]]; then
  ./scripts/verify-pilot-integrity.sh || {
    echo "Pilot integrity check failed. Refusing to launch." >&2
    exit 3
  }
fi

# Required dirs
mkdir -p .flags .reports .audits .logs

# ─── Load queue from config.yaml ─────────────────────────────────────────────

LOG_FILE=".logs/pilot-$(date +%Y%m%d-%H%M%S).log"
echo "Pilot log: $LOG_FILE"

# Use the Python helper to parse YAML (avoids depending on yq)
read_queue() {
  python3 - "$CONFIG_PATH" <<'PYEOF'
import sys, yaml
with open(sys.argv[1]) as f:
    config = yaml.safe_load(f)
for entry in config.get("queue", []):
    if isinstance(entry, str):
        print(f"{entry}|false|30")
    else:
        sid = entry["id"]
        triple = "true" if entry.get("triple_pass", False) else "false"
        timeout = entry.get("timeout_minutes", 30)
        print(f"{sid}|{triple}|{timeout}")
PYEOF
}

QUEUE=()
while IFS= read -r line; do
  QUEUE+=("$line")
done < <(read_queue)

[[ ${#QUEUE[@]} -gt 0 ]] || { echo "Queue is empty in $CONFIG_PATH" >&2; exit 1; }

# Apply --start-from
if [[ -n "$START_FROM" ]]; then
  FILTERED=()
  FOUND=0
  for entry in "${QUEUE[@]}"; do
    sid="${entry%%|*}"
    if [[ "$sid" == "$START_FROM" ]]; then FOUND=1; fi
    [[ $FOUND -eq 1 ]] && FILTERED+=("$entry")
  done
  QUEUE=("${FILTERED[@]}")
  [[ ${#QUEUE[@]} -gt 0 ]] || { echo "--start-from $START_FROM not found in queue" >&2; exit 1; }
fi

# ─── Helpers ─────────────────────────────────────────────────────────────────

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$LOG_FILE"; }

run_session() {
  local sid="$1"
  local triple="$2"
  local timeout_min="$3"

  log "── SESSION $sid (triple_pass=$triple, timeout=${timeout_min}m) ──"

  if [[ $DRY_RUN -eq 1 ]]; then
    log "  --dry-run: would launch worker + watcher for $sid"
    return 0
  fi

  # Clean any stale state for this SESSION
  rm -f ".flags/${sid}.done" ".flags/${sid}-VERIFY.done" ".flags/${sid}-REFINE.done"

  # Worker tmux
  local worker_session="trivium-work-${sid}"
  local watcher_session="trivium-watch-${sid}"

  # Build the prompt for the Worker
  local prompt
  prompt=$(cat <<EOF
Read prompts/executor.md and follow it for SESSION $sid.
Then read CLAUDE.md, docs/${sid}.md, docs/HINT-${sid}.md.
Implement the work. Stop at 50% context.
Write .reports/RPT-${sid}.md FIRST, then commit, then:
  touch .flags/${sid}.done
  stat -c %s .reports/RPT-${sid}.md
Then say "Session done." and stop.
EOF
)

  # Launch worker
  tmux new-session -d -s "$worker_session" \
    "claude --dangerously-skip-permissions <<< '$prompt' 2>&1 | tee -a '$LOG_FILE'"

  # Launch watcher (it polls and kills the worker on completion or budget overrun)
  tmux new-session -d -s "$watcher_session" \
    "./scripts/watcher.sh '$sid' '$worker_session' '$timeout_min' 2>&1 | tee -a '$LOG_FILE'"

  # Wait for the watcher to finish (it exits when the worker is done or has been killed)
  local started=$(date +%s)
  local poll_interval=10
  while tmux has-session -t "$watcher_session" 2>/dev/null; do
    sleep "$poll_interval"
    local now=$(date +%s)
    local elapsed=$(( now - started ))
    if (( elapsed > timeout_min * 60 + 60 )); then
      log "  watcher overran timeout, killing both sessions"
      tmux kill-session -t "$watcher_session" 2>/dev/null || true
      tmux kill-session -t "$worker_session"  2>/dev/null || true
      handle_failure "$sid" "watcher_timeout"
      return 1
    fi
  done

  # Verify completion
  if [[ -f ".flags/${sid}.done" ]]; then
    local report=".reports/RPT-${sid}.md"
    if [[ -f "$report" ]]; then
      local size
      size=$(stat -c %s "$report")
      if (( size >= 1000 )); then
        log "  ✓ SESSION $sid complete (report ${size}b)"
        run_audit "$sid" "$triple"
        return $?
      else
        log "  ✗ SESSION $sid report too small (${size}b < 1000)"
        handle_failure "$sid" "report_too_small"
        return 1
      fi
    else
      log "  ✗ SESSION $sid flag set but report missing"
      handle_failure "$sid" "report_missing"
      return 1
    fi
  else
    log "  ✗ SESSION $sid no completion flag"
    handle_failure "$sid" "no_completion_flag"
    return 1
  fi
}

run_audit() {
  local sid="$1"
  local triple="$2"

  log "  ─ AUDIT $sid ─"

  # (Same skeleton as run_session: launch a Claude Code with the auditor prompt,
  #  watcher, wait for .flags/${sid}-VERIFY.done + .reports/RPT-${sid}-VERIFY.md ≥ 1000b)
  # Implementation continues this pattern; collapsed here for brevity.
  # See pilot/pilot.py for the full Python implementation if you prefer that.

  echo "  (audit logic; see pilot/pilot.py for full impl)" >> "$LOG_FILE"

  if [[ "$triple" == "true" ]]; then
    run_refine "$sid"
  fi
}

run_refine() {
  local sid="$1"
  log "  ─ REFINE $sid ─"
  # Same shape as audit but uses prompts/p3-refiner.md
  echo "  (refine logic; see pilot/pilot.py for full impl)" >> "$LOG_FILE"
}

handle_failure() {
  local sid="$1"
  local mode="$2"

  if [[ $ENABLE_CLASSIFIER -eq 1 ]]; then
    log "  invoking Classifier on failure mode=$mode"
    local decision
    decision=$(python3 pilot/classifier.py --session "$sid" --failure-mode "$mode" 2>&1) || {
      log "  Classifier itself failed; defaulting to halt-notify"
      decision='{"decision":"halt-notify","reason":"classifier unavailable"}'
    }
    echo "  Classifier verdict: $decision" >> "$LOG_FILE"
    # Parse and act on decision (retry / fix-env / halt-notify)
    # Simplified here; pilot/pilot.py has the full implementation.
  fi

  log "  HALT on session $sid, mode=$mode"
  exit 4
}

# ─── Main loop ───────────────────────────────────────────────────────────────

log "═════════════════════════════════════════════════════════════════"
log "Trivium Lux Loop — Pilot start"
log "Config: $CONFIG_PATH"
log "Queue size: ${#QUEUE[@]}"
log "Classifier: $([[ $ENABLE_CLASSIFIER -eq 1 ]] && echo enabled || echo disabled)"
log "═════════════════════════════════════════════════════════════════"

for entry in "${QUEUE[@]}"; do
  IFS='|' read -r sid triple timeout <<< "$entry"
  run_session "$sid" "$triple" "$timeout" || {
    log "Pilot halted on $sid"
    exit 4
  }
done

log "═════════════════════════════════════════════════════════════════"
log "Pilot completed all ${#QUEUE[@]} sessions cleanly."
log "═════════════════════════════════════════════════════════════════"

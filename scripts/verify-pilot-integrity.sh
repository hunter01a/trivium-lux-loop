#!/usr/bin/env bash
#
# verify-pilot-integrity.sh — pre-flight check for autonomous mode.
#
# This script exists because of Lesson 2 in docs/lessons.md (deployment drift):
# a fix that exists in source but doesn't actually run because the patched file
# never got deployed, or never re-imported.
#
# Run this BEFORE every Pilot launch. It refuses to pass if any of:
#   - pilot.py is missing the file-flag detection logic (Lesson 1's fix)
#   - watcher.sh is missing the SIGUSR2 handling (budget overrun → split)
#   - The codebase doesn't import cleanly (catches recent broken patches)
#   - Required directories don't exist (.flags, .reports, .audits, .logs)
#   - tmux/python3/claude/git aren't on PATH
#
# Exit codes:
#   0 — all checks pass, safe to launch
#   non-zero — at least one check failed; don't launch

set -euo pipefail

PASS_COUNT=0
FAIL_COUNT=0

check() {
  local name="$1"
  local cmd="$2"
  if eval "$cmd" >/dev/null 2>&1; then
    printf '  ✓ %s\n' "$name"
    PASS_COUNT=$(( PASS_COUNT + 1 ))
    return 0
  else
    printf '  ✗ %s\n' "$name"
    FAIL_COUNT=$(( FAIL_COUNT + 1 ))
    return 1
  fi
}

echo "═══════════════════════════════════════════════════════════════════"
echo "Trivium Lux Loop — Pilot integrity verification"
echo "═══════════════════════════════════════════════════════════════════"
echo

echo "1. Required tools on PATH"
check "tmux installed"     "command -v tmux"
check "python3 installed"  "command -v python3"
check "git installed"      "command -v git"
check "claude CLI installed" "command -v claude"
check "PyYAML available"   "python3 -c 'import yaml'"

echo
echo "2. Required directories"
check ".flags/ exists"   "[[ -d .flags ]]"
check ".reports/ exists" "[[ -d .reports ]]"
check ".audits/ exists"  "[[ -d .audits ]]"
check ".logs/ exists"    "[[ -d .logs ]]"

echo
echo "3. Pilot files contain the post-Lesson-1 fix"

# The pilot.py / pilot.sh must use file-flag detection, not string-match on the pane
if [[ -f scripts/pilot.sh ]]; then
  check "pilot.sh references .flags/"           "grep -q '\.flags/' scripts/pilot.sh"
  check "pilot.sh has min report size check"    "grep -qE 'MIN_REPORT_SIZE|>= 1000' scripts/pilot.sh"
  # Ensure it's NOT using the buggy string-match
  if grep -qE 'COMPLETATA|SESSION COMPLETED' scripts/pilot.sh; then
    if ! grep -qE '#.*(do not|never).*string|ARCHIVED' scripts/pilot.sh; then
      printf '  ✗ pilot.sh contains "COMPLETATA"-style string match (Lesson 1 bug)\n'
      FAIL_COUNT=$(( FAIL_COUNT + 1 ))
    fi
  fi
fi

if [[ -f scripts/watcher.sh ]]; then
  check "watcher.sh polls filesystem"   "grep -qE 'FLAG=|REPORT=' scripts/watcher.sh"
  check "watcher.sh has SIGUSR2 path"   "grep -q 'SIGUSR2\|USR2' scripts/watcher.sh"
fi

if [[ -f pilot/pilot.py ]]; then
  check "pilot.py references .flags/"   "grep -q '\.flags/' pilot/pilot.py"
fi

echo
echo "4. Codebase imports cleanly"

# This catches the deployment-drift bug from Lesson 2: a patched file that
# doesn't parse will silently break gunicorn restart loops in production.
# We try common entrypoints; if your project uses a different one, edit below.

CODEBASE_OK=0
if [[ -f app/main.py ]]; then
  if python3 -c "from app.main import app" >/dev/null 2>&1; then
    printf '  ✓ app/main.py imports cleanly\n'
    PASS_COUNT=$(( PASS_COUNT + 1 ))
    CODEBASE_OK=1
  else
    printf '  ✗ app/main.py does NOT import cleanly (deployment-drift, Lesson 2)\n'
    FAIL_COUNT=$(( FAIL_COUNT + 1 ))
    CODEBASE_OK=1
  fi
fi
if [[ -f main.py && $CODEBASE_OK -eq 0 ]]; then
  if python3 -c "import main" >/dev/null 2>&1; then
    printf '  ✓ main.py imports cleanly\n'
    PASS_COUNT=$(( PASS_COUNT + 1 ))
    CODEBASE_OK=1
  else
    printf '  ✗ main.py does NOT import cleanly (deployment-drift, Lesson 2)\n'
    FAIL_COUNT=$(( FAIL_COUNT + 1 ))
    CODEBASE_OK=1
  fi
fi
if [[ $CODEBASE_OK -eq 0 ]]; then
  printf '  ⚠ no recognized Python entrypoint (app/main.py or main.py); skipping import check\n'
fi

echo
echo "5. Git state"
check "git working tree exists"   "git rev-parse --is-inside-work-tree"
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if [[ -z "$(git status --porcelain)" ]]; then
    printf '  ✓ git working tree clean\n'
    PASS_COUNT=$(( PASS_COUNT + 1 ))
  else
    printf '  ⚠ git working tree has uncommitted changes (not a hard failure but commit first)\n'
  fi
fi

echo
echo "═══════════════════════════════════════════════════════════════════"
echo "Result: $PASS_COUNT passed, $FAIL_COUNT failed"
echo "═══════════════════════════════════════════════════════════════════"

if (( FAIL_COUNT > 0 )); then
  echo
  echo "REFUSING TO LAUNCH. Fix the failures above and re-run."
  exit 1
fi

echo
echo "OK to launch."
exit 0

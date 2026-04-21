#!/usr/bin/env bash
# next.sh — Detect current workflow state and print the next prompt to run.
#
# Usage:
#   ./scripts/next.sh <slug>
#
# Reads docs/TASK-<slug>-PLAN.md to understand the block structure, then checks
# which RPT files already exist to determine which session to launch next
# (Executor on next block, or Auditor on last Executor output). Prints the
# ready-to-paste prompt for Claude Code plus the recommended launch command.

set -euo pipefail

SLUG="${1:-}"
if [[ -z "$SLUG" ]]; then
  echo "Usage: $0 <slug>" >&2
  exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
PLAN_FILE="$REPO_ROOT/docs/TASK-$SLUG-PLAN.md"

if [[ ! -f "$PLAN_FILE" ]]; then
  echo "Error: $PLAN_FILE not found." >&2
  echo "Run ./scripts/split-task.sh $SLUG first." >&2
  exit 1
fi

MODE=$(grep -m1 '^MODE:' "$PLAN_FILE" | awk '{print $2}')
BLOCKS=$(grep -m1 '^BLOCKS:' "$PLAN_FILE" | awk '{print $2}')

echo "Task: $SLUG"
echo "Mode: $MODE  |  Total blocks: $BLOCKS"
echo ""

# ---- Find the next action ----
# Strategy: iterate blocks 01..NN. For each, check if RPT exists, then if RPT-VERIFY exists.
# First missing file = next action.

NEXT_ACTION=""
NEXT_BLOCK=""

for i in $(seq 1 "$BLOCKS"); do
  BLOCK_NUM=$(printf "%02d" "$i")

  if [[ "$MODE" == "single" ]]; then
    RPT_FILE="$REPO_ROOT/docs/RPT-$SLUG.md"
    VERIFY_FILE="$REPO_ROOT/docs/RPT-$SLUG-VERIFY.md"
    TASK_FILE_REL="docs/TASK-$SLUG.md"
  else
    RPT_FILE="$REPO_ROOT/docs/RPT-$SLUG-$BLOCK_NUM.md"
    VERIFY_FILE="$REPO_ROOT/docs/RPT-$SLUG-$BLOCK_NUM-VERIFY.md"
    TASK_FILE_REL="docs/TASK-$SLUG-$BLOCK_NUM.md"
  fi

  if [[ ! -f "$RPT_FILE" ]]; then
    NEXT_ACTION="EXEC"
    NEXT_BLOCK="$BLOCK_NUM"
    NEXT_TASK_REL="$TASK_FILE_REL"
    break
  fi

  if [[ ! -f "$VERIFY_FILE" ]]; then
    NEXT_ACTION="AUDIT"
    NEXT_BLOCK="$BLOCK_NUM"
    NEXT_RPT_REL="$(realpath --relative-to="$REPO_ROOT" "$RPT_FILE")"
    NEXT_TASK_REL="$TASK_FILE_REL"
    break
  fi
done

# ---- All done ----
if [[ -z "$NEXT_ACTION" ]]; then
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "All $BLOCKS blocks complete (Executor + Auditor for each)."
  echo ""
  echo "Next step: consolidate results"
  echo "  ./scripts/finalize.sh $SLUG"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  exit 0
fi

# ---- Generate the prompt ----
if [[ "$NEXT_ACTION" == "EXEC" ]]; then
  echo "Next: EXECUTOR on block $NEXT_BLOCK"
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  Launch Claude Code (Sonnet) and paste:"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""

  PROMPT_PARTS="Read $REPO_ROOT/CLAUDE.md"

  # Include previous verify reports if they exist (compact context)
  if [[ "$MODE" == "block" ]]; then
    PREV_NUM=$((10#$NEXT_BLOCK - 1))
    if [[ $PREV_NUM -ge 1 ]]; then
      PREV_BLOCK=$(printf "%02d" "$PREV_NUM")
      PROMPT_PARTS="$PROMPT_PARTS, then read docs/RPT-$SLUG-$PREV_BLOCK-VERIFY.md for context of the previous block"
    fi
  fi

  PROMPT_PARTS="$PROMPT_PARTS, then read $NEXT_TASK_REL."

  cat <<EOF
$PROMPT_PARTS

Execute the subtasks in order. Stop between subtasks if context gets tight.

ONLY AFTER the requested subtasks are complete: scrutinize undocumented adjacent code for bonus findings. Never start bonus-hunting before primary work is done.

Tag findings: [FIXED] [TODO] [BONUS] [CRITICAL] [HIGH] [MEDIUM] [LOW].

Use compact format for the RPT file (see docs/compact-protocol.md).

Stop at 50% context left → write docs/RPT-$SLUG$([ "$MODE" == "block" ] && echo "-$NEXT_BLOCK").md and stop.
EOF

  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "Recommended command:"
  echo "  claude --dangerously-skip-permissions"
  echo ""
  echo "After the session ends, run: ./scripts/next.sh $SLUG"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

else
  # AUDIT
  echo "Next: AUDITOR on block $NEXT_BLOCK"
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  Launch FRESH Claude Code (Opus 4.x) and paste:"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""

  if [[ "$MODE" == "single" ]]; then
    RPT_REL="docs/RPT-$SLUG.md"
    VERIFY_OUT="docs/RPT-$SLUG-VERIFY.md"
  else
    RPT_REL="docs/RPT-$SLUG-$NEXT_BLOCK.md"
    VERIFY_OUT="docs/RPT-$SLUG-$NEXT_BLOCK-VERIFY.md"
  fi

  cat <<EOF
Read $REPO_ROOT/CLAUDE.md, then read $RPT_REL, then read $NEXT_TASK_REL.

Verify every fix claimed in $RPT_REL. Use git diff, grep, and direct file reads — don't trust the report.

If you find bugs, regressions, or incomplete fixes, fix them now.

ONLY AFTER verification is complete: scrutinize undocumented adjacent code, related modules, call sites. Tag anything you find with [BONUS]. Never start bonus-hunting before the primary verification work is done.

Tag findings: [FIXED] [TODO] [BONUS] [CRITICAL] [HIGH] [MEDIUM] [LOW] [REGRESSION].

Also produce a "Rule candidates" section: any recurring patterns worth encoding as rules in CLAUDE.md, each with a VERIFY directive.

Use compact format for the RPT-VERIFY file (see docs/compact-protocol.md).

Stop at 40% context left → write $VERIFY_OUT and stop.
EOF

  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "Recommended command:"
  echo "  claude --model claude-opus-4-7 --dangerously-skip-permissions"
  echo ""
  echo "After the session ends, run: ./scripts/next.sh $SLUG"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
fi

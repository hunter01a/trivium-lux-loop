#!/usr/bin/env bash
# finalize.sh — Consolidate all block reports into a single final summary.
#
# Usage:
#   ./scripts/finalize.sh <slug>
#
# After all Executor + Auditor sessions are complete for a block-mode task,
# this script stitches together a single RPT-<slug>-FINAL.md that aggregates:
#   - Summary tables from every block's RPT
#   - All findings (Executor) and verification results (Auditor)
#   - All [BONUS] findings across blocks
#   - All rule candidates proposed for CLAUDE.md

set -euo pipefail

SLUG="${1:-}"
if [[ -z "$SLUG" ]]; then
  echo "Usage: $0 <slug>" >&2
  exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
PLAN_FILE="$REPO_ROOT/docs/TASK-$SLUG-PLAN.md"
FINAL_FILE="$REPO_ROOT/docs/RPT-$SLUG-FINAL.md"

if [[ ! -f "$PLAN_FILE" ]]; then
  echo "Error: $PLAN_FILE not found." >&2
  exit 1
fi

MODE=$(grep -m1 '^MODE:' "$PLAN_FILE" | awk '{print $2}')
BLOCKS=$(grep -m1 '^BLOCKS:' "$PLAN_FILE" | awk '{print $2}')

# ---- Verify all blocks are complete ----
for i in $(seq 1 "$BLOCKS"); do
  BLOCK_NUM=$(printf "%02d" "$i")
  if [[ "$MODE" == "single" ]]; then
    RPT="$REPO_ROOT/docs/RPT-$SLUG.md"
    VERIFY="$REPO_ROOT/docs/RPT-$SLUG-VERIFY.md"
  else
    RPT="$REPO_ROOT/docs/RPT-$SLUG-$BLOCK_NUM.md"
    VERIFY="$REPO_ROOT/docs/RPT-$SLUG-$BLOCK_NUM-VERIFY.md"
  fi

  if [[ ! -f "$RPT" ]]; then
    echo "Error: $RPT missing. Not all blocks are complete." >&2
    echo "Run: ./scripts/next.sh $SLUG" >&2
    exit 1
  fi
  if [[ ! -f "$VERIFY" ]]; then
    echo "Error: $VERIFY missing. Auditor has not run on block $BLOCK_NUM." >&2
    echo "Run: ./scripts/next.sh $SLUG" >&2
    exit 1
  fi
done

# ---- Build the consolidated report ----
{
  echo "# RPT-FINAL: $SLUG"
  echo ""
  echo "**Consolidated report** for task \`$SLUG\`"
  echo "**Mode:** $MODE"
  echo "**Total blocks:** $BLOCKS"
  echo "**Generated:** $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo ""
  echo "---"
  echo ""
  echo "## Block-by-block summary"
  echo ""

  for i in $(seq 1 "$BLOCKS"); do
    BLOCK_NUM=$(printf "%02d" "$i")
    if [[ "$MODE" == "single" ]]; then
      RPT="$REPO_ROOT/docs/RPT-$SLUG.md"
      VERIFY="$REPO_ROOT/docs/RPT-$SLUG-VERIFY.md"
      LABEL="Single block"
    else
      RPT="$REPO_ROOT/docs/RPT-$SLUG-$BLOCK_NUM.md"
      VERIFY="$REPO_ROOT/docs/RPT-$SLUG-$BLOCK_NUM-VERIFY.md"
      LABEL="Block $BLOCK_NUM"
    fi

    echo "### $LABEL"
    echo ""
    echo "**Executor report:** \`$(realpath --relative-to="$REPO_ROOT" "$RPT")\`"
    echo "**Auditor verify:** \`$(realpath --relative-to="$REPO_ROOT" "$VERIFY")\`"
    echo ""
    echo "#### Executor summary"
    echo ""
    # Extract SUMMARY section or first 30 lines as a fallback
    awk '/^SUMMARY:/,/^$/' "$RPT" | head -30 || head -30 "$RPT"
    echo ""
    echo "#### Auditor verdict"
    echo ""
    awk '/Verification|STILL|claims/,/^$/' "$VERIFY" | head -30 || head -30 "$VERIFY"
    echo ""
    echo "---"
    echo ""
  done

  echo "## All [BONUS] findings"
  echo ""
  echo "Grep across all block reports for lines tagged [BONUS] or [B]:"
  echo ""
  echo '```'
  grep -H "\[BONUS\]\|\[B\]" "$REPO_ROOT/docs/RPT-$SLUG"*.md 2>/dev/null || echo "(none)"
  echo '```'
  echo ""
  echo "---"
  echo ""
  echo "## Rule candidates for CLAUDE.md"
  echo ""
  echo "Patterns flagged by Auditors as worth encoding as rules. Review each and decide whether to add to CLAUDE.md with a proper VERIFY directive."
  echo ""
  echo '```'
  grep -A 5 -H "Rule-candidate\|RULE-CANDIDATE\|Rule candidate" "$REPO_ROOT/docs/RPT-$SLUG"*-VERIFY.md 2>/dev/null || echo "(none proposed)"
  echo '```'
  echo ""
  echo "---"
  echo ""
  echo "## Status"
  echo ""
  echo "Task \`$SLUG\` complete. $BLOCKS block(s) executed and verified."
  echo "Review findings above, then commit the work with an appropriate message."

} > "$FINAL_FILE"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Consolidated report written: $FINAL_FILE"
echo ""
echo "Suggested next steps:"
echo "  1. Review: less $FINAL_FILE"
echo "  2. Act on rule candidates (if any): update CLAUDE.md"
echo "  3. Commit: git add -A && git commit -m 'complete: $SLUG'"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

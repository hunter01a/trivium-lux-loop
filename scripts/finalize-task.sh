#!/usr/bin/env bash
#
# finalize-task.sh — consolidates per-block reports into a single SESSION report.
#
# Usage:
#   ./scripts/finalize-task.sh SESSION-ID
#
# Looks for .reports/RPT-{SESSION_ID}-BLOCK-N.md and *-VERIFY.md files,
# concatenates them in order into .reports/RPT-{SESSION_ID}-FINAL.md,
# tags the latest commit with `block-mode-completed`.

set -euo pipefail

SESSION_ID="${1:?session id required}"
FINAL=".reports/RPT-${SESSION_ID}-FINAL.md"

mkdir -p .reports

BLOCKS=( $(ls -1 docs/${SESSION_ID}-BLOCK-*.md 2>/dev/null | sed 's|^docs/||;s|\.md$||') )
[[ ${#BLOCKS[@]} -gt 0 ]] || { echo "no blocks found for $SESSION_ID" >&2; exit 1; }

{
  echo "# RPT-${SESSION_ID}-FINAL (block-mode consolidation)"
  echo ""
  echo "Consolidates ${#BLOCKS[@]} blocks. Generated $(date '+%Y-%m-%d %H:%M:%S')."
  echo ""
  for b in "${BLOCKS[@]}"; do
    echo "---"
    echo ""
    echo "## $b"
    echo ""
    if [[ -f ".reports/RPT-${b}.md" ]]; then
      echo "### Executor report"
      echo ""
      cat ".reports/RPT-${b}.md"
      echo ""
    fi
    if [[ -f ".reports/RPT-${b}-VERIFY.md" ]]; then
      echo "### Verify report"
      echo ""
      cat ".reports/RPT-${b}-VERIFY.md"
      echo ""
    fi
    if [[ -f ".reports/RPT-${b}-REFINE.md" ]]; then
      echo "### Refine report"
      echo ""
      cat ".reports/RPT-${b}-REFINE.md"
      echo ""
    fi
  done
} > "$FINAL"

echo "Wrote: $FINAL"
echo "Size: $(stat -c %s "$FINAL") bytes"

# Tag the latest commit
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  TAG="block-mode-completed-${SESSION_ID}-$(date +%Y%m%d)"
  git tag -a "$TAG" -m "Block-mode SESSION ${SESSION_ID} consolidated"
  echo "Tagged HEAD as $TAG (push with: git push origin $TAG)"
fi

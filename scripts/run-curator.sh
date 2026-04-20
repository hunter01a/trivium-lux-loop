#!/usr/bin/env bash
# run-curator.sh — Trigger the Curator if CLAUDE.md exceeds the line threshold.
#
# Usage:
#   ./scripts/run-curator.sh           # checks threshold, prints prompt if triggered
#   ./scripts/run-curator.sh --force   # runs regardless of line count

set -euo pipefail

THRESHOLD=300
FORCE=0

for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --threshold=*) THRESHOLD="${arg#--threshold=}" ;;
    *) echo "Unknown arg: $arg" >&2; exit 1 ;;
  esac
done

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
CLAUDE_FILE="$REPO_ROOT/CLAUDE.md"

if [[ ! -f "$CLAUDE_FILE" ]]; then
  echo "Error: CLAUDE.md not found at $CLAUDE_FILE" >&2
  exit 1
fi

LINES=$(wc -l < "$CLAUDE_FILE")
TODAY=$(date +%Y-%m-%d)

echo "CLAUDE.md line count: $LINES (threshold: $THRESHOLD)"

if [[ $LINES -lt $THRESHOLD && $FORCE -eq 0 ]]; then
  echo ""
  echo "Below threshold — Curator not needed yet."
  echo "Re-run with --force to trigger anyway."
  exit 0
fi

if [[ $LINES -ge $THRESHOLD ]]; then
  echo "Above threshold — running Curator recommended."
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Start a FRESH Claude Code session (Sonnet) and paste:"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

cat <<EOF
Read $CLAUDE_FILE.

For each rule with an HTML-comment metadata header of the form <!-- RULE: ... | VERIFY: <command> -->, run the VERIFY command and determine whether the rule is still needed.

Produce docs/CURATOR-REPORT-$TODAY.md with three sections:

[STILL VALID] — rules to keep. For each: show the VERIFY command output and explain why the rule remains necessary.

[OBSOLETE] — candidates for retirement. For each: show the empty/passing VERIFY output, the rule text, and the ADDED date (must be >30 days ago to be eligible for retirement).

[UNCERTAIN] — rules where mechanical verification is ambiguous or missing. Suggest a manual check for each.

DO NOT modify CLAUDE.md yourself. The human approves retirements separately.

Also count evergreen rules (those without VERIFY: directives) and mention them at the top of the report — they are skipped by design.

Stop at 50% context left → write the report and stop.
EOF

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "After reviewing the report, run:"
echo "  ./scripts/retire-rules.sh <rule_id_1> <rule_id_2> ..."
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

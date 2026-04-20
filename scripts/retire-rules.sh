#!/usr/bin/env bash
# retire-rules.sh — Move approved rules from CLAUDE.md to rules/retired-rules.md.
#
# Usage:
#   ./scripts/retire-rules.sh <rule_id_1> <rule_id_2> ...
#
# Reads rule IDs from the HTML-comment metadata (RULE: <id>) and moves each
# matching rule block (metadata header + all following lines until the next
# empty line or next rule header) from CLAUDE.md to rules/retired-rules.md.

set -euo pipefail

if [[ $# -eq 0 ]]; then
  echo "Usage: $0 <rule_id_1> [rule_id_2] ..." >&2
  echo "Example: $0 jsonb_cast_psycopg2 full_name_column" >&2
  exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
CLAUDE_FILE="$REPO_ROOT/CLAUDE.md"
GRAVEYARD="$REPO_ROOT/rules/retired-rules.md"
TODAY=$(date +%Y-%m-%d)

if [[ ! -f "$CLAUDE_FILE" ]]; then
  echo "Error: $CLAUDE_FILE not found." >&2
  exit 1
fi

if [[ ! -f "$GRAVEYARD" ]]; then
  echo "Error: $GRAVEYARD not found." >&2
  echo "Copy rules/retired-rules.md.template to rules/retired-rules.md first." >&2
  exit 1
fi

BACKUP="$CLAUDE_FILE.bak.$(date +%s)"
cp "$CLAUDE_FILE" "$BACKUP"
echo "Backup saved to $BACKUP"

RETIRED_COUNT=0

for RULE_ID in "$@"; do
  echo ""
  echo "Processing rule: $RULE_ID"

  # Find the line with the RULE metadata for this id
  LINE_NUM=$(grep -n "<!-- RULE: $RULE_ID " "$CLAUDE_FILE" | head -1 | cut -d: -f1 || true)

  if [[ -z "$LINE_NUM" ]]; then
    echo "  Not found in CLAUDE.md — skipping."
    continue
  fi

  # Determine block end: next blank line after LINE_NUM, or EOF
  END_LINE=$(awk -v start="$LINE_NUM" 'NR>start && /^[[:space:]]*$/ {print NR; exit}' "$CLAUDE_FILE")
  if [[ -z "$END_LINE" ]]; then
    END_LINE=$(wc -l < "$CLAUDE_FILE")
  else
    END_LINE=$((END_LINE - 1))
  fi

  # Extract the block
  BLOCK=$(sed -n "${LINE_NUM},${END_LINE}p" "$CLAUDE_FILE")

  # Append to graveyard with retirement header
  {
    echo ""
    echo "<!-- RETIRED: $TODAY | REASON: Curator verified directive empty / approved by human -->"
    echo "$BLOCK"
  } >> "$GRAVEYARD"

  # Remove from CLAUDE.md
  sed -i.tmp "${LINE_NUM},${END_LINE}d" "$CLAUDE_FILE"
  rm -f "$CLAUDE_FILE.tmp"

  echo "  Retired (lines $LINE_NUM-$END_LINE moved to graveyard)"
  RETIRED_COUNT=$((RETIRED_COUNT + 1))
done

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Retired $RETIRED_COUNT rules."
echo "New CLAUDE.md line count: $(wc -l < "$CLAUDE_FILE")"
echo ""
echo "Review the changes:"
echo "  diff $BACKUP $CLAUDE_FILE"
echo ""
echo "Commit when satisfied:"
echo "  git add CLAUDE.md rules/retired-rules.md"
echo "  git commit -m \"chore: curator retired $RETIRED_COUNT obsolete rules\""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

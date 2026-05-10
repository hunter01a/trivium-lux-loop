#!/usr/bin/env bash
#
# split-task.sh — pre-split an oversized SESSION into self-contained blocks.
#
# Usage:
#   ./scripts/split-task.sh SESSION-ID
#
# Calls the Anthropic API (Sonnet) to split docs/SESSION-XX.md into:
#   docs/SESSION-XX-BLOCK-1.md
#   docs/SESSION-XX-BLOCK-2.md
#   ... (as many as needed)
#
# Each block is self-contained: own scope, own DoD, own smoke tests.
#
# Requires: ANTHROPIC_API_KEY in env or .env, curl, jq.

set -euo pipefail

SESSION_ID="${1:?session id required}"
SPEC="docs/${SESSION_ID}.md"

[[ -f "$SPEC" ]] || { echo "spec not found: $SPEC" >&2; exit 1; }

if [[ -z "${ANTHROPIC_API_KEY:-}" ]]; then
  if [[ -f .env ]]; then
    set -a; source .env; set +a
  fi
fi
[[ -n "${ANTHROPIC_API_KEY:-}" ]] || { echo "ANTHROPIC_API_KEY not set" >&2; exit 1; }
command -v curl >/dev/null || { echo "curl required" >&2; exit 1; }
command -v jq   >/dev/null || { echo "jq required"   >&2; exit 1; }

SPEC_CONTENT=$(cat "$SPEC")
SPEC_LINES=$(wc -l < "$SPEC")

echo "Splitting $SPEC ($SPEC_LINES lines)..."

PROMPT=$(cat <<EOF
You are splitting an oversized Trivium Lux Loop SESSION spec into 2-4 self-contained blocks.

Each block must:
  - Stand alone (own goal, own DoD, own smoke tests)
  - Be runnable in <= 50% of a Sonnet context (target ~150 lines spec)
  - Have a clear ordering: block N+1 depends on block N's commits but does NOT
    re-read block N's content beyond its verify report

Output JSON only, no preamble:

{
  "blocks": [
    {"id": "BLOCK-1", "title": "...", "spec": "<full markdown>"},
    {"id": "BLOCK-2", "title": "...", "spec": "<full markdown>"},
    ...
  ]
}

Original spec follows.
─────────────────────────────────────────────────────
$SPEC_CONTENT
EOF
)

RESPONSE=$(curl -sS https://api.anthropic.com/v1/messages \
  -H "x-api-key: $ANTHROPIC_API_KEY" \
  -H "anthropic-version: 2023-06-01" \
  -H "Content-Type: application/json" \
  -d "$(jq -n --arg prompt "$PROMPT" '{
    model: "claude-sonnet-4-20250514",
    max_tokens: 8000,
    messages: [{role: "user", content: $prompt}]
  }')")

TEXT=$(echo "$RESPONSE" | jq -r '.content[0].text')
[[ -n "$TEXT" && "$TEXT" != "null" ]] || {
  echo "API call failed:" >&2
  echo "$RESPONSE" >&2
  exit 2
}

# Strip code-fence if present
JSON=$(echo "$TEXT" | sed 's/^```json//;s/^```//;s/```$//' | sed '/^$/d')

# Parse and write blocks
echo "$JSON" | jq -c '.blocks[]' | while read -r block; do
  BID=$(echo "$block" | jq -r '.id')
  SPEC_TEXT=$(echo "$block" | jq -r '.spec')
  OUT="docs/${SESSION_ID}-${BID}.md"
  echo "  writing $OUT"
  printf '%s\n' "$SPEC_TEXT" > "$OUT"
done

echo
echo "Done. Run blocks in order:"
for b in docs/${SESSION_ID}-BLOCK-*.md; do
  echo "  - $b"
done
echo
echo "Each block runs as a normal SESSION (executor → auditor)."
echo "Then ./scripts/finalize-task.sh $SESSION_ID consolidates the reports."

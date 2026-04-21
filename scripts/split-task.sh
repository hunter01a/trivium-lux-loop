#!/usr/bin/env bash
# split-task.sh — Split a long TASK file into multiple self-contained blocks.
#
# Usage:
#   ./scripts/split-task.sh <slug>
#
# Reads docs/TASK-<slug>.md. If the file is above the threshold, calls the
# Anthropic API to split it into N logical blocks, each ~150 lines, respecting
# subtask boundaries. Writes docs/TASK-<slug>-01.md, -02.md, etc. plus a plan
# file docs/TASK-<slug>-PLAN.md that tracks execution state.
#
# Requires: ANTHROPIC_API_KEY environment variable, curl, jq.

set -euo pipefail

# ---- Configuration ----
LINE_THRESHOLD=250          # Files above this line count get split
TARGET_BLOCK_SIZE=150       # Target lines per block
MODEL="claude-sonnet-4-5"   # Cheap enough for a splitting task

# ---- Argument parsing ----
SLUG="${1:-}"
if [[ -z "$SLUG" ]]; then
  echo "Usage: $0 <slug>" >&2
  echo "Example: $0 subscriptions-schema" >&2
  exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
TASK_FILE="$REPO_ROOT/docs/TASK-$SLUG.md"
PLAN_FILE="$REPO_ROOT/docs/TASK-$SLUG-PLAN.md"

# ---- Pre-checks ----
if [[ ! -f "$TASK_FILE" ]]; then
  echo "Error: $TASK_FILE not found." >&2
  exit 1
fi

if [[ -z "${ANTHROPIC_API_KEY:-}" ]]; then
  echo "Error: ANTHROPIC_API_KEY not set in environment." >&2
  echo "Add it to ~/.bashrc then run: source ~/.bashrc" >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "Error: jq not installed. Install with: sudo apt install jq" >&2
  exit 1
fi

LINES=$(wc -l < "$TASK_FILE")
echo "TASK line count: $LINES (threshold: $LINE_THRESHOLD)"

# ---- Short task: no split needed ----
if [[ $LINES -lt $LINE_THRESHOLD ]]; then
  echo "Task is short enough for a single session. No split needed."
  cat > "$PLAN_FILE" <<EOF
TASK: $SLUG
MODE: single
BLOCKS: 1
STATE:
[PENDING] EXEC 01 → TASK-$SLUG.md
[PENDING] AUDIT 01 → verifies RPT-$SLUG.md

Run: ./scripts/next.sh $SLUG
EOF
  echo "Plan written: $PLAN_FILE"
  echo "Run: ./scripts/next.sh $SLUG"
  exit 0
fi

# ---- Long task: call API to split ----
NUM_BLOCKS=$(( (LINES + TARGET_BLOCK_SIZE - 1) / TARGET_BLOCK_SIZE ))
echo "Splitting into approximately $NUM_BLOCKS blocks of ~$TARGET_BLOCK_SIZE lines each..."

TASK_CONTENT=$(cat "$TASK_FILE")

# Build the API request
SYSTEM_PROMPT="You are a task-splitting assistant for the Trivium Lux Loop workflow. Your job is to split a long TASK markdown file into $NUM_BLOCKS self-contained execution blocks of approximately $TARGET_BLOCK_SIZE lines each. Rules: 1) Respect '## Subtask' boundaries — do not cut a subtask in half. 2) Each block must be self-contained and executable independently (but later blocks may depend on earlier ones being done). 3) Preserve the original header, goal, and prerequisites of the TASK in block 01 only. 4) Later blocks get a short recap header. 5) Output ONLY a JSON object with this exact shape: {\"blocks\":[{\"n\":1,\"content\":\"...markdown...\"},{\"n\":2,\"content\":\"...\"}]}. No prose, no explanation, no code fences."

USER_PROMPT="Split this TASK into $NUM_BLOCKS blocks. Return only the JSON as specified.

---ORIGINAL TASK---
$TASK_CONTENT"

# Compose JSON payload safely with jq
PAYLOAD=$(jq -n \
  --arg model "$MODEL" \
  --arg system "$SYSTEM_PROMPT" \
  --arg user "$USER_PROMPT" \
  '{
    model: $model,
    max_tokens: 8000,
    system: $system,
    messages: [{role: "user", content: $user}]
  }')

echo "Calling Anthropic API..."
RESPONSE=$(curl -sS https://api.anthropic.com/v1/messages \
  -H "x-api-key: $ANTHROPIC_API_KEY" \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d "$PAYLOAD")

# Extract the text response
TEXT=$(echo "$RESPONSE" | jq -r '.content[0].text // empty')

if [[ -z "$TEXT" ]]; then
  echo "Error: empty response from API. Full response:" >&2
  echo "$RESPONSE" >&2
  exit 1
fi

# Strip any accidental code fences the model may add despite instructions
CLEAN=$(echo "$TEXT" | sed -E 's/^```(json)?$//g; s/```$//g' | sed '/^$/d')

# Parse the JSON, extract each block, write to file
BLOCK_COUNT=$(echo "$CLEAN" | jq -r '.blocks | length')
echo "API returned $BLOCK_COUNT blocks."

if [[ $BLOCK_COUNT -lt 2 ]]; then
  echo "Error: API did not return multiple blocks. Response:" >&2
  echo "$CLEAN" >&2
  exit 1
fi

# Write each block to its own file
for i in $(seq 1 "$BLOCK_COUNT"); do
  IDX=$((i - 1))
  BLOCK_NUM=$(printf "%02d" "$i")
  BLOCK_CONTENT=$(echo "$CLEAN" | jq -r ".blocks[$IDX].content")
  BLOCK_FILE="$REPO_ROOT/docs/TASK-$SLUG-$BLOCK_NUM.md"
  echo "$BLOCK_CONTENT" > "$BLOCK_FILE"
  BLOCK_LINES=$(wc -l < "$BLOCK_FILE")
  echo "  Created: $(basename "$BLOCK_FILE") ($BLOCK_LINES lines)"
done

# Write the plan file
{
  echo "TASK: $SLUG"
  echo "MODE: block"
  echo "BLOCKS: $BLOCK_COUNT"
  echo "CREATED: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo ""
  echo "STATE:"
  for i in $(seq 1 "$BLOCK_COUNT"); do
    BLOCK_NUM=$(printf "%02d" "$i")
    echo "[PENDING] EXEC $BLOCK_NUM → TASK-$SLUG-$BLOCK_NUM.md"
    echo "[PENDING] AUDIT $BLOCK_NUM → verifies RPT-$SLUG-$BLOCK_NUM.md"
  done
  echo ""
  echo "Run: ./scripts/next.sh $SLUG"
} > "$PLAN_FILE"

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Split complete. $BLOCK_COUNT blocks created."
echo "Plan file: $PLAN_FILE"
echo ""
echo "Next step:"
echo "  ./scripts/next.sh $SLUG"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

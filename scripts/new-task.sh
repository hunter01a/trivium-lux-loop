#!/usr/bin/env bash
#
# new-task.sh — scaffolds a new SESSION spec + HINT file.
#
# Usage:
#   ./scripts/new-task.sh SESSION-NAME [--compact]
#
# Creates:
#   docs/SESSION-{NAME}.md       — placeholder spec for the Architect to fill in
#   docs/HINT-SESSION-{NAME}.md  — placeholder HINT for priorities/gotchas

set -euo pipefail

NAME="${1:?session name required (e.g. AUTH-LOGIN-JWT)}"
COMPACT=0

if [[ "${2:-}" == "--compact" ]]; then
  COMPACT=1
fi

# Normalize: uppercase, replace spaces/underscores with dashes
NAME=$(echo "$NAME" | tr '[:lower:]' '[:upper:]' | tr ' _' '--')
SID="SESSION-${NAME}"

SPEC="docs/${SID}.md"
HINT="docs/HINT-${SID}.md"

if [[ -f "$SPEC" || -f "$HINT" ]]; then
  echo "files already exist for $SID; refusing to overwrite" >&2
  exit 2
fi

mkdir -p docs

cat > "$SPEC" <<EOF
# $SID

**Goal:** (one sentence)

**Why:** (one paragraph; optional)

## Scope

- file 1: what changes
- file 2: what changes
- migration: yes/no, schema change
- tests: which to add

## Definition of Done

- [ ] DoD bullet 1 (with smoke test below)
- [ ] DoD bullet 2 (with smoke test below)

## Out of scope

- (things tempting but not part of this session)

## Dependencies

- (any prior SESSIONs that must be merged first)

## Smoke tests

\`\`\`bash
# Concrete commands the Auditor runs verbatim.
# Examples:
# curl -X POST http://localhost:5000/api/auth/login \
#   -H 'Content-Type: application/json' \
#   -d '{"email":"x@y.com","password":"..."}'
# psql \$DATABASE_URL -c "SELECT count(*) FROM users WHERE ..."
# pytest tests/test_auth_login.py -v
\`\`\`
EOF

cat > "$HINT" <<EOF
# HINT-$SID

## Priorities

1. (most important thing)
2. (next)
3. ...

## Gotchas

- (things that look like Y but aren't)
- (legacy field naming in this part of the schema)
- (don't run migration W without first running V)

## Anti-patterns to avoid

- (pattern A produces bug B; commit XYZ for prior incident)

## Conventions / examples

- (which library to use; example file to follow)
EOF

echo "Created:"
echo "  $SPEC"
echo "  $HINT"
echo
echo "Next: open both in your editor, fill in the placeholders, then run:"
echo "  - In claude.ai (Architect, Opus): paste the open prompt from prompts/architect.md"
echo "  - When the spec is final, hand it to the Executor:"
echo "      ./scripts/start-audit.sh ${SID}    # after Executor runs (manual mode)"

if [[ $COMPACT -eq 1 ]]; then
  cat <<EOF

NOTE: --compact was passed. The Executor and Auditor prompts will instruct
the agents to write reports using Compact Protocol (English keys + Chinese
values). See docs/compact-protocol.md.
EOF
fi

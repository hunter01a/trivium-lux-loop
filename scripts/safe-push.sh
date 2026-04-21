#!/usr/bin/env bash
# safe-push.sh — Pre-push security scan + git push to GitHub.
#
# Usage:
#   ./scripts/safe-push.sh "commit message"
#
# Scans the staging area and tracked files for common secret patterns
# (API keys, tokens, credentials). If any are found, REFUSES to push and
# shows the offending file+line. If clean, performs git commit + git push.

set -euo pipefail

COMMIT_MSG="${1:-}"
if [[ -z "$COMMIT_MSG" ]]; then
  echo "Usage: $0 \"commit message\"" >&2
  exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || { echo "Not in a git repo" >&2; exit 1; })"
cd "$REPO_ROOT"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Pre-push security scan"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# Patterns that should NEVER appear in a committed file
# Uses word-boundary anchors where possible to reduce false positives.
PATTERNS=(
  'sk-ant-api[0-9]+-'
  'ghp_[A-Za-z0-9]{30,}'
  'github_pat_[A-Za-z0-9_]{30,}'
  'AKIA[0-9A-Z]{16}'
  'sk_live_[A-Za-z0-9]{20,}'
  'rk_live_[A-Za-z0-9]{20,}'
  'whsec_[A-Za-z0-9]{20,}'
  'xoxb-[0-9A-Za-z-]{20,}'
  'AIza[0-9A-Za-z_-]{30,}'
)

FOUND_SECRETS=0

# Scan all tracked files (not the entire filesystem, just what git tracks)
for pattern in "${PATTERNS[@]}"; do
  if git ls-files | xargs -I {} grep -l -E "$pattern" {} 2>/dev/null; then
    echo "⚠️  Secret pattern matched: $pattern"
    echo ""
    git ls-files | xargs -I {} grep -n -E "$pattern" {} 2>/dev/null | head -5
    echo ""
    FOUND_SECRETS=1
  fi
done

# Also scan staged changes that aren't yet committed
if git diff --cached --name-only | head -1 >/dev/null 2>&1; then
  for pattern in "${PATTERNS[@]}"; do
    if git diff --cached -U0 | grep -E "^\+.*$pattern" >/dev/null 2>&1; then
      echo "⚠️  Staged change introduces secret: $pattern"
      git diff --cached -U0 | grep -E "^\+.*$pattern" | head -5
      echo ""
      FOUND_SECRETS=1
    fi
  done
fi

if [[ $FOUND_SECRETS -ne 0 ]]; then
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  PUSH ABORTED — secrets detected in tracked files."
  echo ""
  echo "  Remove the secret from the file, then re-run:"
  echo "    ./scripts/safe-push.sh \"commit message\""
  echo ""
  echo "  If the secret was already committed in history, you need to"
  echo "  rewrite history with git filter-repo or BFG Repo-Cleaner,"
  echo "  AND revoke the secret immediately (consider it compromised)."
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  exit 1
fi

echo "✓ No secrets detected in tracked files."
echo ""

# Scan for files that shouldn't be tracked (e.g., .env)
DANGEROUS_FILES=$(git ls-files | grep -E '^\.env$|^\.env\.[^e]|\.key$|\.pem$|_rsa$|credentials\.json$' || true)
if [[ -n "$DANGEROUS_FILES" ]]; then
  echo "⚠️  Dangerous files are being tracked:"
  echo "$DANGEROUS_FILES"
  echo ""
  echo "These should be in .gitignore. Push aborted."
  exit 1
fi

echo "✓ No dangerous filenames tracked."
echo ""

# ---- Proceed with commit + push ----
echo "Staging changes..."
git add -A

if git diff --cached --quiet; then
  echo "Nothing to commit. Pushing existing commits (if any)..."
else
  echo "Committing: \"$COMMIT_MSG\""
  git commit -m "$COMMIT_MSG"
fi

echo ""
echo "Pushing to remote..."
git push

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "✓ Push complete."
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

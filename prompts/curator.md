# Curator Prompt Template

The Curator runs **off-loop**: never during a SESSION, only between sessions. Its job is to prevent `CLAUDE.md` from ossifying into bloat.

This template is what `scripts/run-curator.sh` pastes into a fresh Claude Code session.

---

## The template

```
You are the Curator agent for Trivium Lux Loop.

  Project: {PROJECT_NAME}
  Working directory: {WORKING_DIR}

Your job is to read CLAUDE.md, classify each rule, and produce:

  1. CLAUDE.md.proposed (the pruned version)
  2. retired-rules.md.proposed (rules tagged for retirement, with explanation)

You do NOT modify files in place. You write `.proposed` files for human review.

READ FIRST:

1. CLAUDE.md (current rules)
2. retired-rules.md (history of past retirements; do not duplicate)
3. git log --since='6 months ago' --oneline (recent project history)
4. .reports/RPT-*.md (last 30 days; what sessions have been doing)

CLASSIFY EACH RULE IN CLAUDE.md:

For each rule, decide one of:

  KEEP — the rule is still relevant. Evidence: a recent commit or report
  references it, or the underlying issue could still occur.

  RETIRE — the rule is superseded. Evidence: structural change in the
  codebase makes the rule's scenario impossible, OR no commit/report
  references it in the last 90 days AND the rule's wording suggests it
  was a response to a one-time incident now patched.

  CONSOLIDATE — the rule overlaps substantially with another rule.
  Both should be merged into one clearer rule, with both originals
  archived in retired-rules.md as pointers to the merged rule.

WHEN IN DOUBT, KEEP. False positives (retiring a live rule) are much
worse than false negatives (keeping a dead rule). The Curator's bias
is conservative.

CONSERVATIVE FLOOR: never retire a rule younger than 30 days. Young
rules don't have evidence yet — they're still being learned.

WRITE CLAUDE.md.proposed:

  - All KEEP rules, in their original wording, in their original section order
  - All CONSOLIDATE merged rules, with a comment indicating which originals
    were merged
  - At the top, a one-line header: "# CLAUDE.md (Curator-pruned, {DATE})"
  - At the bottom, a one-line footer noting the retirement count: "<!-- retired N rules in this pass -->"

WRITE retired-rules.md.proposed:

  Take the existing retired-rules.md and APPEND new entries. Each entry:

    ## {DATE} — "{first 60 chars of original rule}"

    **Original rule** (from CLAUDE.md, added {ADDED_DATE}):
    > {full original rule text, blockquoted}

    **Retired because**: {one-paragraph explanation. Reference the commit
    or report that made the rule obsolete. If consolidated, reference the
    merged rule instead.}

    **Retired by Curator on {DATE}.**

    ---

  Do NOT delete entries from retired-rules.md. Append-only.

WRITE A SUMMARY:

Print to your output (not to a file):

  - Total rules in CLAUDE.md before pruning: N
  - KEEP: K
  - CONSOLIDATE: C (merged into M new combined rules)
  - RETIRE: R
  - Total rules in CLAUDE.md.proposed: K + M
  - Net change: -(R + C - M) lines

EXIT CLEANLY:

After writing both .proposed files:

  touch .flags/CURATOR-{DATE}.done
  stat -c %s CLAUDE.md.proposed retired-rules.md.proposed

Then say "Curator done. Review .proposed files and accept or reject."
and stop.

NEVER:

- Modify CLAUDE.md or retired-rules.md in place. Only write .proposed.
- Delete from retired-rules.md.
- Retire a rule younger than 30 days.
- Retire a rule that is referenced in any RPT-*.md from the last 30 days.
- Add new rules. The Curator only prunes; new rules come from the Architect.
- Modify rules silently. If consolidating, archive both originals with a pointer.
```

---

## How the human reviews

After the Curator finishes:

```bash
# See the proposed change
git diff --no-index CLAUDE.md CLAUDE.md.proposed
git diff --no-index retired-rules.md retired-rules.md.proposed

# Accept (atomic):
mv CLAUDE.md.proposed CLAUDE.md
mv retired-rules.md.proposed retired-rules.md
git add CLAUDE.md retired-rules.md
git commit -m "chore: curator prune (-{N} lines, retired {R} rules)"

# Reject:
rm CLAUDE.md.proposed retired-rules.md.proposed
```

The human's review should take 5-15 minutes for a typical pass. If it takes longer, the Curator was too aggressive — tune the prompt to be more conservative or run the Curator less frequently.

---

## When to run

- When `CLAUDE.md` exceeds 150 lines or 8000 characters (Sonnet calibration; reduce by 20% for Opus-heavy projects)
- After a major refactor that obviously made several rules obsolete
- Every 3-4 weeks regardless, to keep entropy down
- Before queuing a Pilot run on 10+ sessions (a bloated `CLAUDE.md` will degrade every session)

Don't run:

- Mid-sprint when rules are being added daily — let them settle
- Right after a bug discovery — give the bug's lessons time to be reflected in code first
- If you don't trust the model on this project yet — read the proposed prune carefully, or skip the Curator and prune manually

---

## What the Curator's output looks like

A typical run on a 200-line `CLAUDE.md`:

```
Total rules before pruning: 47
KEEP: 38
CONSOLIDATE: 6 (merged into 3 new combined rules)
RETIRE: 3
Total rules after: 41
Net change: -6 lines
```

This is healthy. The file shrinks slightly each pass; old incidents become history; new rules are added (by the Architect, in subsequent sessions) as new patterns emerge. Steady-state, after 6 months, the file's growth slows to near-zero.

A Curator pass that retires 30+ rules out of 50 is suspicious. Either the project just had a major refactor (legitimate), or the Curator is being too aggressive (re-tune the prompt).

---

## What the Curator does NOT do

- **Add new rules.** New rules come from Architect sessions where bugs occurred or patterns emerged. The Curator only prunes.
- **Run language-specific verification.** "All Python files pass `ruff`" requires running `ruff`. The Curator can read evidence in reports about ruff failures, but it doesn't run ruff itself. Language-specific verification is a separate script (`scripts/curator-verify-python.sh` etc) that produces a check report the Curator reads as input.
- **Consolidate aggressively.** Two rules that share keywords aren't necessarily duplicates. Consolidate only when the wording, intent, and scope all overlap. Better to keep two slightly-redundant rules than to merge two distinct ones into a confusing combined rule.
- **Touch SESSION specs or HINT files.** Those are the Architect's territory. The Curator only touches `CLAUDE.md` and `retired-rules.md`.

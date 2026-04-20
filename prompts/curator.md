# Curator prompt template

The Curator runs in Claude Code, off the hot loop, on a schedule or on-demand. Its job is to keep `CLAUDE.md` lean by retiring rules whose underlying bugs are demonstrably fixed.

---

## When to invoke

Trigger the Curator when any of these is true:
- `CLAUDE.md` exceeds 300 lines (tune this threshold per project)
- More than 30 days since the last Curator run
- You notice Executor sessions "forgetting" rules — a sign that CLAUDE.md is too long to load fully

Don't run the Curator more often than weekly on a healthy project — it's diminishing returns.

---

## Canonical prompt structure

```
Read /path/to/CLAUDE.md. For each rule with a VERIFY directive, run the directive and determine whether the rule is still needed.

Produce docs/CURATOR-REPORT-<date>.md with three sections: [STILL VALID], [OBSOLETE], [UNCERTAIN].

For each rule in [OBSOLETE]:
- Show the VERIFY directive output (empty / no match)
- Quote the rule text
- Note when it was added (from the ADDED: metadata)

For each rule in [UNCERTAIN]:
- Explain why mechanical verification is inconclusive
- Suggest a manual check the human can do

DO NOT modify CLAUDE.md yourself. The human approves retirements before any file changes.

Stop at 50% context left → write the report and stop.
```

---

## What the Curator does, step by step

1. **Parse CLAUDE.md.** Split into rules, each identified by its `<!-- RULE: ... -->` metadata header. Rules without metadata are evergreen — leave them alone.

2. **Execute each VERIFY directive.** These are shell commands like `grep ":param::jsonb" backend/` or `pytest tests/auth/test_jwt.py`. The output tells the Curator whether the underlying bug is still present.

3. **Classify each rule:**
   - `[STILL VALID]` — VERIFY directive finds evidence the issue could recur (grep finds the pattern, test fails if the fix is removed, etc.)
   - `[OBSOLETE]` — VERIFY directive returns empty/passing, AND the rule has been in place for more than 30 days (young rules aren't retired yet — the bug might resurface before the code path is stable)
   - `[UNCERTAIN]` — the VERIFY directive is ambiguous, or the rule doesn't have one

4. **Write the report.** No file edits yet. The human reviews, then approves retirements interactively.

5. **After human approval** (separate session or manual edit): move retired rules to `rules/retired-rules.md` with a retirement date and reason, then delete them from `CLAUDE.md`.

---

## Curator report template

```markdown
# CURATOR REPORT: <YYYY-MM-DD>

**CLAUDE.md line count:** <N> lines (previous: <N>)
**Rules analyzed:** <N>
**Rules with VERIFY directives:** <N>
**Evergreen rules (no VERIFY, skipped):** <N>

---

## [STILL VALID] — keep in CLAUDE.md

### RULE: <rule_id>
- **Added:** <date>
- **VERIFY directive:** `grep ":param::jsonb" backend/`
- **Output:** 3 matches in `backend/models/product.py`
- **Verdict:** Bug pattern still present. Keep rule.

<repeat for each valid rule>

---

## [OBSOLETE] — candidates for retirement

### RULE: <rule_id>
- **Added:** <date> (>30 days ago, eligible for retirement)
- **VERIFY directive:** `grep "old_pattern" src/`
- **Output:** 0 matches
- **Rule text:** "Use X instead of Y because Z"
- **Retirement rationale:** Pattern has been absent from the codebase for <N> days. All call sites have been migrated.
- **Recommended action:** Move to retired-rules.md

<repeat for each obsolete rule>

---

## [UNCERTAIN] — need human judgment

### RULE: <rule_id>
- **Added:** <date>
- **VERIFY directive:** `<directive>` (not defined / ambiguous output)
- **Rule text:** "<text>"
- **Why uncertain:** <explanation>
- **Suggested manual check:** <what the human should look at>

<repeat>

---

## Summary

- Recommend retiring: <N> rules → will shrink CLAUDE.md by ~<N> lines
- Recommend keeping: <N> rules
- Need human review: <N> rules

After your review, run `./scripts/retire-rules.sh <rule_id_1> <rule_id_2> ...` to move approved rules to the graveyard.
```

---

## Retirement protocol (what happens after human approval)

For each rule approved for retirement:

1. Extract the rule block (metadata comment + rule text) from `CLAUDE.md`
2. Append to `rules/retired-rules.md` with a retirement header:
   ```markdown
   <!-- RETIRED: <YYYY-MM-DD> | REASON: VERIFY directive empty for 30+ days -->
   <!-- RULE: jsonb_cast_psycopg2 | ADDED: 2026-03-15 | FROM: RPT-brain-7-verify.md | VERIFY: grep ":param::jsonb" backend/ -->
   - Use `CAST(:param AS jsonb)` instead of `:param::jsonb` — psycopg2 does not support PostgreSQL shorthand cast.
   ```
3. Remove the rule from `CLAUDE.md`
4. Commit: `chore: curator retired <N> obsolete rules (see CURATOR-REPORT-<date>.md)`

The graveyard grows append-only. Never delete from `retired-rules.md` — it's the archaeological record of what the codebase learned.

---

## Anti-patterns the Curator must avoid

- **Retiring rules that don't have a VERIFY directive.** If there's no mechanical way to verify, the Curator has no basis for retirement. Leave it for the human.
- **Retiring young rules.** Wait ≥30 days. New rules catch bugs that recur quickly — retiring them after a week loses the safety net.
- **Editing CLAUDE.md unilaterally.** The Curator *proposes*, the human *disposes*. Always.
- **Inventing new rules.** Rule creation is the Auditor's job (via "Rule candidates" in verify reports). The Curator only prunes.

# Curator protocol

The full design of the Curator — when, how, and what to do with edge cases.

---

## Why it exists

`CLAUDE.md` grows. Every useful Auditor session produces rule candidates; many of them get adopted. After a few months, the file has 500+ lines, and loading it at the start of every session burns significant context on rules that no longer apply.

The Curator's job is to **keep the signal-to-noise ratio high** by retiring rules whose underlying issues are demonstrably fixed.

---

## What makes a rule curatable

For the Curator to evaluate a rule, it needs to know how to *verify* whether the rule is still needed. That means rules must be structured.

### Required format

```markdown
<!-- RULE: <snake_case_id> | ADDED: <YYYY-MM-DD> | FROM: <source_rpt.md> | VERIFY: <shell_command> -->
- Rule text in plain English, one paragraph.
```

### Field meanings

- **`RULE:`** — unique identifier, snake_case, derived from the bug name or pattern. Used by `retire-rules.sh` to target specific rules.
- **`ADDED:`** — ISO date when the rule was introduced. Used to enforce the "don't retire young rules" policy.
- **`FROM:`** — the `RPT-*-VERIFY.md` where the rule was first proposed. Audit trail.
- **`VERIFY:`** — shell command the Curator runs to check whether the bug is still present. Must return non-empty output (or fail) if the rule is still relevant.

### Evergreen rules (no VERIFY)

Stylistic, architectural, or cultural rules that can't be verified mechanically don't get a VERIFY directive. The Curator skips them. Examples:

- "Prefer clarity over cleverness."
- "Stop at 50% context."
- "Every Executor session gets an Auditor session."

These belong in a separate "Evergreen principles" section of `CLAUDE.md`.

---

## Verification strategies

Different kinds of rules need different VERIFY directives:

### Pattern-presence rules

The rule says "don't use pattern X." VERIFY checks whether X exists in the codebase.

```
VERIFY: grep -r "bad_pattern" src/ --include="*.py"
```

**Retire when:** grep returns empty. No match means no place for the bug to live.

### Test-based rules

The rule exists because a specific test was failing or a specific bug had a regression test.

```
VERIFY: pytest tests/auth/test_jwt_refresh.py -q
```

**Retire when:** the test has existed and passed for 30+ days. The rule's job was to remind humans, and the test now guards it.

### Dependency-version rules

The rule says "current library version X has bug Y, work around it like Z."

```
VERIFY: pip show libname | grep "Version: 1\.2\."
```

**Retire when:** the library has been upgraded past the buggy version.

### Existence rules

The rule says "the `users` table has no `full_name` column, use `first_name || ' ' || last_name`."

```
VERIFY: psql -c "\d users" | grep "full_name"
```

**Retire when:** the column has been added (the workaround is no longer needed) — though you might add a *new* rule at this point about using the column.

---

## The 30-day minimum

No rule is retired within 30 days of being added. Young rules catch fast regressions — if you retire a rule after a week, the bug class might still be "warm" in the codebase and you're removing the safety net prematurely.

This is a heuristic; tune for your project's velocity. Fast-moving startups might want 60 days; stable projects might do fine with 14.

---

## Uncertainty policy

If the Curator can't confidently classify a rule (e.g., the VERIFY directive produces ambiguous output, or the rule is old and its context has drifted), it classifies as `[UNCERTAIN]` and defers to the human.

Never retire a rule based on a guess. Retirement is permanent-ish (it can be reinstated, but loses context). Keeping a borderline rule costs ~5 lines of context; removing a rule incorrectly could cost hours of rediscovered bugs.

---

## Graveyard discipline

Retired rules go to `rules/retired-rules.md` with a retirement header. **Never delete from the graveyard.**

The graveyard is searchable evidence of what the codebase has learned. When a bug looks familiar, the first thing a human should do is:

```bash
grep -r "suspicious_pattern" rules/retired-rules.md
```

If it returns a hit, you know the problem has been seen before. The retired rule's original VERIFY directive tells you how to check whether it regressed.

### Regression protocol

If a retired rule's pattern reappears:

1. Find the retired rule in `rules/retired-rules.md`
2. Copy the rule block back to `CLAUDE.md` with a **fresh** ADDED date
3. Leave the retired entry in the graveyard — don't delete it
4. In the fresh rule, add a note: `(regression of retired 2026-04-20)`

This way the rule's history is preserved even across regressions.

---

## When the Curator should not run

- **Before a major release.** You want maximum safety nets active. Don't prune rules right before shipping.
- **Mid-refactor.** If a subsystem is being rewritten, rules about the old subsystem's bugs might be temporarily "not triggering" because the code is in flux. Wait until the refactor settles.
- **When you've just regressed.** If you just hit a bug that a rule would have caught, that's not the moment to reduce rules.

Good Curator cadence: quarterly on a stable project, monthly on an active one, never on a frozen one.

---

## Metrics worth tracking

If you want to measure how well your Trivium workflow is working:

- **Retirement rate** — how many rules per quarter are retired? If zero, either the codebase is perfectly learned (unlikely) or the VERIFY directives aren't being written.
- **Regression rate** — how many retired rules come back? If >10%, you're retiring too aggressively or the 30-day minimum is too short.
- **Evergreen ratio** — what % of rules have no VERIFY? If >70%, the Auditor isn't proposing enough mechanical rules. Push for more specific proposals.
- **Bonus-to-task ratio** — how many `[BONUS]` findings per Auditor session vs how many primary findings? Steady ratio over time is a healthy sign.

None of these metrics are load-bearing for the workflow itself — they're just project-maturity signals.

# Auditor prompt template

The Auditor runs in Claude Code, in a fresh session (not a continuation of the Executor's session). Different model instance, fresh context — that's what makes the double-pass catch what the first pass missed.

---

## Canonical prompt structure

```
Read /path/to/CLAUDE.md, then read docs/RPT-<slug>.md, then read docs/TASK-<slug>.md.

Verify every fix claimed in RPT-<slug>.md. Use git diff, grep, and direct file reads — don't trust the report.

If you find bugs, regressions, or incomplete fixes, fix them now.

ONLY AFTER verification is complete: scrutinize undocumented adjacent code, related modules, and call sites. Tag anything you find with [BONUS]. Never start bonus-hunting before the primary verification work is done.

Tag findings: [FIXED] [TODO] [BONUS] [CRITICAL] [HIGH] [MEDIUM] [LOW] [REGRESSION].

Use compact format for the RPT-VERIFY file (see docs/compact-protocol.md).

Stop at 40% context left → write docs/RPT-<slug>-VERIFY.md and stop.
```

Note the 40% stop for the Auditor even on Sonnet — the verification pass typically produces longer reports because it documents both what passed and what failed.

---

## What the Auditor actually does

The Auditor is *not* doing a second implementation. It's doing four specific things:

1. **Verifying claims.** For every row in the Executor's Findings table tagged `[FIXED]`, check that the fix is actually in the codebase and actually works. Use `git log -p`, `grep`, and file reads. Don't trust the report — the Executor genuinely believed it, but the first pass is where self-deception lives.

2. **Checking for regressions.** The Executor might have fixed X and broken Y. Run relevant tests. Scan import graphs. Look at files that depend on files the Executor touched.

3. **Completing incomplete fixes.** If the Executor deferred something as `[TODO]` but the work is small and context allows, do it now.

4. **Hunting bonuses — but only after verification is done.** This is where Opus earns its keep. Once claims are verified and regressions checked, read adjacent code, look for patterns similar to the ones fixed, ask "what else could be broken this way?" The `[BONUS]` tag is the interesting output — it's what feeds the Curator later. But never start this before the primary verification is complete, otherwise you risk running out of context with half-verified claims and a pile of bonus findings that nobody can cross-check.

---

## Verify report template

Every `RPT-<slug>-VERIFY.md` the Auditor produces must follow this structure:

```markdown
# RPT-VERIFY: <slug>

**Session:** Auditor (second pass)
**Model:** <claude-opus-4-x>
**Context at stop:** <N>%
**Date:** <YYYY-MM-DD HH:MM>
**Verifying:** docs/RPT-<slug>.md

---

## Verification of Executor's claims

| Claim (from RPT) | Verified? | Method | Result |
|------------------|-----------|--------|--------|
| Subtask 1 complete | Yes | `grep "pattern" src/` | Confirmed |
| Subtask 2 fix X | **NO** | `pytest tests/` | Test still fails — see below |
| Subtask 3 [FIXED] | Yes | File diff | Confirmed |

---

## New findings (not in original RPT)

| Issue | File | Problem | Fix | Tag |
|-------|------|---------|-----|-----|
| ... | ... | ... | ... | [BONUS] |
| ... | ... | ... | ... | [REGRESSION] |
| ... | ... | ... | ... | [CRITICAL] |

---

## Completed incomplete fixes

<anything the Executor left as [TODO] that the Auditor finished>

---

## Still outstanding

<anything that still needs a next session>

---

## Rule candidates for CLAUDE.md

(If the Auditor found a recurring pattern worth encoding as a rule, list it here. The Curator will evaluate whether to add it.)

- **Pattern:** <short description>
- **Evidence:** <files where it was observed>
- **Proposed rule:** <one-sentence rule for CLAUDE.md>
- **VERIFY directive:** <shell command to check whether the underlying issue is present>
```

---

## The "Rule candidates" section is the feedback loop

This is the bridge between the Auditor and the Curator. When the Auditor notices "this is the third time we've had a `jsonb::cast` bug," it proposes a rule. The Curator doesn't invent rules from nothing — it harvests them from these Auditor proposals.

Keep the proposals disciplined:
- A rule must have a **VERIFY directive** — a way to mechanically check whether the issue exists. Without this, the Curator can never retire the rule and it'll stay forever.
- A rule must be **specific**. "Write good code" is not a rule. "Use `CAST(:x AS jsonb)` instead of `:x::jsonb`" is.

---

## Anti-patterns the Auditor must avoid

- **Rubber-stamping.** If every `RPT-*-VERIFY.md` just says "all fixes verified," the Auditor isn't really running. The *absence* of findings is itself a warning sign — verify harder.
- **Re-doing the Executor's work.** The Auditor fixes what the Executor missed, not what the Executor already did correctly.
- **Missing the bonus section.** A verify session without at least *considering* bonuses has wasted Opus tokens on a rubber stamp.

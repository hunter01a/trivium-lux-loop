# Triple Pass

The single biggest behavioural change between Trivium Lux Loop v0.2 and v0.3 is the move from **double pass** (Executor + Auditor) to **triple pass** (Executor + Auditor + Refiner).

This document explains what that means, why it matters, when to skip it, and how to run it.

---

## The three passes

### P1 — Implement (Executor)

A fresh Claude Code session reads:
- `CLAUDE.md` (project rules)
- `docs/SESSION-XX.md` (the spec for this session)
- `docs/HINT-XX.md` (priorities, gotchas, regulatory constraints)
- Any problem-specific MDs the spec references

It writes code. It commits. It writes `RPT-XX.md` describing what it did, what it found surprising, what's still open. It exits.

### P2 — Verify (Auditor)

A different fresh Claude Code session reads:
- Everything P1 read
- Plus P1's `git diff`
- Plus P1's `RPT-XX.md`

It runs the smoke tests defined in the SESSION spec. It checks every Definition-of-Done bullet against the actual filesystem and the actual database. If a regression is detected, it fails fast and reports — it does not silently fix.

The Auditor is **not optional**. Pass-1 work declares itself done; pass-2 work *is* done.

### P3 — Refine (Refiner) — new in v0.3

A third fresh Claude Code session reads:
- Only the `docs/SESSION-XX.md` spec
- Only the post-P2 codebase (whatever's currently in `git`)

It does **not** read:
- `CLAUDE.md`
- Problem MDs
- P1's report
- P2's verify report
- The `git log`

The Refiner reads the spec and the working code and asks one question:

> Given that this is now done, what would I improve?

Findings include: dead code, missing edge cases, unclear naming, performance issues, comment gaps, repeated patterns that should be a helper, dependencies that could be removed, tests that should exist.

The Refiner writes `RPT-XX-REFINE.md`. A human (or the Architect in the next planning session) decides whether to act on each finding.

---

## Why P3 works when P2 has already run

The Auditor (P2) reads the same problem MDs the Executor (P1) read. Its mental model is biased by the same set of known bugs, the same set of known tradeoffs, the same vocabulary. It catches what P1 missed *within that frame*. It rarely catches refinements *outside* that frame.

A simple example. If `CLAUDE.md` says "we use snake_case for database columns", and a problem MD says "this codebase has a known issue with mixed casing in the `users` table", then both the Executor and the Auditor will think about casing in the `users` table. They will both miss that the new `pricing_suggestions` table has a column called `userId` because they were looking at `users`.

The Refiner doesn't know about the `users` casing issue. It reads the new code and asks "is anything inconsistent?". It sees `pricing_suggestions.userId` next to `users.user_id` and flags it.

This is not a hypothetical. In the LuxLab v2 hybrid pilot run (May 10, 2026, see `examples/case-study-luxlab-v2.md`), the Refiner pass — applied retroactively to the IB04 session — found a parser bug where `category` was assigned to a field called `categoria` due to an Italian/English mix. P1 had written it. P2 hadn't caught it because the audit MD discussed brand patterns, not field names. P3 caught it in 90 seconds.

---

## When to run P3

**Run P3 on:**
- Core sessions (auth, billing, anything touching money or PII)
- Sessions that touched many files (>5 files modified)
- Sessions whose SESSION-*.md was substantial (>200 lines)
- Sessions that came after a long stretch of bug-fixing (P1 and P2 are both stuck in debug mode)

**Skip P3 on:**
- Trivial sessions (config tweaks, README updates, single-line fixes)
- Sessions where P2 already reported zero issues and the diff is small (<50 lines)
- Sessions where you trust the spec was complete and unambiguous (rare)

The cost of P3 is real: roughly 0.5× the tokens of P1, sometimes less because the spec rereading is short. On a flat-rate plan (Pro/Max/Team) the cost is in weekly usage budget, not dollars. On API pay-per-token, expect another €0.50-2 per session.

The benefit is real too: in the LuxLab v2 case study, P3 (applied retroactively where it would have made sense) would have caught roughly **30% of the bugs that ended up being caught by audit pass anyway**, plus a further small percentage of refinements that audit missed entirely.

If your project is critical, run P3. If your project is exploratory, skip it.

---

## How to run P3 manually

After P2 reports green:

```bash
./scripts/start-refine.sh SESSION-XX
```

This launches a fresh Claude Code session with the prompt template from `prompts/p3-refiner.md` and a constrained read scope: only the SESSION spec and the current `git HEAD`.

The output is `RPT-XX-REFINE.md`. Review it. Act on findings the Architect agrees with in a follow-up SESSION.

---

## How to run P3 automatically (autonomous mode)

In `pilot/config.yaml`:

```yaml
queue:
  - id: SESSION-AUTH
    triple_pass: true   # P1 + P2 + P3
  - id: SESSION-LOGGING
    triple_pass: false  # P1 + P2 only (default)
```

The Pilot will automatically launch P3 after P2 reports green for sessions marked `triple_pass: true`. It uses the same file-flag detection as P1 and P2.

The Refiner's `RPT-XX-REFINE.md` will be a plain markdown file in `.reports/`. It will not be automatically applied — refinements are recommendations, not commands. The Architect's job is to decide which to schedule as a follow-up SESSION.

---

## What P3 doesn't do

P3 is **not** another debugging pass. It does not run smoke tests. It does not check the Definition of Done. It does not validate that P2 was correct.

If P2 has bugs, P3 won't catch them — that's why P2 has to be done well. P3 is layered on top of a known-good codebase to find what fresh eyes see that bug-tunneled eyes miss.

P3 is also **not** a code review by a senior engineer. It's a refinement scan by an agent that doesn't carry the context of the project's known problems. A senior engineer would do both — review correctness *and* spot refinements. The framework handles correctness via P1+P2 and refinement via P3, separately, because keeping them separate keeps the contexts clean.

---

## Status

Triple pass is **production-ready** in v0.3. It has been run successfully on small projects in single-session manual mode and is integrated into the Pilot for autonomous mode. The LuxLab v2 case study includes retroactive P3 analysis for two sessions; full end-to-end triple-pass autonomous runs will appear in v0.4 with another case study.

If you find a category of refinement that P3 consistently misses, please open an issue with a reproducer.

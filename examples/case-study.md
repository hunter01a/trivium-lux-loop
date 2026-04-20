# Case study: a generalist marketplace (anonymized)

Trivium wasn't designed on paper — it emerged from ~300 Claude Code sessions on a real marketplace codebase. This document is what the founder of that project learned, sanitized to remove proprietary details.

---

## The project

- Stack: Next.js 14 frontend, FastAPI Python 3.12 backend, PostgreSQL 16, Redis, Celery
- Scale: ~50k lines of code across frontend + backend + infrastructure scripts
- Team: one founder-engineer working with Claude Code daily for ~8 months pre-launch
- Goal: generalist e-commerce marketplace, feature-complete pre-launch

---

## How the workflow evolved

### Stage 1: "Just give it tasks"

Early sessions looked like:
> "Fix the authentication flow and add email verification and make the login page responsive and also there's a bug in the cart."

Result: context exhausted around 40% completion, half-finished fixes, unclear what was actually done, regressions the next session had to rediscover.

**Lesson learned:** one session = one focused task file.

### Stage 2: Task files in markdown

Moved to writing `.md` files describing the work, uploading them to the server, and pointing Claude Code at them. Sessions got longer and produced more output, but now a new problem appeared: sessions would run to 98% context, then auto-compact, then produce a mediocre summary.

**Lesson learned:** stop at 50% and write the report. Always.

### Stage 3: The discovery of double-pass

One session claimed to have implemented a ML-based ranking system. Everything looked fine. A week later the founder asked a fresh session to "verify the ranking system works." Fresh session found the keyword-matching component was 72% broken — the original session's tests had passed by accident.

From that point forward: every session got a verification session immediately after.

**Lesson learned:** the first pass is a draft. The second pass is the output.

### Stage 4: The BONUS tag

While doing verification passes, the Auditor would sometimes notice unrelated bugs. At first these were mentioned in passing and often lost. Then the founder started asking the Auditor to explicitly tag any out-of-scope findings as `[BONUS]`.

Suddenly the Auditor sessions were producing 2-5 bonus findings each — issues that would have shipped as bugs, caught for essentially free because the agent was already in context.

**Lesson learned:** the phrase "don't limit yourself to the task file" in the prompt is one of the highest-ROI strings in the whole workflow.

### Stage 5: The CLAUDE.md bloat problem

By month 6, `CLAUDE.md` was 800+ lines. Half of it described bugs that had been fixed months ago. Loading it was costing real context on every session. Some rules contradicted each other (the codebase had evolved but the rules hadn't).

The founder started manually reviewing `CLAUDE.md` every few weeks, but it was tedious and easy to skip.

**Lesson learned:** a separate agent needed to handle maintenance. That became the Curator.

---

## The four bugs that defined the methodology

These are the "famous bugs" — the ones that each taught a durable lesson. All caught by the second pass.

### The keyword matcher (72% broken)

First pass wrote the matcher, wrote tests, tests passed, declared done. Second pass ran the matcher on a real dataset, found 72% failure rate. Root cause: off-by-one in tokenization, tests accidentally avoided it.

**Rule that came out of this:** "Tests written by the same session that writes the code are not proof. The Auditor must run on realistic data."

### The asyncio cross-loop (22 files)

First pass migrated a subsystem from sync to async, touched 3 files, checked they worked. Second pass ran `grep asyncio.run` on the whole backend, found 22 files with cross-loop bugs introduced by the migration.

**Rule that came out of this:** when migrating a primitive, grep the entire repo for the primitive and check every site. Never trust file-local verification of a cross-cutting change.

### The empty analytics pipeline

First pass built the pipeline, wrote migrations, ran it once manually, saw a row, declared done. Second pass ran it via the actual production path (Celery beat), table stayed empty. The beat schedule had been written but never registered with the scheduler.

**Rule that came out of this:** verify in the actual runtime environment, not via manual testing. Manual testing can accidentally avoid the broken path.

### The `</style>` XSS

First pass implemented user-styled content with proper HTML escaping. Second pass tested with `</style>` payloads — the content was being embedded inside a `<style>` block, and the HTML escape function didn't neutralize style-block terminators. Trivial escape-break, critical severity.

**Rule that came out of this:** escaping is context-dependent. A function that's safe in one embedding context is unsafe in another. Always consider the embedding context separately from the content.

---

## Numbers (rough, from memory)

- Total Claude Code sessions over 8 months: ~300
- Total Auditor sessions: ~280 (a few were skipped early before the discipline solidified — the skipped ones produced the most regressions)
- Bugs caught by Auditor that would have shipped: estimated 50+
- Of those, `[CRITICAL]` severity: ~8
- Rules added to `CLAUDE.md` over the project: ~60 at peak
- Rules retired by Curator sessions: ~15 (so net ~45 active at any time post-Curator)
- `CLAUDE.md` line count trend: grew to 800, Curator brought it back to ~350, stable since

---

## What works

- **File-based communication.** Zero orchestrator, zero framework lock-in. Every state change is a file change, visible in `git log`.
- **Different models for different roles.** Sonnet for Executor (cheap, fast, fine for 80% of work). Opus for Auditor (pricey but worth it for verification). Sonnet for Curator (mechanical task).
- **The BONUS tag as a feedback signal.** Nothing in the original workflow was designed around it, but it's become the most valuable output of Auditor sessions.
- **The graveyard.** When a bug feels familiar, grep the graveyard. Saves hours.

---

## What doesn't work

- **Running sessions in parallel.** Tried it once, file conflicts corrupted state. Never again.
- **Skipping the Auditor "just this once."** Every time it was skipped, a bug shipped that the Auditor would have caught.
- **Rules without VERIFY directives.** They pile up and can't be retired. Now every rule proposal must include one.
- **Expecting the Executor to self-audit.** Same context, same commitment to the work. Doesn't catch what a fresh session catches.

---

## Open questions

Things that might be worth exploring but haven't been proven:

- **Scoring/RL feedback.** Track the ratio of first-pass-bugs to second-pass-bugs over time as a maturity signal. Drops over time = codebase is hardening. Useful metric? Unknown.
- **Auto-Curator.** Could the Curator's proposals be auto-approved for certain low-risk categories (e.g. rules with simple grep-based VERIFY directives that return clearly empty)? Would save human review time, at the cost of occasional premature retirements.
- **CI integration.** Run the Auditor automatically on every PR? The double-pass discipline would extend to code review, not just sessions.

---

## Final thought

Trivium is not a framework in the heavy sense. It's a workflow discipline dressed up in some shell scripts and markdown templates. The discipline is what does the work; the scripts just make it easier to follow.

If you adopt only two rules from all of this, adopt these:

1. **Stop at 50% context and write the report.**
2. **Every work session gets a verification session.**

Everything else is optimization around those two.

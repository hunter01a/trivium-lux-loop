# Why double-pass

The Auditor isn't optional. This document explains why, with evidence from a real production codebase.

---

## The intuition

First-pass work always *looks* done. The Executor genuinely believes it finished the task — and in a narrow sense it did. What the first pass doesn't see:

- **The fix in isolation works, but breaks something adjacent.** The Executor doesn't read every call site.
- **The fix is applied but has a typo.** Local tests pass; integration breaks.
- **The fix is applied to the wrong thing.** Symptom treated, cause untouched.
- **The fix introduces a new class of bug.** Classic: removing a guard to fix a false positive, now letting through real issues.

A fresh agent in a fresh session, re-reading the task with no investment in "having done it," finds these. Not always — but often enough that the cost of running the Auditor pays back many times over.

---

## Case studies from a real codebase

These are all from the ZBUY marketplace project (see [examples/case-study.md](../examples/case-study.md)). Every one was missed by the first pass and caught by the second.

### 1. The 72% broken keyword matcher

**First pass:** Implemented a keyword-matching function for product categorization. Added tests. Tests passed. Report: `[FIXED]`.

**Second pass:** Auditor re-read the task, looked at the test fixtures, noticed the test inputs were unusually uniform. Ran a broader sample. Found the matcher failed on 72% of real-world product titles because of an off-by-one in the tokenization step. The tests passed because the test data accidentally avoided the bug class.

**Lesson:** Tests that pass are not proof of correctness when the tests were written by the same agent that wrote the code.

### 2. The 22-file asyncio cross-loop bug

**First pass:** Migrated a subsystem from sync to async. Ran the touched files. Looked fine.

**Second pass:** Auditor ran a broader `grep asyncio.run` across the whole backend. Found 22 files where the migration had introduced cross-loop calls (calling `asyncio.run()` from within an already-running event loop) — a latent bug that wouldn't crash in isolation but would deadlock under load.

**Lesson:** The first pass operates in the blast radius of the task. The second pass operates in the blast radius of the *change*, which is larger.

### 3. The empty analytics table

**First pass:** Built an analytics pipeline, wrote a new table schema, migrated, ran the ingestion task once, saw a row appear. `[FIXED]`.

**Second pass:** Auditor ran the pipeline for a realistic time window instead of the one-off test. The table was still empty in production. Traced it: the Celery beat schedule had been written but never registered with the scheduler. The first-pass manual test had worked around the exact code path that was broken.

**Lesson:** Manual testing can accidentally avoid the broken path. Automated verification over a realistic scenario is what the Auditor does.

### 4. The `</style>` XSS injection

**First pass:** Implemented user-generated content rendering. HTML-escaped the output. Report: safe.

**Second pass:** Auditor tested with a payload containing `</style>`. The content was being embedded inside a `<style>` block (for user-theming), and the escape function didn't neutralize `</style>`. Trivial escape-break, allowed arbitrary script injection. `[CRITICAL]`.

**Lesson:** Escaping depends on context. An escape function that's safe for one context is unsafe for another. The first pass didn't think about the embedding context.

---

## The pattern

In all four cases, the Executor did exactly what was asked. It wasn't careless. The bugs were invisible to the mindset of "I am doing this task." They became visible to the mindset of "I am verifying this task is done."

**These are different cognitive modes.** You can't easily switch between them in the same session — the psychological commitment to the work you just did biases you toward confirmation. A fresh agent in a fresh session has no commitment. That's what makes it work.

---

## When people skip the second pass

Every time someone has skipped it to save tokens, one of these has happened:

- A bug shipped that a 10-minute Auditor session would have caught
- A rule that belongs in `CLAUDE.md` never got proposed
- A regression slipped in that took hours to debug later

The tokens the Auditor spends are the cheapest tokens in the whole workflow. Not running it is the most expensive mistake.

---

## Cost-benefit

Rough numbers from a year of running this workflow:

- Cost of an Auditor session: ~0.3-0.8x the Executor session (Opus is pricier per token but does less work — just verifies and patches)
- Bugs caught per Auditor session: averages ~1-2, sometimes 0, sometimes 5+
- Of those, ~20% are `[CRITICAL]` or `[HIGH]` severity — things that would have shipped as bugs without the pass

If you consider that a single `[CRITICAL]` bug in production costs hours of engineering time (plus whatever it does to users), the Auditor's ROI is not close.

---

## What the Auditor is *not*

- Not a code reviewer in the social sense — no approval/rejection, no dialog with the Executor
- Not a QA agent running test suites — it does run tests, but that's one tool among many
- Not a rubber stamp — if every Auditor report says "all good," the Auditor isn't doing its job

The Auditor is a fresh brain that re-reads the problem and the claimed solution, together, with a different model and a different context. That's all. That's enough.

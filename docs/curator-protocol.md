# Curator Protocol

The Curator is the agent that prevents `CLAUDE.md` from becoming a 800-line graveyard of rules nobody remembers why we have.

It runs **off-loop** (not in the middle of a SESSION) and **on-demand** (when `CLAUDE.md` exceeds a threshold, or when you explicitly invoke it). Its job is to read the rules file, classify each rule by current relevance, and produce a pruned version plus a `retired-rules.md` archive.

---

## The problem the Curator solves

Long-running projects accumulate rules. Most rules are added in response to a specific bug or close-call:

- "Always validate `email` lowercase before lookup" (added after a duplicate-account bug)
- "Never use `pandas` for parsing — use `openpyxl`" (added after a memory issue)
- "All migrations must be reviewed by Alex before deploy" (added after a bad migration)

Each rule was useful when added. Some stay useful forever. Many become irrelevant after the underlying issue is fixed structurally elsewhere — the duplicate-account bug was patched in the model, the memory issue was solved by switching to streaming reads, the bad migration is impossible since we added the alembic check.

But the rules stay in `CLAUDE.md`. The file grows. New sessions read 800 lines of rules, half of which describe scenarios that can no longer occur. The Executor is forced to spend context budget on dead rules. The Auditor is forced to validate compliance with rules that no longer apply. Quality degrades.

The Curator's job is to retire dead rules without losing institutional knowledge.

---

## How the Curator runs

```bash
./scripts/run-curator.sh
```

This launches a fresh Claude Code session (Sonnet, doesn't need Opus) with the prompt template from `prompts/curator.md` and a constrained scope:

- Read `CLAUDE.md` (the current rules)
- Read `git log --since='6 months ago'` (recent commit history — what's been done)
- Read `.reports/RPT-*.md` from the last 30 days (what sessions have been doing)
- Read the codebase at HEAD

The Curator is asked to classify each rule in `CLAUDE.md` into:

- **KEEP** — still relevant, evidence of recent compliance or violation in reports
- **RETIRE** — superseded by structural change, no longer applicable, no evidence of recent relevance
- **CONSOLIDATE** — overlaps with another rule, can be merged

It writes:

- A pruned `CLAUDE.md` (rules tagged KEEP, plus consolidated versions of overlapping rules)
- `retired-rules.md` (the rules tagged RETIRE, with a one-line explanation of why each was retired and a reference to the commit/report that made it irrelevant)

It does **not** delete anything from disk. The retired rules go to `retired-rules.md`, which lives forever. If you decide a rule was retired in error, you can copy it back manually.

---

## When to run the Curator

The framework defines a soft threshold: when `CLAUDE.md` exceeds **150 lines or 8000 characters**, run the Curator. These numbers are calibrated for Claude Sonnet and shift down by ~20% for Opus.

Run also:
- After a major refactor (the refactor likely made several rules obsolete)
- Every 3-4 weeks regardless of length, just to keep entropy down
- Before a Pilot run on a queue of 10+ sessions (a bloated `CLAUDE.md` will degrade every session in the queue)

Don't run the Curator:
- In the middle of a sprint where you're adding rules daily — let the rules settle first
- Right after a bug discovery — the bug's lessons may not yet be reflected in code, so its rule may be classified RETIRE incorrectly
- If you don't trust the model on this project yet — read the proposed prune, decide manually

---

## What the Curator should never do

- **Add new rules.** The Curator is not the Architect. New rules come from sessions where bugs occurred or new constraints emerged. The Curator only prunes existing rules.
- **Modify rules silently.** If a rule is consolidated with another, both originals must be in `retired-rules.md` with a note pointing to the consolidated rule. Nothing disappears.
- **Touch SESSION specs.** The Curator only touches `CLAUDE.md` and `retired-rules.md`. SESSION specs are the Architect's territory.
- **Run mid-session.** A SESSION reading a `CLAUDE.md` that's being curated mid-flight will see inconsistent state. The Curator runs only between sessions.

---

## Reviewing the Curator's output

The Curator's pruned `CLAUDE.md` is a **proposal**, not a fait accompli. Its workflow is:

1. Curator runs, writes `CLAUDE.md.proposed` and `retired-rules.md.proposed`
2. Human reviews the diff: `git diff CLAUDE.md CLAUDE.md.proposed`
3. Human accepts (rename .proposed files to overwrite originals) or rejects (delete .proposed files)
4. If accepted, commit with a message like `chore: curator prune (-23 lines, retired 7 rules)`

In autonomous mode, the Pilot can be configured to run the Curator at the end of every queue (`run_curator_at_end: true`). It will not auto-accept the proposal — the human still reviews in the morning.

---

## What gets archived in retired-rules.md

```markdown
# Retired Rules

## 2026-04-12 — "All bulk uploads must use `pandas.read_excel`"

**Original rule** (from CLAUDE.md, added 2026-01-23):
> All bulk file uploads must use `pandas.read_excel` for consistency with the
> stocchista pipeline.

**Retired because**: We migrated to `openpyxl` streaming reads in commit `a1b2c3d`
(May 2026, SESSION-IB04-FEATURE-BULK-ADMIN-EXPERIENCE). The pandas dependency was
removed entirely. Any new code using pandas would fail to import.

**Retired by Curator on 2026-05-15.**

---

## 2026-04-28 — "Validate phone format before save"
...
```

This file is itself a primary source for new team members or new Architect planning sessions: it tells the *story* of the codebase's rules.

---

## The Curator and language-specific verification

Some rules can only be verified by language-specific tooling. "All Python files must pass `ruff`" requires running `ruff`. "All SQL migrations must be alembic-only" requires checking the alembic graph.

`scripts/curator-verify-python.sh` runs `ruff` and `mypy` on all changed files in the recent diff and produces a check report the Curator reads as input. Equivalent scripts for Go, Rust, and TypeScript are roadmap (PRs welcome).

If the Curator can't verify a rule, it conservatively marks it KEEP. Better to keep a dead rule than to retire a live one.

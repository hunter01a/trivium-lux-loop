# Executor prompt template

The Executor runs in Claude Code. This is the prompt you paste (or that `scripts/new-task.sh` generates for you).

---

## Canonical prompt structure

Every Executor session prompt must include these elements, in this order:

```
Read /path/to/CLAUDE.md, then read docs/RPT-<previous-slug>-VERIFY.md (if it exists), then read docs/TASK-<slug>.md.

Execute Subtask 1. Execute Subtask 2. [Execute Subtask 3 if context allows].

ONLY AFTER the requested subtasks are complete: scrutinize undocumented adjacent code for bonus findings. Never start bonus-hunting before primary work is done.

Tag findings: [FIXED] [TODO] [BONUS] [CRITICAL] [HIGH] [MEDIUM] [LOW].

Use compact format for the RPT file (see docs/compact-protocol.md).

Stop at 50% context left → write docs/RPT-<slug>.md and stop.
```

---

## Why each element is mandatory

**`Read /path/to/CLAUDE.md`** — first, always. Every session must start with the current rules loaded. If you skip this, the Executor has no way to know about previously-learned lessons.

**`Read docs/RPT-<previous-slug>-VERIFY.md`** — the last session's verification report. Carries forward any `[TODO]` items that were deferred and any `[BONUS]` findings the Auditor flagged.

**`Read docs/TASK-<slug>.md`** — the task itself. Contains the subtasks and acceptance criteria.

**`Execute Subtask 1. Execute Subtask 2.`** — explicit, numbered. Do not say "do everything in the file" — the Executor will try and run out of context.

**`IMPORTANT: don't limit yourself to the task file — but only AFTER the requested subtasks are done`** — this is the single highest-leverage line in the workflow. It produces most of the `[BONUS]` findings. The *ordering* matters: complete what was asked first, *then* scrutinize undocumented adjacent code. Without the ordering, the Executor wanders into interesting side-findings and never finishes the primary task.

**`Tag findings: [FIXED] [TODO] [BONUS] ...`** — structured output. Makes the Auditor's job mechanical and makes the Curator's job possible.

**`Stop at 50% context left → write docs/RPT-<slug>.md`** — the report is the output. Everything else is process. A session without a report is a session that didn't happen.

---

## Report file template

Every `RPT-<slug>.md` the Executor produces must follow this structure:

```markdown
# RPT: <slug>

**Session:** Executor (first pass)
**Model:** <claude-sonnet-4-x | claude-opus-4-x>
**Context at stop:** <N>%
**Date:** <YYYY-MM-DD HH:MM>

---

## Summary

| Subtask | Status | Notes |
|---------|--------|-------|
| 1. <title> | [DONE] | <brief> |
| 2. <title> | [PARTIAL] | <what's left> |
| 3. <title> | [NOT STARTED] | <why> |

---

## Findings

| Issue | File | Problem | Fix | Tag |
|-------|------|---------|-----|-----|
| ... | ... | ... | ... | [FIXED] |
| ... | ... | ... | ... | [TODO] |
| ... | ... | ... | ... | [BONUS] |

---

## Files touched

- `path/to/file1.ext` — <brief>
- `path/to/file2.ext` — <brief>

---

## Commands run

```bash
<any migrations, tests, builds that were executed>
```

---

## For the Auditor

- Specifically verify: <items you want the Auditor to double-check>
- Uncertain about: <decisions you made that might be wrong>
- Deferred: <anything you explicitly postponed>
```

---

## Anti-patterns the Executor must avoid

- **Bonus-first.** Never start exploring undocumented adjacent code before the requested subtasks are complete. Bonus findings are a reward for finishing the primary task, not a distraction from it.
- **Running past 50% context.** Write the report early. A partial report beats no report.
- **Stringing too many subtasks together.** If the task file has 4+ subtasks, do the first 2 and document the rest as `[TODO]`.
- **Silent fixes.** Every change must appear in the Findings table. If you fixed something not in the task file, tag it `[BONUS]`.
- **Skipping the "explore related code" directive.** The bonus findings are where the real value lives — but only after the primary task is done.

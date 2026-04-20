# AGENTS

Four agents. Three in the hot loop (Architect → Executor → Auditor), one off-loop daemon (Curator). They never communicate directly — only through files.

---

## 1. Architect

**Role:** Planning. Decomposes goals into executable task files.

**Recommended model:** Opus (in a chat interface, not Claude Code). You're the human interface here — the Architect is the planning session you run in claude.ai or equivalent before touching the codebase.

**Input it reads:**
- `CLAUDE.md` (the current rules)
- `RPT-*.md` from the last Executor + Auditor sessions (what was just done)
- The human's new goal

**Output it writes:**
- A single `docs/TASK-<slug>.md` file per session goal
- Each task file must be scoped to fit one Executor session (i.e. ~2-3 subtasks, not 10)

**Key discipline:** **One file = one goal.** If the human asks for "fix auth and add payments and redesign the homepage," the Architect produces *three* task files, not one. A bloated task file exhausts the Executor's context before the work is done.

See [prompts/architect.md](prompts/architect.md) for the template.

---

## 2. Executor

**Role:** Implementation. Reads a task file, writes the code.

**Recommended model:** Sonnet in Claude Code. Fast, cheap enough to run many sessions, strong on code.

**Input it reads:**
- `CLAUDE.md` (always — first thing, every session)
- The previous session's `RPT-*.md` (for context continuity)
- The specific `docs/TASK-<slug>.md` it's working on

**Output it writes:**
- Code changes in the actual repo
- `RPT-<slug>.md` — the session report

**Hard rules:**
- **Stop at 50% context left** (40% for Opus 4.x). Write the report *before* stopping. A session that runs until auto-compact is a lost session.
- **Task first, bonus after.** Complete the requested subtasks *before* scrutinizing undocumented adjacent code. Never let bonus-hunting starve the primary work.
- **Never run two Executor sessions in parallel on the same repo.** File conflicts are silent and hard to debug.
- **Tag findings in the report.** Use `[FIXED]`, `[TODO]`, `[BONUS]`, `[CRITICAL]`, `[HIGH]`, `[MEDIUM]`, `[LOW]`.
- **Use compact format for the report.** See [docs/compact-protocol.md](docs/compact-protocol.md): English structural keys, Chinese value content. The Auditor parses it fine and you save 15-30% context on downstream sessions.

See [prompts/executor.md](prompts/executor.md) for the template.

---

## 3. Auditor

**Role:** Verification. Re-reads the task and the Executor's report. Finds the bugs the first pass missed.

**Recommended model:** Opus 4.x in Claude Code. Pricier, but the second pass is exactly where raw reasoning ability pays off — this is the session where hidden bugs surface.

**Input it reads:**
- `CLAUDE.md`
- The `docs/TASK-<slug>.md` from the original session
- The `RPT-<slug>.md` the Executor just wrote
- Any files the Executor touched (via `git diff` or direct reads)

**Output it writes:**
- `RPT-<slug>-VERIFY.md` with the same tagging system
- Direct fixes for anything the Executor missed or broke
- A `[BONUS]` section for issues found that weren't in the original task — this is the feedback the Curator will later distill into rules

**Non-negotiable:** **The Auditor must not be skipped.** Every Executor session ends with an Auditor session. If you're tempted to skip it because "the task was simple," that's exactly the session where something silent broke. And within the Auditor session: **verify first, bonus-hunt after.** Never start bonus-hunting before verification is complete — otherwise context runs out with half-verified claims and a pile of unprocessable bonuses.

See [prompts/auditor.md](prompts/auditor.md) for the template and [docs/why-double-pass.md](docs/why-double-pass.md) for evidence.

---

## 4. Curator (daemon)

**Role:** Maintenance. Keeps `CLAUDE.md` lean by retiring rules whose underlying bugs have been fixed.

**Recommended model:** Sonnet in Claude Code. The task is mechanical — grep + reasoning about whether a fix is still present — not architectural.

**When it runs:** Not every session. Trigger it when one of these is true:
- `CLAUDE.md` exceeds a line threshold (default: **300 lines** — tune for your project)
- More than 30 days since last run
- A human explicitly runs `./scripts/run-curator.sh`

**Input it reads:**
- `CLAUDE.md` (the full current rules)
- The entire `docs/` folder (to understand context)
- The actual codebase (to verify whether a rule's underlying issue still exists)

**Output it writes:**
- `docs/CURATOR-REPORT-<date>.md` with three sections:
  - `[STILL VALID]` — rules to keep, with justification
  - `[OBSOLETE]` — rules to retire, with evidence the issue is resolved
  - `[UNCERTAIN]` — rules that need human judgment
- **After human approval**, updated `CLAUDE.md` (rules removed) and appended `rules/retired-rules.md` (graveyard of retired rules with date + reason)

**Why the graveyard matters:** Bugs regress. If you ever see the same bug class twice, you want to know it was previously solved. Retired rules stay searchable — they just don't consume context on every session.

See [prompts/curator.md](prompts/curator.md) for the template and [docs/curator-protocol.md](docs/curator-protocol.md) for the full protocol.

---

## Communication protocol (the file system bus)

The agents never call each other. Everything flows through files:

```
CLAUDE.md              → read by all, written by Architect + Curator
docs/TASK-*.md         → written by Architect, read by Executor + Auditor
RPT-*.md               → written by Executor, read by Auditor + next Architect
RPT-*-VERIFY.md        → written by Auditor, read by next Architect
rules/retired-rules.md → appended by Curator
```

**One invariant:** No agent writes to a file another agent is currently writing to. Since agents are sequential (never parallel on the same repo), this is automatic — just don't run two Claude Code sessions at once.

---

## Rule metadata format (important for the Curator)

For the Curator to verify rules later, each rule in `CLAUDE.md` should carry metadata as an HTML comment. The comment is invisible in rendered markdown but readable by the Curator:

```markdown
<!-- RULE: jsonb_cast_psycopg2 | ADDED: 2026-03-15 | FROM: RPT-brain-7-verify.md | VERIFY: grep ":param::jsonb" backend/ -->
- Use `CAST(:param AS jsonb)` instead of `:param::jsonb` — psycopg2 does not support PostgreSQL shorthand cast.
```

The `VERIFY:` directive is the key — it tells the Curator how to check whether the bug still exists. If `grep` returns nothing, the rule is a candidate for retirement.

Rules without `VERIFY:` directives are assumed evergreen (stylistic preferences, architectural principles) and the Curator leaves them alone.

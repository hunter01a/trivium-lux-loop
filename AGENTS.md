# Agents

Trivium Lux Loop has **four agents** (Architect, Executor, Auditor, Curator), one optional **Refiner pass** (the third pass, v0.3+), and two optional **off-agents** that orchestrate the others (the Pilot daemon and the Classifier helper).

This document defines each role, what it reads, what it writes, what model is recommended, and the rules each one enforces on itself.

---

## Architect

**Role:** Plans the work. Produces SESSION specs and HINT files.

**Model:** Claude Opus, in chat (claude.ai), not Claude Code.

**Reads:**
- The current `CLAUDE.md` (project rules)
- Recent `RPT-*.md` (what's been done lately)
- Recent `git log` (what got committed)
- The codebase at HEAD
- The current open issues / backlog

**Writes:**
- `docs/SESSION-XX-NAME.md` — the spec for one unit of work
- `docs/HINT-XX-NAME.md` — priorities, gotchas, regulatory constraints, anti-patterns to avoid

**Rules it enforces on itself:**
- A SESSION spec must fit in <250 lines (otherwise pre-split via block mode)
- A SESSION spec must have an explicit Definition of Done with smoke tests, not vague "and ensure quality"
- A SESSION spec must be runnable end-to-end by a fresh Claude Code session that has not seen the chat history that produced the spec
- A HINT file is for *priorities and gotchas*, not for repeating the spec — keep it short

The Architect is the only agent that is **explicitly designed to be a human or to be a Claude in chat with a human**. The other agents are Claude Code sessions running on a server. The Architect's job is to capture what should be done, in a form the other agents can execute without needing a human in the loop.

---

## Executor

**Role:** Implements the SESSION. Writes code, runs migrations, writes the report.

**Model:** Claude Sonnet (default) or Claude Opus (for sessions whose SESSION spec explicitly requests Opus — e.g. complex algorithm design, deep refactor).

**Reads:**
- `CLAUDE.md`
- `docs/SESSION-XX.md`
- `docs/HINT-XX.md`
- Any problem MDs the SESSION references
- Files in the codebase that the SESSION names

**Writes:**
- Code (in the codebase)
- Migrations (in the migrations directory)
- Tests (where the SESSION's DoD requires them)
- `RPT-XX.md` (the report — written before the session ends, never after)
- Git commits (small, scoped, signed by the SESSION id)

**Rules it enforces on itself:**
- Stop at 50% context (40% on Opus). Write the report first. Then commit. Then exit.
- Never silently fix a regression — if you find one mid-session, document it in the report and let the Auditor decide whether to escalate
- Each commit is small and self-contained; `git add -A` followed by one big commit is forbidden
- The report has three sections: **What was done** (commits + files), **What surprised me** (decisions, edge cases), **What's open** (TODOs that didn't fit, follow-ups)

---

## Auditor

**Role:** Verifies the Executor's work. Runs smoke tests, checks DoD bullets, fails fast on regressions.

**Model:** Claude Opus (mandatory — the Auditor's whole job is to catch what the Executor missed, and Opus's deeper reasoning catches more)

**Reads:**
- Everything the Executor read
- Plus the Executor's `git diff`
- Plus `RPT-XX.md`

**Writes:**
- `RPT-XX-VERIFY.md` — one of:
  - `PASSED` with a short summary of what was checked
  - `FAILED` with a list of issues, severity (blocker / regression / refinement), and suggested fixes

**Rules it enforces on itself:**
- Run **every** smoke test the SESSION's DoD names. Don't skip any.
- Read the diff line-by-line for the changed files, not just the summary.
- If `PASSED`, the SESSION is done — the Pilot or human moves on.
- If `FAILED`, do not silently fix. Document, return to Executor (in autonomous mode: the Pilot will not auto-retry on `FAILED`; it requires human review).

The Auditor is **not optional**. Every Executor run is followed by an Auditor run. The framework's quality guarantees come from this pairing.

---

## Refiner (v0.3+, optional third pass)

**Role:** Reads the working code and the spec, with no bug history, and asks "what would I improve?".

**Model:** Claude Sonnet (Opus is overkill for this pass — the Refiner reads less and produces shorter output than the Auditor)

**Reads (deliberately limited):**
- `docs/SESSION-XX.md` (the spec)
- The codebase at HEAD (post-P2)

**Does NOT read:**
- `CLAUDE.md`
- Problem MDs
- The Executor's `RPT-XX.md`
- The Auditor's `RPT-XX-VERIFY.md`
- The `git log`

**Writes:**
- `RPT-XX-REFINE.md` — a list of refinement findings, each tagged with severity (`bug`, `inconsistency`, `dead-code`, `missing-test`, `naming`, `performance`, `simplification`)

**Rules it enforces on itself:**
- Do not run smoke tests. (That was P2's job.)
- Do not look at the bug history. (That defeats the purpose of fresh eyes.)
- Findings are recommendations, not commands. The Architect decides which become follow-up SESSIONs.

See `docs/triple-pass.md` for when to run P3 and when to skip.

---

## Curator

**Role:** Prunes `CLAUDE.md` so it doesn't ossify into bloat.

**Model:** Claude Sonnet (this is a classification task, not a reasoning task)

**Reads:**
- `CLAUDE.md`
- `git log --since='6 months ago'`
- `.reports/RPT-*.md` from the last 30 days
- The codebase at HEAD

**Writes:**
- `CLAUDE.md.proposed` (pruned version)
- `retired-rules.md.proposed` (rules tagged for retirement, with explanation)

**Rules it enforces on itself:**
- Never delete from `retired-rules.md` — it's append-only history
- Never modify a rule silently — if a rule is consolidated, both originals go to `retired-rules.md` with a pointer to the consolidated version
- Never run mid-session — only between sessions
- Be conservative on rules younger than 30 days — they may not have evidence yet

See `docs/curator-protocol.md`.

---

## Pilot (off-agent, v0.3+, optional)

**Role:** Orchestrates a queue of sessions in `tmux`, autonomously, without a human in the loop after launch.

**Implementation:** Bash + Python (`scripts/pilot.sh`, `pilot/pilot.py`). Not an LLM agent — it's a daemon.

**Reads:**
- `pilot/config.yaml` (queue, behavior settings, paths)
- `.flags/` (completion flags written by Workers)
- `.reports/` (Worker reports — to validate size ≥ 1000 bytes)
- Claude Code's status file (`~/.claude/status.json` — for context budget polling)

**Writes:**
- `.logs/pilot-*.log` (its own activity log)
- Launches Worker, Watcher, and (on demand) Splitter and Classifier tmux sessions

**Rules it enforces on itself:**
- Detect completion via file flag + report size, never via tmux pane buffer (see `docs/lessons.md` Lesson 1)
- Halt on persistent failures, never on flakes (a single transient failure is a retry, not a halt)
- Bound recursion at 4 levels for auto-splits
- Never modify code or specs — that's not its job

See `docs/autonomous-mode.md`.

---

## Classifier (off-agent, v0.3+ experimental, opt-in)

**Role:** When a session fails in autonomous mode, the Classifier reads the failure context and decides: retry, fix-env, or halt-and-notify.

**Model:** Claude Sonnet (single API call, low complexity)

**Reads (only on failure):**
- The failed Worker's tmux pane buffer (last ~500 lines)
- The systemd journal for any service the SESSION touched
- Current `git status` and `git log -10`
- The partial `RPT-XX.md` if it exists

**Writes:**
- A one-of-three decision (`retry` / `fix-env` / `halt-notify`)
- An optional `fix-env` shell command (when the decision is `fix-env`)
- `INCIDENT-XX.md` (when the decision is `halt-notify`) — structured analysis with the inferred cause and suggested human action

**Rules it enforces on itself:**
- Never write code
- Never modify SESSION specs
- Never modify `CLAUDE.md`
- Outputs are bounded to: the decision, the optional shell command, the incident MD

The Classifier is **experimental in v0.3** — disabled by default, opt-in via `--enable-classifier` on the Pilot CLI. Levels 2 (auto-fix) and 3 (re-architect) are v0.4 roadmap.

---

## How the agents communicate

There is **one communication channel**: the file system.

```
Architect ──writes─▶ docs/SESSION-XX.md
                    docs/HINT-XX.md
                          │
                          ▼
                   ┌──reads──┐
                   │         │
                Executor   Auditor (later)
                   │
                   ▼
            ──writes──▶ code, commits
                       RPT-XX.md
                          │
                          ▼
                   ┌──reads──┐
                   │         │
                Auditor   Refiner (optional, P3)
                   │
                   ▼
            ──writes──▶ RPT-XX-VERIFY.md
                          │
                          ▼
                       Refiner (if P3 enabled)
                       reads only the spec and the
                       post-P2 codebase, NOT the
                       reports above
                          │
                          ▼
                   ──writes──▶ RPT-XX-REFINE.md
                                   │
                                   ▼
                               Architect (next planning round)
```

No agent shares memory with another. No in-RAM state. No message bus other than markdown files. This is the **one design choice** that makes the framework resumable, auditable, and resilient to crashes.

---

## What none of the agents do

- **Talk to each other directly.** They communicate only via files.
- **Modify the framework's own configuration files** (`CLAUDE.md`, `pilot/config.yaml`). The Curator proposes changes to `CLAUDE.md`, but the human accepts them.
- **Operate outside their scope.** The Auditor doesn't write code. The Refiner doesn't run tests. The Curator doesn't audit. Each agent has one job.

This separation of concerns is what makes the framework reason-able. When something goes wrong, you can ask "which agent failed?" and the answer is unambiguous.

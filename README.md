# Trivium Lux Loop

**A file-based four-agent framework for Claude Code that learns from itself.**

🇬🇧 English · [🇮🇹 Italiano](README.it.md)

Three agents in a hot loop, one daemon on the side. They don't chat — they pass messages through markdown files. The file system *is* the message bus, which means everything is auditable with `cat` and versionable with `git`.

Between agents: English structural keys + Simplified Chinese value content. To the human: rich, articulate prose in whatever language you're chatting in. The Chinese encoding is a token-density trick — see [docs/compact-protocol.md](docs/compact-protocol.md).

---

## The problem this solves

You're running long coding sessions with Claude Code. Three failure modes keep biting you:

1. **Context collapse** — the agent blows past its budget mid-task and auto-compact wipes half the work.
2. **Hidden bugs** — the first pass declares success; the second pass finds the keyword matcher was 72% broken.
3. **Rule bloat** — your `CLAUDE.md` grows from 80 lines to 800, most of which describe bugs that were fixed months ago but never got retired.

Trivium Lux Loop addresses all three with a workflow battle-tested across ~300 Claude Code sessions on a real marketplace codebase (see [examples/case-study.md](examples/case-study.md)).

---

## Architecture in one picture

```
   ┌───────────┐       ┌───────────┐       ┌───────────┐
   │ Architect │       │ Executor  │       │  Auditor  │
   │   plans   │       │   codes   │       │  verifies │
   └─────┬─────┘       └─────┬─────┘       └─────┬─────┘
         │                   │                   │
         ▼                   ▼                   ▼
   ┌─────────────────────────────────────────────────┐
   │              FILE SYSTEM BUS                    │
   │  CLAUDE.md  │   docs/*.md   │   RPT-*.md        │
   │  (rules)    │  (task queue) │  (reports)        │
   └─────────────────────────────────────────────────┘
                         ▲
                         │   activates when CLAUDE.md > threshold
                         │
                   ┌───────────┐
                   │  Curator  │  (daemon, off-loop)
                   │  prunes   │
                   └───────────┘
```

See [AGENTS.md](AGENTS.md) for the full role definitions.

---

## Quickstart

**Prerequisites:** Claude Code installed (`npm i -g @anthropic-ai/claude-code`), a project with a `docs/` folder, `bash`.

```bash
# 1. Copy into your project
cp -r trivium-lux-loop/rules/CLAUDE.md.template /path/to/your/project/CLAUDE.md
cp -r trivium-lux-loop/scripts/ /path/to/your/project/scripts/
mkdir -p /path/to/your/project/docs

# 2. Customize CLAUDE.md with your project context
$EDITOR /path/to/your/project/CLAUDE.md

# 3. Create your first task (Architect session in claude.ai produces the TASK file)
./scripts/new-task.sh fix-auth-jwt

# 4. Paste the generated prompt into Claude Code (Sonnet)
claude --dangerously-skip-permissions

# 5. After the Executor session ends, run the Auditor
./scripts/start-audit.sh fix-auth-jwt

# 6. Periodically, when CLAUDE.md exceeds threshold
./scripts/run-curator.sh
```

---

## The four agents

| Agent | Model (suggested) | When | Writes |
|-------|-------------------|------|--------|
| **Architect** | Opus (chat) | Planning phase | `docs/TASK-*.md` |
| **Executor** | Sonnet (Claude Code) | Each work session | `RPT-*.md` |
| **Auditor** | Opus 4.x (Claude Code) | After every Executor | `RPT-*-VERIFY.md` |
| **Curator** | Sonnet (Claude Code) | When `CLAUDE.md` > N lines | Updated `CLAUDE.md` + `retired-rules.md` |

Full details in [AGENTS.md](AGENTS.md).

---

## Block mode — for TASK files too long for a single session

When a TASK file exceeds ~250 lines, a single Executor session can't read it AND do the work AND write the report within budget. Block mode solves this by splitting the TASK into self-contained blocks, each executed in a fresh session with only the previous block's verify report as carry-over context.

```bash
# Automatic split via Anthropic API (requires ANTHROPIC_API_KEY)
./scripts/split-task.sh my-long-task

# Then alternate Executor/Auditor on each block; next.sh figures out which
./scripts/next.sh my-long-task   # prints next prompt
# (paste into Claude Code, run, return)
./scripts/next.sh my-long-task   # prints next prompt (now for Auditor)
# ... continue until all blocks done ...

# Consolidate
./scripts/finalize.sh my-long-task
```

Short tasks (under 250 lines) run in single-session mode — no split, no orchestration overhead. See [docs/block-mode.md](docs/block-mode.md) for the full design.

---

## Why this works when other agent frameworks don't

Most agentic frameworks keep state in RAM or a database. That works until something crashes or context fills up, at which point you lose the thread. Trivium Lux Loop never holds state outside the file system, so:

- You can **stop and resume** any session on any machine at any time.
- **Git** is your audit log — every agent's contribution is a commit.
- **No orchestrator** to configure; `bash` + `cat` is the runtime.
- **The rules file prunes itself** via the Curator, so knowledge doesn't ossify into bloat.
- **Agent-to-agent messages use English keys + Chinese values** (see [compact-protocol.md](docs/compact-protocol.md)) — 15-30% token savings on prose-heavy intermediate files, on top of the savings from structured notation. Human-facing output always stays in rich prose. **Note:** the token savings matter most for API users who pay per-token. On flat-rate plans (Claude Pro/Max/Team) the direct cost benefit is zero, but you still gain usable context headroom per session — less tokens burned on intermediate files means more room for the actual work before auto-compact kicks in. Optional for flat-plan users, recommended for API users.

The last two points are what other frameworks miss. Read [docs/curator-protocol.md](docs/curator-protocol.md) and [docs/compact-protocol.md](docs/compact-protocol.md) for the designs.

---

## The three rules that make or break it

Empirically, three rules account for ~90% of the quality gain:

1. **Stop at 50% context** (40% on Opus — it burns tokens faster). Write the session report *before* stopping, never after. See [docs/context-budget.md](docs/context-budget.md).
2. **Double-pass everything.** The Auditor is not optional. First-pass work looks done; second-pass work *is* done. See [docs/why-double-pass.md](docs/why-double-pass.md).
3. **Task first, bonus after.** Complete the requested work *before* scrutinizing undocumented adjacent code. Never let bonus findings starve the primary task. See [prompts/executor.md](prompts/executor.md).

Everything else in this repo supports these three rules.

---

## Status

v0.1 — battle-tested on a single production codebase, published for feedback. PRs welcome, especially for:

- Language-specific Curator verification scripts (Python, Go, Rust, TS)
- Integration with CI so the Auditor runs automatically on PRs
- Scoring metrics (ratio of bugs found in pass-1 vs pass-2 as a project-maturity signal)

---

## Sponsor

Built by **[Lux Lab S.r.l.](https://luxlab.it)** — the company behind the ZBUY marketplace and this methodology. If Trivium Lux Loop saved your team hours, consider checking out what Lux Lab is building.

---

## License

MIT. See [LICENSE](LICENSE).

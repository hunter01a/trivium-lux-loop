# Trivium Lux Loop

**A file-based four-agent framework for Claude Code that learns from itself. Now with autonomous tmux orchestration.**

🇬🇧 English · [🇮🇹 Italiano](README.it.md)

Three agents in a hot loop, one daemon on the side, one optional pilot in tmux that runs the whole thing while you sleep. They don't chat — they pass messages through markdown files. The file system *is* the message bus, which means everything is auditable with `cat` and versionable with `git`.

Between agents: English structural keys + Simplified Chinese value content. To the human: rich, articulate prose in whatever language you're chatting in. The Chinese encoding is a token-density trick — see [docs/compact-protocol.md](docs/compact-protocol.md).

---

## The problem this solves

You're running long coding sessions with Claude Code. Five failure modes keep biting you:

1. **Context collapse** — the agent blows past its budget mid-task and auto-compact wipes half the work.
2. **Hidden bugs** — the first pass declares success; the second pass finds the keyword matcher was 72% broken.
3. **Stuck in debug mode** — after reading a wiki full of "fix this, fix that", the agent's context is poisoned with bug-fixing energy. It misses obvious refinements that fresh eyes would catch.
4. **Babysitting fatigue** — orchestrating 8+ sessions by hand, copy-pasting prompts, watching panes for completion. Hours of human attention for work that should run unattended.
5. **Rule bloat** — your `CLAUDE.md` grows from 80 lines to 800, most of which describe bugs that were fixed months ago but never got retired.

Trivium Lux Loop addresses all of these with a workflow battle-tested across ~300 Claude Code sessions on two real production codebases. See [examples/case-study-zbuy.md](examples/case-study-zbuy.md) (manual mode, marketplace, ~6 months) and [examples/case-study-luxlab-v2.md](examples/case-study-luxlab-v2.md) (autonomous mode, FastAPI rewrite, May 2026).

---

## Who is this for

This framework is opinionated. It's not for everyone. Be honest with yourself before adopting it.

### Good fit

- **Solo developer with a serious project.** You have a production codebase, you want the quality of a five-person team without hiring four people.
- **Non-technical founder orchestrating Claude Code.** You know what you want shipped. You don't write code yourself. The framework lets you delegate writing while staying in control of quality and scope. (This is the LuxLab case study.)
- **Team handling a critical migration or rewrite.** You want correctness over velocity. Bugs caught in pass 2 cost less than bugs caught in production.
- **Project with a defined backlog.** Ten sessions or more, planned in advance. Below five sessions the orchestration overhead isn't worth it.

### Bad fit

- **One-shot scripts or single files.** Use claude.ai chat directly — the framework is heavier than the task.
- **Quick experiments, hobby code.** No payoff for the setup.
- **Zero API budget.** Claude Pro at $20/mo is the floor; below that, just use the free tier without this.
- **You're not willing to read a `RPT-*.md` file before merging.** The framework's value comes from reviewing the agents' work. If you're going to merge blind, skip this.

---

## Cost reality

Plans and what they unlock:

| Plan | $/month | Use case |
|------|---------|----------|
| **Pro** | $20 | Manual mode, small sessions, single project |
| **Max 5x** | $100 | Single dev, manual mode, serious project |
| **Max 20x** | $200 | Autonomous mode overnight, multi-project, sweet spot |
| **API pay-per-token** | variable | Required for the Pilot's auto-split and the Classifier agent (even if you also have a Max plan) |

Real numbers from the LuxLab v2 rewrite (FastAPI + SQLAlchemy 2.0 async, May 2026):

- **13 triple-pass sessions on Max 20x:** roughly 5-7 days of real work, no API charges on top.
- **Same workload on API pay-per-token (Sonnet 4.6 estimated):** approximately €50-70.
- **Autonomous mode with the v0.3 Classifier agent:** +€2-5 per autonomous session for the classifier's API calls (small overhead, big reliability gain).
- **Block-mode auto-split via Anthropic API:** roughly €0.20-0.50 per split (Sonnet 4.6).

Triple pass costs about **1.5×** the tokens of a single pass. The third pass on a fresh context is usually short — it's a refinement scan, not a full implementation. If you're on a flat-rate plan (Pro/Max/Team) the extra cost is zero in dollars; you trade some weekly usage budget instead.

**If your project is critical, this trade is worth it. If your project is exploratory, run single-pass and skip the framework.**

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
                          ▲
                          │   optional: orchestrates above agents
                          │   in tmux, autonomously
                          │
                    ┌───────────┐
                    │   Pilot   │  (autonomous mode, v0.3+)
                    │  watches  │  + Classifier agent (experimental)
                    └───────────┘
```

See [AGENTS.md](AGENTS.md) for the full role definitions and [docs/autonomous-mode.md](docs/autonomous-mode.md) for the Pilot.

---

## Two ways to run it

**Manual mode** (v0.1+) — you read the prompts, paste them into Claude Code, return after each session. Maximum control, maximum involvement. Best for high-stakes work where you want to validate every step.

**Autonomous mode** (v0.3+, early access) — a `pilot.sh` script orchestrates Claude Code in tmux, runs sessions back-to-back, watches context budget, splits sessions on the fly when they exceed threshold, detects completion via flag files. You start it before bed; you wake up to a stack of reports. Best for projects with a clear backlog of well-scoped sessions.

Both modes use the same four agents and the same file-based bus. You can switch between them per project, per task, even mid-task.

---

## Quickstart — manual mode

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

## Quickstart — autonomous mode (v0.3, early access)

**Additional prerequisites:** Linux or macOS, `tmux`, `ANTHROPIC_API_KEY` for on-the-fly task splitting and the Classifier agent.

```bash
# 1. One-time setup (same as manual mode, plus pilot scripts)
cp -r trivium-lux-loop/scripts/pilot.sh /path/to/your/project/scripts/
cp -r trivium-lux-loop/scripts/watcher.sh /path/to/your/project/scripts/

# 2. Verify the patches are in place (this is non-negotiable — see Lessons below)
./scripts/verify-pilot-integrity.sh

# 3. Prepare your session backlog as docs/SESSION-*.md files
ls docs/SESSION-*.md
# docs/SESSION-01-AUTH.md
# docs/SESSION-02-PRODUCTS.md
# ...

# 4. Launch the pilot (it forks tmux, runs sessions sequentially)
./scripts/pilot.sh --start-from SESSION-01

# 5. Go to bed. The pilot:
#    - launches Claude Code per session
#    - watches context% via the watcher
#    - splits any session that exceeds 50% mid-task
#    - detects completion via .flags/SESSION-XX.done + RPT >= 1000 bytes
#    - moves to the next session
#    - the optional Classifier agent (Anthropic API) decides on failures
#      whether to retry, fix env, or halt and notify
#    - stops on persistent failures, never on flakes

# 6. Morning: read .reports/SESSION-*.md and validate
```

The pilot is **opinionated**: it expects file flags, not string matches in the pane (string matches give false positives — see [docs/lessons.md](docs/lessons.md) for the bug story). Reports under 1000 bytes are treated as failures. Two consecutive failures on the same session halt the pilot.

See [docs/autonomous-mode.md](docs/autonomous-mode.md) for the full design + tuning guide.

---

## The four agents

| Agent | Model (suggested) | When | Writes |
|-------|-------------------|------|--------|
| **Architect** | Opus (chat) | Planning phase | `docs/SESSION-*.md`, `docs/HINT-*.md` |
| **Executor** | Sonnet or Opus (Claude Code) | Each work session | `RPT-*.md` |
| **Auditor** | Opus 4.x (Claude Code) | After every Executor | `RPT-*-VERIFY.md` |
| **Curator** | Sonnet (Claude Code) | When `CLAUDE.md` > N lines | Updated `CLAUDE.md` + `retired-rules.md` |

The optional **Pilot** (v0.3+) is not an agent — it's a bash daemon that runs the above three in tmux. The optional **Classifier** (v0.3+ experimental) is a thin Claude API agent that the Pilot calls only when a session fails, to decide retry / fix-env / halt. See [AGENTS.md](AGENTS.md).

---

## Block mode — for TASK files too long for a single session

When a SESSION file exceeds ~250 lines, a single Executor session can't read it AND do the work AND write the report within budget. Block mode solves this by splitting the SESSION into self-contained blocks, each executed in a fresh session with only the previous block's verify report as carry-over context.

```bash
# Manual: pre-split via Anthropic API (requires ANTHROPIC_API_KEY)
./scripts/split-task.sh my-long-task

# Autonomous: pilot.sh splits on the fly when context exceeds 50%
./scripts/pilot.sh --auto-split
```

Short tasks (under 250 lines) run in single-session mode — no split, no orchestration overhead. See [docs/block-mode.md](docs/block-mode.md) for the full design.

---

## The three rules that make or break it

Empirically, three rules account for ~90% of the quality gain:

1. **Stop at 50% context** (40% on Opus — it burns tokens faster). Write the session report *before* stopping, never after. See [docs/context-budget.md](docs/context-budget.md).
2. **Triple-pass, not double-pass** (v0.3 update — see below). The Auditor is not optional, and the Refiner pass is what catches what the Auditor's bug-tunnel missed.
3. **Task first, bonus after.** Complete the requested work *before* scrutinizing undocumented adjacent code. Never let bonus findings starve the primary task. See [prompts/executor.md](prompts/executor.md).

Everything else in this repo supports these three rules.

---

## Triple pass — what changed in v0.3

v0.1–v0.2 ran a **double pass**: P1 implements (Executor), P2 verifies (Auditor). It works, but it has a known weakness: the Auditor reads the same problem MDs the Executor read, so its mental model is biased by the same set of known bugs. It catches what the Executor missed *within that bug frame*. It rarely catches refinements *outside* that frame.

v0.3 introduces a third pass:

- **P1 — Implement.** Full context: SESSION + HINT + CLAUDE.md + relevant problem MDs. Executor codes.
- **P2 — Verify.** Full context: same as P1, plus P1's git diff and reports. Auditor runs smoke tests, checks every DoD bullet, fails fast on regressions.
- **P3 — Refine** *(new)*. Fresh context: only the SESSION spec + the post-P2 codebase. **No problem MDs, no bug history, no `CLAUDE.md` clutter.** A fresh Executor reads the spec and the working code and asks: "given this is now done, what would I improve?" Findings: dead code, missing edge cases, naming, performance, comment gaps, refactor opportunities. Optional, fast, often catches things P1 and P2 both missed because they were too close to the bugs.

P3 is **not** another debugging pass. It's a refinement pass executed by an agent that doesn't know what was hard. Run it on core sessions; skip it on trivial ones. See [docs/triple-pass.md](docs/triple-pass.md).

---

## Why this works when other agent frameworks don't

Most agentic frameworks keep state in RAM or a database. That works until something crashes or context fills up, at which point you lose the thread. Trivium Lux Loop never holds state outside the file system, so:

- You can **stop and resume** any session on any machine at any time.
- **Git** is your audit log — every agent's contribution is a commit.
- **No orchestrator to configure.** `bash` + `cat` + (optionally) `tmux` is the runtime. No YAML, no DAG, no graph.
- **The rules file prunes itself** via the Curator, so knowledge doesn't ossify into bloat.
- **The Pilot daemon is dumb on purpose.** It detects completion via flag files (not string matches), validates report size, fails on persistent failures, and otherwise stays out of the way. See [docs/lessons.md](docs/lessons.md) for why the obvious approach (grep the tmux pane) doesn't work.
- **The Classifier agent is opt-in and bounded.** When the Pilot would otherwise halt, the Classifier reads the failed session's pane + report (if any) and returns one of `retry / fix-env / halt-notify`. It does not rewrite code or specs. v0.4 will explore broader self-healing — see Status below.
- **Agent-to-agent messages use English keys + Chinese values** (see [compact-protocol.md](docs/compact-protocol.md)) — 15-30% token savings on prose-heavy intermediate files. The cost benefit matters most for API users. On flat plans (Pro/Max/Team) the gain is in usable context headroom, not in dollars. Optional for flat-plan users, recommended for API users.

---

## Case studies

- **[ZBUY marketplace](examples/case-study-zbuy.md)** — Italian B2B fashion marketplace, ~6 months of manual-mode sessions, ~300 Claude Code runs, the codebase where the framework was first formalized.
- **[LuxLab v2 rewrite](examples/case-study-luxlab-v2.md)** — FastAPI + SQLAlchemy 2.0 async rewrite of a Flask backend, May 2026, the first project run end-to-end in autonomous mode. Includes the bug stories behind flag-file completion detection and deployment-drift verification — both real failures, both shaped the design.

Both case studies report concrete numbers: tokens consumed, dollars spent, sessions split, bugs caught per pass, time elapsed wall-clock, what failed and how it was fixed.

---

## Status

**v0.3 — release candidate.**

| Feature | Status |
|---------|--------|
| Triple pass | Production-ready |
| Block mode (manual + auto-split) | Production-ready |
| Curator self-pruning | Production-ready |
| Autonomous mode (Pilot + Watcher + flag-file detection) | Early access — one project end-to-end at time of writing |
| Classifier agent (Level 1 self-healing: retry / fix-env / halt-notify) | Experimental — disabled by default, opt-in via `--enable-classifier` |
| Auto-fix agent (Level 2 self-healing: env fix + retry) | v0.4 roadmap |
| Re-architect agent (Level 3 self-healing: rewrites SESSION specs) | v0.4 roadmap, research |

PRs welcome, especially for:

- Language-specific Curator verification scripts (Python, Go, Rust, TS)
- Integration with CI so the Auditor runs automatically on PRs
- Scoring metrics (ratio of bugs found in P1 vs P2 vs P3 as a project-maturity signal)
- Windows support for the Pilot (currently Linux/macOS only — `tmux` dependency)

---

## Sponsor

Built by **[Lux Lab S.r.l.](https://luxlab.it)** — the company behind the ZBUY marketplace and this methodology. If Trivium Lux Loop saved your team hours, consider checking out what Lux Lab is building.

---

## License

MIT. See [LICENSE](LICENSE).

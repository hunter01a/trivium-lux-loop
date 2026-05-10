# Autonomous Mode

Autonomous mode runs Trivium Lux Loop without a human in the loop after launch. You queue a backlog of sessions. The **Pilot** orchestrates them in `tmux`. The **Watcher** monitors each session for context budget overruns. The **Splitter** divides oversized sessions on the fly. The **Classifier** (experimental, opt-in) reads failures and decides whether to retry, fix the environment, or halt and notify you.

This document describes the design, the failure modes that shaped it, and the operational workflow.

---

## When autonomous mode is the right choice

**Yes:**
- You have ten or more well-scoped sessions queued up
- You can validate the output the next morning
- You're on a Max 5x or Max 20x plan (the Pilot runs many Claude Code sessions back-to-back)
- The project has a clean baseline that compiles/runs (so audit sessions can `import` the modules they're auditing)

**No:**
- You're still figuring out the architecture (the Architect is human in this framework — autonomous mode doesn't replace planning)
- You haven't run the same sessions in manual mode yet to establish a baseline (autonomous mode amplifies whatever discipline you already have, including the lack of it)
- You're on Pro plan with no API credits (the Pilot's auto-split feature requires `ANTHROPIC_API_KEY`)

---

## Architecture

```
                  ┌─────────────────┐
                  │     Pilot       │
                  │   (pilot.sh)    │
                  │                 │
                  │ reads queue,    │
                  │ launches each   │
                  │ session in      │
                  │ its own tmux    │
                  └────────┬────────┘
                           │
              ┌────────────┼────────────┐
              │            │            │
              ▼            ▼            ▼
        ┌─────────┐  ┌─────────┐  ┌─────────┐
        │ Worker  │  │ Watcher │  │ Splitter│
        │  tmux   │  │  tmux   │  │ (on     │
        │         │  │         │  │ demand) │
        │ runs    │  │ polls   │  │         │
        │ Claude  │  │ flags + │  │ calls   │
        │ Code    │  │ report  │  │ Claude  │
        │         │  │ size    │  │ API to  │
        │         │  │         │  │ split   │
        │         │  │         │  │ SESSION │
        └─────────┘  └─────────┘  └─────────┘
              │            │
              │            │   on failure (opt-in)
              │            ▼
              │      ┌──────────┐
              │      │Classifier│
              │      │  agent   │
              │      │          │
              │      │ Anthropic│
              │      │ API call │
              │      │          │
              │      │ returns: │
              │      │ retry /  │
              │      │ fix-env /│
              │      │ halt     │
              │      └──────────┘
              ▼
       ┌──────────────┐
       │ File system  │
       │              │
       │ .flags/      │
       │ .reports/    │
       │ .audits/     │
       │ .logs/       │
       └──────────────┘
```

---

## How a single session runs

1. **Pilot picks the next entry** from `pilot/config.yaml` queue.
2. **Pilot launches the Worker tmux**: a fresh Claude Code session running `claude --dangerously-skip-permissions` with the session prompt as input.
3. **Pilot launches the Watcher tmux**: a small bash daemon that polls every 30 seconds.
4. **The session prompt** ends with a tail like:
   ```
   When you have completed all DoD bullets and committed:
   touch .flags/SESSION-XX.done
   stat -c %s .reports/RPT-XX.md
   ```
5. **The Watcher** detects completion when both:
   - `.flags/SESSION-XX.done` exists
   - `.reports/RPT-XX.md` is at least 1000 bytes
6. **The Watcher** kills the Worker tmux as soon as completion is detected.
7. **The Pilot** records the result, advances the queue, repeats.

If the Worker exceeds context budget mid-session, the Watcher detects it (by reading the Worker's status file, which Claude Code writes), kills the Worker, calls the Splitter to divide the SESSION into PART-A and PART-B, and the Pilot enqueues PART-A and PART-B at the head of the queue. Recursion is bounded at 4 levels — if a SESSION needs to be split more than 4 times, the Pilot halts.

---

## Completion detection — the file-flag protocol

This is the most important design choice in autonomous mode, and it exists because the obvious alternative (string-match on the tmux pane buffer) failed in production. See `docs/lessons.md` Lesson 1 for the full story.

The protocol:

1. The session prompt ends with `touch .flags/SESSION-XX.done && stat -c %s .reports/RPT-XX.md`.
2. The Watcher polls `.flags/SESSION-XX.done` every 30 seconds.
3. When the flag exists, the Watcher checks `stat -c %s .reports/RPT-XX.md`.
4. Completion requires both: the flag AND the report ≥ 1000 bytes.

Both conditions are necessary:
- The flag alone is insufficient: Claude could `touch` it accidentally during exploration, or the prompt could be echoed in a way that re-runs the `touch` from a quote.
- The size check alone is insufficient: a stale `RPT-XX.md` from a previous run might already exceed 1000 bytes.

Together, they're robust. False positives have not been observed since this protocol replaced string-match.

---

## Splitting on the fly

When the Watcher detects that the Worker's context budget is exceeded (typically 50% on Sonnet, 40% on Opus — see `docs/context-budget.md`), it:

1. Sends `SIGUSR2` to the Worker, which triggers the Worker's "write partial report and exit" handler.
2. Waits for the partial report to appear.
3. Calls the Splitter (`pilot/splitter.py`).

The Splitter:

1. Reads `docs/SESSION-XX.md` (the original spec)
2. Reads the partial report (what got done so far)
3. Calls the Anthropic API (Sonnet 4.6) with a prompt that produces:
   - `docs/SESSION-XX-PART-A.md` (what's already done — short, references the existing commits)
   - `docs/SESSION-XX-PART-B.md` (what remains — full scope, fresh context)
4. Writes both files
5. Exits with the new SESSION ids

The Pilot enqueues PART-A and PART-B at the head of the queue. PART-A is usually trivial (it's "this part is done, here are the commits"). PART-B runs in a fresh Claude Code session as if it were any other session.

Cost per split: roughly €0.20-0.50 depending on the original spec size. The split itself takes 5-15 seconds.

---

## The Classifier agent (experimental, opt-in)

When the Pilot would otherwise halt (e.g. a session failed, the file flag never appeared, the report stayed under 1000 bytes), the Classifier agent — if enabled — reads:

- The Worker's tmux pane buffer (last ~500 lines)
- The systemd journal for any service the SESSION touched
- The current `git status` and `git log -10`
- The `.reports/RPT-XX.md` if it exists (even partial)

It calls the Anthropic API with a prompt that returns one of:

- **`retry`** — the failure is transient (network blip, GitHub rate limit, DB lock). Re-run the same SESSION as-is.
- **`fix-env`** — the failure is a known environment issue (missing dependency, broken `.env`, expired credential). The Classifier emits a fix command (e.g. `pip install <package>`), the Pilot runs it, then retries.
- **`halt-notify`** — the failure is a code bug or unknown issue. The Classifier writes a structured `INCIDENT-XX.md` with its analysis. The Pilot stops the queue and waits for human review.

Crucially, the Classifier **does not write code**. It does not modify SESSION specs. It does not patch the codebase. Its only outputs are: a one-of-three decision, an optional `fix-env` command, and a markdown incident report.

The Classifier is **disabled by default**. Enable with `--enable-classifier` on the Pilot CLI, or set `enable_classifier: true` in `pilot/config.yaml`.

Cost per classification: approximately €0.10-0.30. Classifications happen only on failures, so for a clean run the cost is zero. For a run with one or two transient failures the cost is negligible. For a run with many failures, the Classifier itself would halt the queue early — the cost stays bounded.

Levels 2 (auto-fix) and 3 (re-architect) are v0.4 roadmap. They are research-grade: an agent that rewrites code or specs autonomously is much harder to bound. v0.3 deliberately stops at Level 1.

---

## Configuration

`pilot/config.yaml`:

```yaml
# Pilot configuration

queue:
  - id: SESSION-AUTH
    triple_pass: true        # run P1 + P2 + P3
    timeout_minutes: 30
  - id: SESSION-LOGGING
    triple_pass: false       # P1 + P2 only
    timeout_minutes: 15
  - id: SESSION-BILLING
    triple_pass: true
    timeout_minutes: 45

behavior:
  stop_on_failure: true        # halt the queue on the first session that fails
  enable_classifier: false     # opt-in to v0.3 experimental Level 1 self-healing
  context_budget_pct: 50       # Sonnet default; use 40 for Opus-heavy queues
  max_split_depth: 4           # bounded recursion for on-the-fly splits
  flag_min_report_bytes: 1000  # completion validation

paths:
  sessions_dir: docs           # where SESSION-*.md and HINT-*.md live
  reports_dir: .reports        # where Workers write RPT-*.md
  audits_dir: .audits          # where Auditor reads/writes (if separate)
  flags_dir: .flags            # where completion flags land
  logs_dir: .logs              # pilot's own logs
```

---

## Operational checklist

Before launching:

```bash
# 1. Verify the Pilot's integrity (see lessons.md Lesson 2)
./scripts/verify-pilot-integrity.sh

# 2. Make sure your SESSION specs are all written and reviewed
ls docs/SESSION-*.md
wc -l docs/SESSION-*.md   # any over 250 lines should pre-split via scripts/split-task.sh

# 3. Make sure the codebase compiles / imports cleanly
python3 -c "from app.main import app"   # or your stack's equivalent

# 4. Make sure git is clean
git status   # should report clean working tree

# 5. Dry-run the Pilot
python3 pilot/pilot.py --config pilot/config.yaml --dry-run
```

Launch:

```bash
sudo -u <runuser> tmux new-session -d -s pilot-run \
  'cd /path/to/project && python3 pilot/pilot.py --config pilot/config.yaml'
sudo -u <runuser> tmux attach -t pilot-run
```

Detach without stopping: `Ctrl-b d`.
Re-attach later: `tmux attach -t pilot-run`.
Hard stop: `tmux kill-session -t pilot-run`.

---

## What to look at the next morning

In order:

1. `.logs/pilot-*.log` — high-level timeline. Did the queue complete? Were there any halts?
2. `git log --oneline | head -50` — what got committed. Each session should produce a coherent stack of small commits.
3. `.reports/RPT-*.md` for every completed session — read at least the headlines and the "what's open" section.
4. Run your own smoke tests against the live service. The Auditor checks the DoD, but it can't notice that your service feels slow or that the new endpoint returns the wrong content-type for some clients.
5. If the Classifier was enabled and produced any `INCIDENT-*.md`, read those carefully. The Classifier is bounded; if it halted, it had a reason.

If everything looks good, push. If something's off, the worst case is `git reset --hard <last-good-commit>` and re-run that session manually.

---

## What's been tested and what hasn't

**Tested**:
- End-to-end run of 8 audit + 7 work sessions in 1h 56min on a single Linux VM with Max 20x subscription (LuxLab v2 hybrid pilot, May 10, 2026)
- File-flag detection with 1000-byte minimum report size
- The two failure modes documented in `docs/lessons.md`

**Not yet tested**:
- The Splitter on a real over-budget session (in the LuxLab run, no session went over)
- The Classifier on a real production failure
- Windows (tmux dependency, won't run as-is)
- Long-running queues (>20 sessions, >8h wall-clock)
- Multiple Pilots running concurrently on the same project (race conditions on `.flags/`)

If you exercise any of the "not yet tested" paths and something fails, please open an issue with the log and the `.reports/`. Each new failure becomes a `docs/lessons.md` entry.

# Context Budget

Empirically, the single highest-leverage rule in this framework is **stop at 50% of the model's context window**, on average. On Opus, drop that to 40% — Opus burns tokens faster on the same task. Everything else this framework prescribes is downstream of this rule.

This document explains why, what "stop" means, and how to operationalize it in manual and autonomous modes.

---

## Why 50%

A Claude Code session that crosses ~50% of its context window enters a degraded state. Specifically:

- **Recall on the early part of the session drops noticeably.** Files you read at minute 2 are recalled less reliably at minute 40. This is true for all transformer LLMs, but Claude Code surfaces it because each tool call brings new content into context that pushes earlier content further from the attention window.

- **Auto-compact may fire mid-task.** Claude Code's auto-compact summarizes earlier turns when context approaches the limit. This is a feature, not a bug, but the summary is lossy: specific identifiers, file paths, and exact quotes get smoothed over. If your session was tracking 12 files, post-compact it might only "remember" the 3 it touched most recently.

- **Quality of new code drops.** This is harder to measure precisely, but consistent across sessions: the last 30% of a context-saturated session produces shorter, more generic, and more error-prone output than the first 30%.

The 50% threshold is empirical, not theoretical. It comes from running ~300 Claude Code sessions on a real codebase and noticing that sessions stopped near 50% produced cleaner results than sessions stopped near 80%, even though the 80% sessions did more work in absolute terms.

For Opus, the threshold drops to 40% because Opus uses more tokens per "step of thinking" — roughly 1.3-1.5× a comparable Sonnet task. The 50% rule is calibrated for Sonnet; Opus needs the headroom adjustment.

---

## What "stop" means

When the Watcher (autonomous mode) or your own attention (manual mode) detects that a session is approaching the budget, the session must:

1. **Stop attempting new work.** Do not start a new file. Do not run a new tool call that will return more than a few hundred bytes.
2. **Write the session report first, before anything else.** This is non-negotiable. The report must be written *while* the session still has clean recall of what happened, not after auto-compact has summarized the early turns into oblivion.
3. **Commit any in-progress work** if it's at a clean checkpoint. If it isn't, document in the report exactly where things were left so the next session can pick up.
4. **Exit cleanly.** The Watcher will detect exit via the file flag. If the session is dropped without writing the flag, the Watcher will eventually time out, but the report won't exist.

The **report-first** rule is the most violated one. The natural impulse is to "finish this one more thing" and then write the report. By the time the "one more thing" is done, the context is at 65% and the report is hasty, generic, and missing details. Don't.

---

## How to know you're at 50%

In manual mode, Claude Code shows a context indicator in the bottom-right of the terminal (a horizontal bar that fills as context grows). You can see it. Watch it.

In autonomous mode, the Watcher polls Claude Code's status file (`~/.claude/status.json`) every 30 seconds and reads the `context_used_pct` field. When it crosses the configured threshold (`context_budget_pct` in `pilot/config.yaml`, default 50), the Watcher sends `SIGUSR2` to the Worker, which Claude Code traps as "write partial report and exit cleanly".

If you're in manual mode and you don't trust your ability to watch the indicator (it's easy to miss when you're focused on the work), use `scripts/budget-poll.sh`:

```bash
./scripts/budget-poll.sh 50  # alerts when context exceeds 50%
```

It runs in a separate tmux pane and prints a loud warning when the threshold is crossed.

---

## What if I have a long task that genuinely needs more than 50% of one context?

Use **block mode** (see `docs/block-mode.md`). Pre-split the task into self-contained blocks, each runnable in a fresh context. Each block carries forward only the previous block's verify report — not the previous block's full content.

Block mode is opt-in for tasks you know are long. The Pilot can also auto-split on the fly when a session unexpectedly approaches the budget mid-flight; in that case the Splitter reads the partial report and the original spec and produces PART-A (already done) and PART-B (remaining).

Block mode is the only sanctioned way to exceed 50% of a single session's budget. Anything else — disabling the threshold, ignoring the indicator, "just a bit more" — produces the degraded state and degrades the quality of the entire session, not just the part past 50%.

---

## Why not 80%? Why not 30%?

We tested both empirically over the course of the ZBUY case study (~300 sessions).

**80% threshold**: produced higher absolute output per session (more files touched, more lines of code) but a measurably higher rate of bugs caught in pass-2. The pass-2 catches were exactly the kind that point to context degradation: missed cross-file consistency, forgotten constraints from the SESSION spec, references to the wrong table name or wrong endpoint. Sessions stopped at 80% routinely had to be partly redone.

**30% threshold**: produced cleaner output per session but fragmented the work across more sessions. The total time per "logical task" went up because each session had startup cost (reading the spec, the rules file, the relevant code). For complex tasks this turned into a death-by-a-thousand-fragments problem.

**50% (Sonnet) and 40% (Opus)**: best balance. Sessions are big enough to do meaningful work in one go, but small enough to keep clean recall.

These numbers may need to be retuned for future Claude versions. v0.3 calibrates for Claude Sonnet 4.6 and Claude Opus 4.6.

---

## What about Opus 4.7?

Anecdotally, Opus 4.7 burns slightly fewer tokens per "step of thinking" than Opus 4.6 — somewhere around 1.2-1.3× Sonnet instead of 1.3-1.5×. So the 40% threshold for Opus may be slightly conservative on 4.7. If you have data on this, please open an issue.

The framework's default remains 40% for Opus regardless of version, because conservative-by-default is the right bias here. You can set it higher in `pilot/config.yaml` if you've measured it.

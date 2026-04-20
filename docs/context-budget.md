# Context budget

The single highest-leverage rule in Trivium. Most failures trace back here.

---

## The rule

- **Stop at 50% context remaining.** (40% on Opus 4.x models — they consume tokens faster.)
- **Write the session report *before* stopping**, not after.
- **If you catch yourself at 15% remaining with no report written, abort and write the report only.** Everything else can wait for the next session.

---

## Why 50%?

Because writing the report costs tokens too. If you burn down to 10% and then try to write a comprehensive report, you'll produce a truncated one. Empirically:

- **>50%** — plenty of room, keep working
- **40-50%** — finish current subtask, then stop
- **20-40%** — write the report now, don't start anything new
- **10-20%** — danger zone, report quality degrades, output truncation likely
- **<10%** — auto-compact imminent, any work done is lost

The 50% rule is calibrated so that even if you misjudge by 20%, you still have time to write a clean report.

---

## Why Opus needs 40% not 50%

Opus tokenizes denser prose and produces longer reasoning traces. The same amount of "remaining work" eats Opus context faster than Sonnet. In practice:

- Sonnet session: 50% stop → ~15-20% used by report writing → ends cleanly around 30% remaining
- Opus session: 40% stop → ~20-25% used by report writing → ends cleanly around 15-20% remaining

The asymmetry is real. Respect it.

---

## How to monitor

Claude Code shows "% context left until auto-compact" in the status line. Check it:

- Every time you finish a subtask
- Every time you're about to read a large file
- Every time you're about to run a long command that will generate a lot of output

If you're writing a report section and the percentage drops noticeably while writing, you're too late — you should have started the report earlier.

---

## The session report is the output

A session without a report is a session that didn't happen, from the next Architect's perspective. No matter how much code was written, if there's no `RPT-*.md` capturing what was done and what remains, the next session has to rediscover everything.

Practical implication: the report is not something you write "if you have time." It's the *deliverable*. Write it.

---

## Task sizing

The context budget interacts with how big a task is. A task file with 10 subtasks cannot be completed in one session, no matter the model. If the Architect gave you 10 subtasks:

1. Do subtasks 1-2 (sometimes 3)
2. Mark the rest as `[TODO]` in the report
3. Stop

The Architect's job is to produce task files that fit one session. But task files drift — some end up larger than planned. Don't compensate by trying to do more; compensate by doing less and reporting clearly.

Rough rule of thumb:
- Simple task (1-line fix, grep/verify): up to 3-4 per session
- Medium task (multi-file logic change): 2 per session
- Complex task (new feature, architecture change): 1 per session, maybe only part of it

---

## Task concurrency

**Never run two Claude Code sessions at once on the same repo.** Not in two terminals, not on two machines sharing the same mounted filesystem. The agents both have write access, and they don't know about each other. Conflicts are silent and produce half-corrupted state that's very hard to debug.

If you need parallelism, split the work by repo or by branch, not by session.

---

## What to do when context is running out mid-subtask

You're in the middle of something important, context is at 15%, the subtask isn't done. Options in order of preference:

1. **Finish only the critical path.** Skip polish, refactor, tests — just get the thing working. Document what was skipped in the report.
2. **Commit what you have and write the report.** Next session picks up from the commit. This is better than trying to squeeze in "just one more fix" that ends up truncated.
3. **Abandon the session.** If you're below 10% and nothing is committed, `Ctrl+C`, don't try to force a report through. Lose the session cleanly rather than producing a half-report that misleads the next Architect.

Option 3 is rare — it means something upstream went wrong (task too big, prompt too long). Diagnose that later.

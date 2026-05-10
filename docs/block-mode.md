# Block Mode

Block mode is the framework's answer to **task files too long for a single Claude Code session**.

The empirical limit (see `docs/context-budget.md`) is roughly 50% of the model's context window. A SESSION spec longer than ~250 lines will, when combined with the rule files and the relevant problem MDs and the necessary file reads, push the Executor past the budget before the work is done. The session degrades and the report becomes hasty.

Block mode pre-emptively splits oversized SESSIONs into self-contained blocks, each runnable in a fresh context, with each block carrying forward only the previous block's verify report — not the full content.

---

## When block mode applies

- A SESSION spec longer than 250 lines
- A SESSION whose Definition of Done has more than 8-10 bullets
- A SESSION that touches more than 8 files in a single conceptual change
- A SESSION you've already tried to run in single-session mode and that hit context budget mid-flight

Below those thresholds, single-session mode is fine. Block mode has overhead — three sessions instead of one, plus a finalize step — and the overhead isn't justified for small tasks.

---

## Manual block mode (pre-split)

```bash
./scripts/split-task.sh SESSION-MIGRATION-V2
```

This calls the Anthropic API (Sonnet 4.6) to split `docs/SESSION-MIGRATION-V2.md` into:

```
docs/SESSION-MIGRATION-V2-BLOCK-1.md
docs/SESSION-MIGRATION-V2-BLOCK-2.md
docs/SESSION-MIGRATION-V2-BLOCK-3.md
```

Each block is self-contained: its own scope, its own DoD bullets, its own smoke tests. The first block typically sets up shared scaffolding (a new model, a new schema). Subsequent blocks build on it.

Run them in order:

```bash
# Block 1: P1 implements
claude --dangerously-skip-permissions
# (paste the prompt from scripts/run-block.sh SESSION-MIGRATION-V2-BLOCK-1)

# Block 1: P2 verifies
./scripts/start-audit.sh SESSION-MIGRATION-V2-BLOCK-1

# Then block 2 in a fresh Claude Code session...
# Block 2 reads RPT-MIGRATION-V2-BLOCK-1-VERIFY.md as its only carry-over.
# It does NOT read SESSION-MIGRATION-V2-BLOCK-1.md or the original SESSION spec.
./scripts/run-block.sh SESSION-MIGRATION-V2-BLOCK-2

# ... and so on.
```

After all blocks pass:

```bash
./scripts/finalize-task.sh SESSION-MIGRATION-V2
```

This consolidates the per-block reports into a single `RPT-MIGRATION-V2-FINAL.md` and tags the resulting commit with `block-mode-completed`.

---

## Autonomous block mode (auto-split on the fly)

In autonomous mode, the Pilot can split sessions **mid-flight** when the Watcher detects the context budget being exceeded.

This happens transparently:

1. Pilot launches `SESSION-MIGRATION-V2`
2. Worker runs, gets to ~50% context, the Watcher notices
3. Watcher sends `SIGUSR2` to the Worker
4. Worker handles the signal: writes `RPT-MIGRATION-V2-PARTIAL.md` and exits cleanly
5. Pilot calls Splitter (`pilot/splitter.py`) which produces:
   - `docs/SESSION-MIGRATION-V2-PART-A.md` ("this is what's already done, here are the commits, validate")
   - `docs/SESSION-MIGRATION-V2-PART-B.md` ("everything that remains, full scope")
6. Pilot enqueues PART-A and PART-B at the head of the queue
7. PART-A runs (typically a fast verify-only pass)
8. PART-B runs as if it were any other session

The recursion is bounded: a SESSION can be auto-split at most 4 times. Beyond that, the Pilot halts with a `INCIDENT-*.md` indicating the SESSION is fundamentally too large and needs manual decomposition.

---

## Why each block reads only the previous verify report

The naive approach is "carry forward the previous block's full content into the next block's context". That defeats the purpose. The next block now starts at 30% context just from reading the previous block, leaves only 20% headroom, and degrades exactly as a single oversized session would.

The framework's approach is asymmetric:

- The previous block produces its own verify report (`RPT-XX-BLOCK-N-VERIFY.md`) — typically 1-3 KB.
- The next block reads only that report as its carry-over context.
- The next block also reads the original SESSION spec (only its own block's section, if the spec is structured that way) and the relevant rule + problem MDs.

The carry-over report is small enough to take negligible context budget. It contains:

- What got done (commit SHAs, file lists, test results)
- What surprised the previous block (decisions made, edge cases discovered)
- What's open for the next block (any TODOs that didn't fit, any unresolved questions)

This is the **bus-coupling, not procedure-call coupling** between blocks: the next block doesn't have to be inside the previous block's mental model, only aware of what got accomplished.

---

## When block mode is the wrong tool

- The SESSION isn't actually one task — it's three different tasks bundled into one MD by mistake. Don't split a bundled SESSION; **decompose** it into three separate SESSIONs at the planning phase, before the Executor ever sees it.
- The SESSION is one task but its specification is bloated with examples, diagrams, and context. Trim the spec, not the work. A 250-line SESSION with 200 lines of background should be a 50-line SESSION with a link to the background.
- The work is genuinely small but the SESSION spec was over-written. Same fix: trim the spec.

Block mode is for tasks whose **work** legitimately exceeds a single session, not for SESSIONs whose **prose** exceeds a single session. The prose is your fault as the Architect; trim it.

---

## Cost

- Manual pre-split via `scripts/split-task.sh`: one Sonnet 4.6 API call, roughly €0.20-0.50.
- Autonomous auto-split via `pilot/splitter.py`: one Sonnet 4.6 API call per split, same cost.
- The blocks themselves run on whatever plan you're on (flat-rate or pay-per-token), no different from any other Claude Code session.

If you find yourself splitting most sessions, your SESSION specs are too long. The fix is in the planning phase, not in the execution phase. The Architect's job is to produce specs that fit in 50% of a single context.

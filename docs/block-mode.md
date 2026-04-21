# Block mode

**For TASK files too long to fit in a single Claude Code session.**

---

## The problem

The default Trivium Lux Loop workflow assumes a TASK file fits comfortably in one Executor session — the Executor reads `CLAUDE.md`, the previous verify report, and the TASK file itself, uses maybe 15–20% of context on reading, then has 80% left to do the actual work and write the report at 50%.

When a TASK file grows to 400, 500, 700 lines, that math breaks. Just reading the TASK consumes 30–40% of context. The Executor starts the first subtask already at 50% and runs out before finishing. Even if you shrink the TASK, sometimes the work genuinely needs that much specification — splitting it artificially into multiple small tasks loses the narrative coherence of "this is one feature."

Block mode solves this by keeping the TASK semantically whole but executing it across multiple sessions, each with fresh context.

---

## How it works

```
1. You write a long TASK file as usual → docs/TASK-<slug>.md

2. Run: ./scripts/split-task.sh <slug>
   - If the file is short (< 250 lines): no split, uses single-session mode
   - If long: calls Anthropic API to split it into N self-contained blocks
     of ~150 lines each, respecting "## Subtask" boundaries
   - Writes docs/TASK-<slug>-01.md, -02.md, …
   - Writes docs/TASK-<slug>-PLAN.md (the state file)

3. Run: ./scripts/next.sh <slug>
   - Detects you have 0 RPTs yet → prints the EXECUTOR prompt for block 01
   - You paste it into Claude Code (Sonnet), session runs, writes RPT-<slug>-01.md

4. Run: ./scripts/next.sh <slug>
   - Detects RPT exists but VERIFY missing → prints the AUDITOR prompt for block 01
   - You paste it into a FRESH Claude Code session (Opus 4.x), session runs,
     writes RPT-<slug>-01-VERIFY.md

5. Run: ./scripts/next.sh <slug>
   - Detects block 01 is fully verified → prints the EXECUTOR prompt for block 02
   - This Executor session includes the previous block's verify report as context,
     so it knows what has been done before

6. ... alternating EXEC/AUDIT for each block ...

7. Once all N blocks are complete:
   - Run: ./scripts/finalize.sh <slug>
   - Consolidates all block reports into a single RPT-<slug>-FINAL.md
```

---

## The key insight: fresh context per block

This is what makes block mode more than "just splitting a big file."

In a single-session task, by the time the Executor is at subtask 5, its context is carrying the full weight of:
- `CLAUDE.md`
- the complete TASK with subtasks 1–10
- the reasoning, file reads, and edits for subtasks 1–4
- intermediate tool outputs

That accumulated weight slows the model and pushes it toward auto-compact.

In block mode, each new block starts with a **fresh Claude Code session** whose context contains only:
- `CLAUDE.md` (small, stable)
- the previous block's **verify report** (compact summary, not the full work)
- the current block's TASK file (~150 lines)

The previous block's actual file edits, tool outputs, and Executor/Auditor reasoning are **not re-loaded**. The verify report distills what the next block needs to know. This is why the compact-protocol matters: the verify report is dense enough that a 3-line summary carries the forward context of a 200-line session.

---

## When to use it

- **TASK file over 250 lines** → split-task.sh triggers automatically
- **You expect the work itself to take multiple sessions** even if the spec is short (e.g., a refactor touching 40 files) → force it with a manually-written multi-block TASK
- **The task has natural phases** (investigation → design → implementation → tests) that benefit from a context reset between phases

---

## When NOT to use it

- **TASK file under 250 lines** — don't force block mode for simple tasks, the overhead of the API call and the multiple session orchestration isn't worth it
- **Tight cross-subtask dependencies** where block 4 constantly needs to re-check something block 1 did — the verify-report summaries may not carry enough detail, and the Executor will keep stopping to ask. In that case, shrink the TASK or redesign it as multiple independent TASKs.
- **Exploratory work** where you don't yet know what the subtasks are — you need the Executor to discover them. Write a short TASK with "investigate" as the subtask, run single-session, then write a proper block-mode TASK based on the findings.

---

## Cost considerations

The API call in `split-task.sh` uses Sonnet to split the file. Typical cost: **fraction of a cent per split** (the splitting prompt is small, the output is basically the same content rearranged, no heavy reasoning required).

For flat-plan users (Claude Pro/Max), the API cost is out-of-plan — you pay the few cents per split on top of your subscription. For most workflows this is negligible, but if you run `split-task.sh` dozens of times a day you may want to replace the API-based splitter with a simpler bash-based one that splits by `## Subtask` headers mechanically.

See `scripts/split-task.sh` for the current implementation; forking it into `split-task-local.sh` with pure bash is straightforward.

---

## State tracking

The plan file `docs/TASK-<slug>-PLAN.md` is the single source of truth for execution state. It lists:

- Mode (single or block)
- Number of blocks
- State of each block (PENDING / DONE for Executor and Auditor)

The `next.sh` script doesn't actually read the plan's state lines — it infers state from which RPT and VERIFY files exist on disk. This is intentional: the filesystem is the ground truth. The plan file is for human orientation.

If you want to manually skip a block (don't do this unless you know why), just create an empty `RPT-<slug>-NN.md` and the next run of `next.sh` will move past it. You won't get meaningful output but the chain continues.

---

## Troubleshooting

**`split-task.sh` fails with "API returned fewer than 2 blocks"**
→ The model refused to split (maybe the file was barely over threshold, or had unusual structure). Options: (1) lower the threshold, (2) pre-split manually into TASK-\<slug\>-01.md, -02.md, … and skip split-task.sh.

**`next.sh` shows the same prompt twice**
→ You didn't run the session, or the session didn't write the expected RPT file, or it wrote it to the wrong path. Check that Claude Code has write access to `docs/` and that the prompt's output path matches what `next.sh` is looking for.

**Context still runs out inside a single block**
→ The block is too big. Either lower `TARGET_BLOCK_SIZE` in `split-task.sh` (default 150) and re-split, or split the problematic block manually into two half-blocks.

**Two blocks produced contradictory changes**
→ The Auditor should have caught this in block 2's verify session. If it didn't, the verify report from block 1 was too thin. Next time, instruct the Auditor more explicitly in the TASK to include "decisions made that the next block must respect."

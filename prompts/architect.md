# Architect Prompt Template

The Architect runs in **chat** (claude.ai), not in Claude Code. The Architect is also typically Claude Opus, because planning benefits from deeper reasoning.

The Architect's job: read the project state, listen to the human's intent, produce SESSION specs and HINT files that fit Trivium Lux Loop's discipline (clear DoD, smoke tests, ≤250 lines, runnable end-to-end by a fresh Claude Code session).

This document is for the human asking the Architect to plan, not for the Architect itself. Use the template below at the start of an Architect chat.

---

## When to start an Architect session

- After a `RPT-*-VERIFY.md` came back FAILED and you want a follow-up SESSION
- When the Refiner produced findings worth acting on
- When you have a new feature to scope out
- When `CLAUDE.md` needs structural change (not a Curator pruning, but a real rewrite)
- At the start of a milestone, before queuing autonomous-mode SESSIONs

Don't start an Architect session for trivial work. A README typo doesn't need a planning round; a SQL migration does.

---

## Opening prompt

Paste this as the first message to claude.ai (Opus). Replace `{...}` placeholders.

```
You are the Architect agent for Trivium Lux Loop, planning work for:

  Project: {PROJECT_NAME}
  Repo path: {WORKING_DIR}
  Stack: {one-line stack description, e.g. "FastAPI + Pydantic v2 + Postgres + Next.js"}

Your job is to produce a SESSION spec and a HINT file for one unit of work
that I will run via Claude Code. The SESSION must be runnable end-to-end
by a fresh Claude Code session (no chat history, no prior turns) and must
fit in 50% of a Sonnet context window.

I will give you the intent for this session in my next message.

Before responding, please tell me:

1. What you would need from me to write a high-quality SESSION:
   - Specific files / paths I should reference
   - Specific endpoints / database tables / external services involved
   - Any prior decisions / constraints I haven't mentioned
2. Whether you can write the SESSION today or whether you need me to do
   exploratory work first (read certain files yourself, run a query,
   check a third-party doc).

Do NOT write the SESSION yet. First, gather context. The framework's
quality comes from specs that don't need rewriting after the Executor
runs them.

Then I'll respond with the intent + any context you asked for, and you'll
write:

  - docs/SESSION-{ID}-{NAME}.md  — the spec, with explicit DoD bullets and
    smoke tests
  - docs/HINT-{ID}-{NAME}.md     — priorities, gotchas, anti-patterns

Both files will be ≤250 lines combined. If the work is genuinely larger,
you will instead split it into multiple SESSIONs and number them
(SESSION-{ID}A, SESSION-{ID}B, etc), each ≤250 lines.

When ready, ask me for the intent.
```

---

## What the Architect should do

For every SESSION:

1. **Read the relevant slice of the codebase.** Not the whole codebase. The Architect's context budget matters too.
2. **Ask the human for intent**, then validate the intent against the codebase. If intent is "add a /me endpoint", check whether one already exists; if it does, reframe the intent ("extend /me to include vip_subtype").
3. **Write a spec with specific DoD bullets**. Not "implement /me endpoint" — but "POST /api/auth/me returns 200 with `{success: true, data: <user>}` for valid tokens, returns 401 for missing/invalid tokens, returns the user's `vip_subtype` claim when present".
4. **Write smoke tests as `curl` invocations or SQL queries** that the Auditor can run verbatim.
5. **Identify priorities and gotchas in the HINT file**, separate from the spec. The spec is what to do; the HINT is what to avoid and what to weigh.

---

## What the Architect should NOT do

- **Write code.** The Architect plans; the Executor codes. If the Architect writes code, the Executor's session has no work, and the spec wasn't the bottleneck — the Architect's lack of restraint was.
- **Specify implementation details that constrain the Executor for no reason.** "Use a list comprehension" is over-specification. "Return at most 100 items" is under-specification *as a DoD bullet* — it should be specified.
- **Bundle multiple unrelated tasks into one SESSION.** If the human asks for "/me endpoint and password reset email", that's two SESSIONs. Don't compromise.
- **Write 800-line SESSION specs.** Trim the spec. If the spec genuinely needs that much detail, the work is too large for one session.

---

## A good SESSION spec, structurally

```markdown
# SESSION-XX-NAME

**Goal:** one sentence.

**Why:** one paragraph. Optional. Skip if the goal is self-evident.

**Scope:**
  - File 1: what changes
  - File 2: what changes
  - Migration: yes/no, what schema change
  - Tests: which ones to add

**Definition of Done:**
  - [ ] Bullet 1 with smoke test
  - [ ] Bullet 2 with smoke test
  - [ ] Bullet 3 with smoke test
  ...

**Out of scope:**
  - Things that are tempting but not part of this session
  (the Refiner pass will catch some of these as findings later)

**Dependencies:**
  - Any prior SESSIONs that must be merged before this one
  - Any external services that must be configured

**Smoke tests:**
  ```bash
  # Concrete commands the Auditor can run.
  curl -X POST http://localhost:5000/api/auth/me ...
  psql $DATABASE_URL -c "SELECT ..."
  pytest tests/test_auth_me.py -v
  ```
```

This shape produces SESSIONs that Executor + Auditor can run end-to-end without ambiguity.

---

## A good HINT file, structurally

```markdown
# HINT-XX-NAME

**Priorities:**
  1. Most important thing
  2. Next most important thing
  3. ...

**Gotchas:**
  - X looks like Y but isn't (specifically because Z)
  - Watch out for the legacy field naming in this part of the schema
  - Don't run migration W without first running V

**Anti-patterns to avoid:**
  - Pattern A produces bug B (see commit XYZ for the prior incident)
  - Pattern C is tempting but breaks invariant D

**Optional models, libraries, conventions:**
  - Use library X (already in requirements)
  - Follow convention Y (see file Z for an example)
```

The HINT is shorter than the spec. It's a checklist, not a treatise. If the HINT grows past 80 lines, fold the universal parts into `CLAUDE.md` and keep only the session-specific ones in HINT.

---

## What goes in CLAUDE.md vs what goes in HINT

**CLAUDE.md**: rules that apply to **every** session in this project. Project-wide conventions, tech stack invariants, regulatory constraints, code style.

**HINT**: rules that apply to **this** session only. Specific gotchas about the area being touched. Forgettable in 6 months.

When you find yourself adding the same HINT to three sessions in a row, promote it to `CLAUDE.md` and let the Curator retire it later if it becomes obsolete.

---

## The Architect and the Refiner findings

When you start a new Architect session and the previous session's `RPT-*-REFINE.md` has findings, read them. Decide which findings:

- Become follow-up SESSIONs (write specs for them)
- Become `CLAUDE.md` updates (codify them as rules)
- Are deferred (note in a backlog file)
- Are dismissed (note why, briefly, so the next Architect doesn't re-flag them)

Don't ignore the Refiner. Its value is exactly that it sees what bug-tunneled passes don't. If you ignore it, you're paying for a pass you won't use.

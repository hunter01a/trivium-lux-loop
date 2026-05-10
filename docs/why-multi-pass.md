# Why Multi-Pass

This document is the longer-form argument for **never trusting a single Claude Code pass**, and for the v0.3 extension that makes the doctrine **triple-pass** rather than double-pass.

---

## The first-pass illusion

A single Claude Code session that finishes a task will tell you it finished. It will write a report saying "all DoD bullets met", and the report will be plausible. The diff will compile. The smoke tests, if you ran them, will return 200.

This is the illusion. First-pass work *looks* done. Second-pass work *is* done. The difference is consistent across hundreds of sessions and is the single most important empirical observation behind this framework.

The mechanism is not mysterious. A session that has just spent 30 minutes implementing something is in a state of **author bias**: it has seen the code take shape, it remembers the decisions, it has a narrative for why each piece is the way it is. When that same session validates its own work, it tends to validate the *narrative*, not the *artifact*. The narrative says the keyword matcher handles all 12 cases; the validator nods at the narrative. Whether the matcher actually handles all 12 cases is a separate question that the author is the wrong agent to ask.

The double-pass discipline (Executor + Auditor) breaks the author bias by introducing a fresh agent that has not seen the code take shape. It reads only the spec, the diff, and the report — and it reads them with no narrative attachment. It runs the smoke tests as a stranger would. It catches what the author missed.

In the ZBUY case study (~6 months, ~300 sessions), pass-2 caught roughly **15-25% of bugs that pass-1 declared finished**. The percentage varies by domain — auth has more pass-2 catches because it has more invariants; a CSS-only change has fewer because there are fewer invariants to violate.

---

## The auditor's blind spot

The Auditor reads the same problem MDs the Executor read. It reads the same `CLAUDE.md`. It reads the same HINT files. It comes in with the same vocabulary, the same set of known issues, the same mental model of the codebase.

This is mostly good. It means the Auditor is *informed* — it knows what the codebase is about, what conventions to enforce, what regressions to watch for. An uninformed Auditor would flood the report with false positives ("you're not using TypeScript" — yes, this is a Python codebase).

But it has a cost. The Auditor's mental model is biased by the same set of problems the Executor was thinking about. If the problem MDs say "watch out for column casing in the `users` table", both agents will think about casing in the `users` table. They will both miss that the *new* `pricing_suggestions` table introduced a `userId` column that violates the project's snake_case rule, because they were looking at `users`, not `pricing_suggestions`.

This is the **bug-tunnel** problem. The Auditor catches what's near the bugs we already know about. It misses what's adjacent to clean code.

---

## Triple-pass: closing the bug-tunnel

The third pass — the Refiner — runs in a fresh context that has read **only**:

- The SESSION spec
- The post-P2 codebase

It has not read:
- `CLAUDE.md`
- The problem MDs
- P1's report
- P2's verify report

The Refiner reads the spec and the working code and asks: *"given that this is now done, what would I improve?"*

Because it doesn't know about the column-casing-in-users issue, it doesn't fixate on `users`. It reads `pricing_suggestions.py`, sees `userId`, sees `users.user_id` next to it, and flags the inconsistency.

Because it doesn't know which bugs were hard, it doesn't treat the hard parts with extra reverence. It reads the working code with the same fresh eyes a new senior engineer would bring to a code review on day 1 of joining the team.

Because it doesn't carry the narrative of the SESSION ("we decided to do X because Y"), it asks "wait, why X?" and sometimes the answer is "good question, we should do Z".

The Refiner's findings are **recommendations**, not commands. The framework does not auto-apply them. The human (or the Architect, in the next planning session) decides which ones become follow-up SESSIONs. Many findings will be "yeah, we knew about that, deferred". A few will be "oh — actually yes, we should fix that". A small number will be "wait, that's a real bug, escalate".

In the LuxLab v2 case study, retroactive Refiner analysis on a couple of sessions caught a parser bug (Italian/English field name mismatch) that both P1 and P2 had missed, because the audit MD discussed brand patterns and the executor was focused on regex performance. Neither Executor nor Auditor was thinking about i18n in field names — that was outside the bug-tunnel.

---

## When triple-pass earns its tokens

Run all three passes on:

- Sessions that touch money or PII (auth, billing, credentials)
- Sessions that introduce new abstractions used elsewhere (a new service class, a new decorator, a new schema base)
- Sessions that come at the end of a long debug chain (P1 and P2 are both stuck in the bug-tunnel; P3 is the only fresh-eyes pass available)
- Sessions that touch many files (>5)

Skip the third pass on:

- Trivial sessions (config tweak, README edit, single-line fix)
- Sessions where P2 reported zero issues and the diff is small (<50 lines)
- Sessions where the spec was unambiguous and the implementation is mechanical (a CRUD endpoint following a strict template)

Cost: ~0.5× the tokens of P1, sometimes less because the spec rereading is short. Benefit: catching ~30% of what P2 missed, in our measurements. The ratio is favorable for critical projects, marginal for exploratory ones.

---

## Why not five passes? Or ten?

We tested four-pass (P1 + P2 + P3 + P4 where P4 is "P3 with even less context") and the marginal catch rate dropped to roughly 5-10% of what P3 caught. The cost stayed the same (one full Claude Code session). The ratio became unfavorable.

Beyond P3, the diminishing returns hit hard. Each pass introduces noise (more findings to triage, more reports to read) without proportional signal. P3 is the sweet spot: enough fresh-eyes to catch the bug-tunnel misses, not so many passes that the human review becomes an unpaid job.

If you find a category of bug that P3 consistently misses and P4 catches, please open an issue. We'll consider it for v0.4.

---

## Triple-pass and autonomous mode

In autonomous mode (`pilot/config.yaml`), each session can be flagged `triple_pass: true` or `triple_pass: false`. The Pilot will automatically launch P3 after P2 reports green for sessions where it's enabled.

P3's `RPT-XX-REFINE.md` is **not** auto-applied. It's a markdown file in `.reports/` for human review. The Architect (you, in chat with Claude.ai) reads the refine reports during the next planning session and decides which findings become follow-up SESSIONs.

This is intentional. Auto-applying refinements is Level 2/3 self-healing territory, which is v0.4 roadmap and research-grade. v0.3 stops at *recommendations*, because recommendations are bounded — the worst case is "we ignored a refine that we should have acted on", not "the autonomous agent rewrote our auth flow at 3am".

---

## The discipline summary

- **Never trust a single pass.** P1 alone is a draft.
- **The Auditor is mandatory.** P2 is what makes P1's work real.
- **The Refiner is opt-in but high-leverage.** Skip on trivial work, run on critical work.
- **All three passes use fresh contexts.** Each agent is a different instance of Claude Code with no memory of the others. The communication channel is the file system.
- **Diminishing returns hit hard at P4+.** Resist the urge to add more passes. Add an Architect session in the planning phase instead, before P1 ever runs.

The framework's value is not in any single pass. It's in the **discipline of separation** between passes, and the file system as the durable bus that keeps each pass honest.

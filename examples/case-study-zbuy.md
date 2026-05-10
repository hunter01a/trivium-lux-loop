# Case Study — ZBUY Marketplace

**Project:** ZBUY — Italian B2C/B2B marketplace operated by Lux Lab S.r.l.
**Date range:** February 2026 — May 2026 (~3 months active development).
**Mode:** Manual (Architect in chat, Executor + Auditor pair per session, no Pilot).
**Scope:** Greenfield Next.js + FastAPI marketplace from project kickoff to first lanching readiness.

This is the codebase where Trivium Lux Loop was first formalized as a methodology. It predates v0.1 of the published framework — the discipline emerged here, was tested across ~300 sessions over ~3 months, and was extracted into the public repo when it had stabilized.

---

## Why ZBUY ended up using the framework

ZBUY's founder is non-technical. The plan was to use Claude Code on a Linux VPS, in tmux sessions over SSH, supervised by an Architect (Claude in chat on claude.ai). This is the "non-technical founder orchestrating Claude Code" persona that Trivium Lux Loop is now explicitly designed for.

The first ten sessions were chaotic. Sessions ran past their context budget. Pass-1 reports declared work done that wasn't done. `CLAUDE.md` ballooned to 500+ lines after one month. Every other session would discover a regression introduced by a prior session, and recovery was expensive.

The methodology emerged from fixing those problems one at a time:

- **The 50% context rule** was discovered after the third "lost-work" incident, when a Worker that hit auto-compact silently degraded into producing fake-confident output.
- **The double-pass discipline** (Executor + Auditor) was added after the fifth pass-1-says-done-but-isn't incident.
- **The Curator** was added when `CLAUDE.md` crossed 500 lines and sessions started spending 15% of their context just reading rules.
- **Block mode** was added when a payment-integration SESSION genuinely needed more than one context window of work.

By session ~50, the methodology was stable. By session ~100, it was producing consistently high-quality output. By session ~300, the framework existed as a public repo.

---

## What got built

ZBUY's stack and surface area, by the numbers:

- **Frontend:** Next.js 14 (App Router), TypeScript, Tailwind, shadcn/ui — about 80 React components, 35 routes, 8 dashboard pages
- **Backend:** FastAPI + Pydantic v2 + SQLAlchemy 2.0 async + Alembic — about 25 routers, 50 ORM models, 30+ service modules
- **Infrastructure:** Contabo VPS, nginx, gunicorn, systemd, Postgres, Redis, BRT shipping, Stripe, Resend (email), Fatture in Cloud (invoicing)
- **Domain logic:** seller onboarding (DAC7 reporting), buyer flow (cart, checkout, payment), order lifecycle (pickup → ship → deliver → review), strikes system, B2B vs B2C billing, refund/recesso flow, cold-chain shipping for specific categories

All of this was built without the founder writing code. Every line in production was authored by Claude Code in an Executor session, validated by another Claude Code in an Auditor session, reviewed by the founder before commit, committed with a small scope, and (where relevant) refined by a third pass before merge.

---

## What the methodology produced

We did not track exact session counts in the early phase, so the numbers below are estimates from `git log` + chat history.

- **~300 sessions total** across the active development period
- **~250 of those produced commits** (the others were planning, audits-only, or curator runs)
- **~12 cases where pass-2 caught a regression that pass-1 declared fine**, in the early phase before the discipline stabilized; lower in later months
- **~5 cases where pass-3 (now formalized in v0.3) caught issues that pass-2 missed** — though pass-3 was not yet a routine practice during ZBUY, only a retroactive analysis
- **2 production incidents** that escaped all passes — both due to environmental issues (a third-party API change, a DNS misconfiguration) rather than code bugs
- **Zero rolled-back deploys** to main in the active development period

The strongest single-event evidence for the methodology was the BRT shipping integration. A 12-session sequence introduced cold-chain shipping rules, weight thresholds, courier-side webhooks, and refund handling for damaged-on-delivery cases. Sessions 6 and 9 of that sequence each had a pass-1 report declaring success; pass-2 found that session 6 had silently bypassed the cold-chain rule for orders under €50 (a missing branch in the rules engine), and that session 9 had the right code but the wrong test fixtures (the smoke test passed because the fixture data was warm-chain). Both fixes shipped in the same week. Without pass-2, both bugs would have hit production.

---

## What didn't work

A few things to be honest about:

- **The Curator was painful in months 1-2.** Until `CLAUDE.md` had stabilized, the Curator's RETIRE recommendations were too aggressive — it kept proposing to retire rules that were genuinely young and still being learned. We tuned the Curator's prompt to be more conservative on rules younger than 30 days.
- **Block mode was overused early.** When the team was anxious about context budget, every other session got pre-split. Most of those splits were unnecessary — the SESSION specs were just bloated. The fix was in the Architect's prompt, not in execution: SESSION specs need to be terse, with background linked rather than inlined.
- **Compact Protocol (Chinese-value reports) was tried and abandoned for ZBUY.** The team didn't read Chinese, the savings on a flat-rate plan were minimal, and the cognitive overhead during reviews wasn't worth it. We kept English everywhere. The protocol stays in the framework as opt-in for teams with different constraints.

---

## What ZBUY taught the framework

These are the design choices in v0.3 that came directly from ZBUY experience:

- **Stop at 50%, write the report first.** Both rules are battle-scarred. The rate of pass-1 fake-completion drops dramatically once these are honored.
- **The Auditor reads everything the Executor read, plus the diff and the report.** Earlier we tried "Auditor reads only the spec and the diff", letting the Auditor be naive. It caught fewer real issues because it didn't know the project's conventions. The current shape — informed Auditor, plus a separate naive-eyes Refiner pass for v0.3 — is the balance that works.
- **The Curator runs off-loop, on demand, never mid-session.** Tried mid-session curation once. It produced an inconsistent state where one SESSION read the pre-pruned rules and the next read the post-pruned. Don't.
- **File-system bus, no in-memory state.** The first version of the methodology had a Python orchestrator with state in RAM. It crashed twice in the first week and we lost mid-session work both times. Switched to file-only state and never lost work again.

---

## Numbers to keep honest

- **Cost:** roughly €40-60/month in Anthropic charges during active development, plus the founder's Claude.ai Max plan. Total Anthropic spend across 3 months: ~€300, including all API auto-splits, all classifier calls (when classifier was being prototyped), and all Sonnet/Opus session usage.
- **Time:** the project went from kickoff to launch-ready in roughly 14 weeks of part-time work by a non-technical founder. A comparable team-of-two engineering build, on similar scope, has historically been 6-9 months in the same domain.
- **Bugs in production:** two, both environmental (not code), both fixed within 24 hours.

These numbers are not a guarantee. They're a single project, one founder, one stack. They're presented here so the next reader has *some* point of reference, not a marketing claim.

---

## What we did NOT do

For honesty:

- We did not run autonomous mode on ZBUY. The Pilot wasn't ready. ZBUY ran entirely in manual mode — Architect in chat, Executor pasted, Auditor pasted, Curator on demand.
- We did not have triple-pass during ZBUY's active development. Triple-pass is a v0.3 addition, formalized after ZBUY's lessons fed back into the framework. Some retroactive Refiner analyses were run on ZBUY code in May 2026 to validate the design; findings informed Lesson 1 and 2 in `docs/lessons.md`.
- We did not use Compact Protocol. Reports are all English.

ZBUY is the case study for **manual mode at scale over months**. For autonomous mode, see [`case-study-luxlab-v2.md`](case-study-luxlab-v2.md).

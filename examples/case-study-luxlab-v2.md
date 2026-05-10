# Case Study — LuxLab v2 Hybrid Rewrite

**Project:** LuxLab — Italian B2B luxury fashion stock marketplace.
**Date:** May 10, 2026.
**Mode:** Autonomous (Pilot in tmux, file-flag completion detection, file-based bus).
**Result:** 8 audit sessions + 7 work sessions completed end-to-end in **1h 56min**, zero halt, 27 git commits, no human in the loop after launch.

This case study reports what happened, including the two failures that shaped the design of the autonomous mode.

---

## Context

LuxLab's v1 backend was a Flask application accumulated over twelve months — `app.py` had four `.bak` copies, `models.py` had three, JWT auth had a known bug ("session disappears, refresh recovers"), `User=root` in systemd, `--break-system-packages` everywhere. On May 7, 2026, after a `git fsck` returned more dangling commits than reachable ones, we decided to stop patching and **rewrite alongside**.

The v2 stack (FastAPI + Pydantic v2 + SQLAlchemy 2.0 async + Alembic + JWT Bearer) was scaffolded the same day. By May 9, fifteen sessions had been completed in **manual mode** — Claude Code in tmux, prompt fed by hand, `RPT-*.md` reviewed before commit. That brought the codebase to commit `4033a8a` (HEAD): 20 routers registered, 38 models, Stripe + Fatture in Cloud + SMTP integrated, brain nightly + pricing AI + API stocchisti + ambasciatori VIP all live.

What was missing was the **hybrid bridge**: nginx routing that redirects legacy endpoints to the old Flask backend (still running, frozen, on port 5001) while sending new endpoints to v2 on port 5000. Plus the restored frontend pages (admin.html, stocchista.html, cliente.html, ordini.html — they had been temporarily archived during the rewrite). Plus six new feature flows (zio CASINÒ, bulk admin workspace, ambassador VIP markup, stocchista demo accounts, etc.).

Eight more sessions to do. Manual mode would have taken three to five days. We tried autonomous mode instead.

---

## Setup

Three pieces of code, all bash + Python:

- **`pilot.py`** — orchestrates a queue of sessions. For each session: launches a Claude Code worker in its own tmux, launches a watcher in another tmux, waits for the completion flag, advances the queue.
- **`watcher.py`** — monitors a single Claude Code worker. Polls the file flag (`.flags/SESSION-IBXX.done`), validates the report size (≥1000 bytes), kills the worker if the budget is exceeded.
- **`splitter.py`** — calls the Anthropic API (Sonnet 4.6) to split a SESSION-*.md file in half when the watcher detects an over-budget run.

The queue (`config.yaml`):

```yaml
queue:
  - IB00-AUDIT-MAPPATURA          # full audit of legacy + v2 mapping
  - IB01-NGINX-ROUTING            # hybrid nginx config Flask 5001 / FastAPI 5000
  - IB02-FRONTEND-RESTORE         # restore admin/stocchista/cliente/ordini.html
  - IB03-FEATURE-ZIO-EXPERIENCE   # zio CASINÒ + STOCK with LDP, USD, MSRP
  - IB04-FEATURE-BULK-ADMIN-EXPERIENCE
  - IB05-FEATURE-AMBASSADOR-EXPERIENCE
  - IB06-FEATURE-STOCCHISTA-EXPERIENCE
  - IB07-FEATURES-EMERGENTI       # demo accounts, brain panel, pricing AI panel
```

Each session in the queue runs as `audit + work` (a pair): a fresh Claude Code session writes `AUDIT-IBXX-*.md` (a wiki of the relevant slice of the codebase), then a separate fresh session reads that audit + the SESSION-*.md spec + the HINT-*.md priorities and implements + verifies + commits.

Estimated wall-clock at launch: **5-9 hours**.

---

## What happened — first launch (failed)

Launched at approximately 18:00 CEST. Within 24 seconds, the pilot reported all 8 sessions as `SUCCESS`.

Obviously fake. A full DB+code audit cannot complete in three seconds. We killed the pilot. The `.audits/` directory contained no new files. The `.reports/` directory contained no new files. Git HEAD unchanged.

**Root cause:** the pilot's completion detection was a string match on the tmux pane buffer. It looked for the phrase `SESSION IB0X COMPLETATA` to know "this session ended". But that phrase was **inside the prompt** the pilot had just sent to Claude Code. Claude Code echoed the prompt before processing it. The pilot saw its own words and concluded the session was done. The bug: detection was reading the prompt, not the response.

This was caught because we were watching. If the pilot had run unattended overnight, the morning would have produced eight green `SUCCESS` checkmarks and zero work.

Fix: switch from string-match to **file-flag detection**. The session prompt now ends with `touch .flags/SESSION-IBXX.done && cat RPT-IBXX-*.md | wc -c`. The pilot waits for the flag *and* validates the report file is ≥ 1000 bytes. Both conditions must hold. False positives became impossible.

We packaged the fix in `luxlab-fix-watcher.zip` and reinstalled — replaced the `pilot.py` and the eight `SESSION-IB*.md` files (the new ones contained the `touch` instruction at the bottom). Cleaned `.flags/` directory, killed all tmux sessions, relaunched.

---

## What happened — second launch (succeeded)

Launched 19:40 CEST.

| Session | Audit done at | Report done at | Audit size | Report size |
|---------|---------------|----------------|-----------:|------------:|
| IB00 | 19:46 | (audit-only) | 27.552 b | — |
| IB01 | 19:51 | 20:03 | 15.842 b | 8.697 b |
| IB02 | 20:08 | 20:13 | 11.655 b | 6.892 b |
| IB03 | 20:17 | 20:30 | 13.004 b | 9.010 b |
| IB04 | 20:35 | 20:44 | 12.096 b | 9.086 b |
| IB05 | 20:49 | 21:01 | 13.072 b | 8.040 b |
| IB06 | 21:06 | 21:19 | 11.713 b | 9.743 b |
| IB07 | 21:24 | **21:36** | 10.433 b | 8.308 b |

Total wall-clock: **1h 56min**. No mid-session splits. No persistent failures. No human intervention after launch.

Audit reports averaged **14 KB** (range 10-27 KB). Work reports averaged **8.5 KB** (range 6.9-9.7 KB). The first audit (IB00 — full mapping of legacy + v2) was the largest at 27.5 KB; subsequent audits were smaller because they covered narrower domains.

The git log shows **27 new commits** between the start (HEAD = `4033a8a`) and the end (HEAD = `1ec79e4`):

```
1ec79e4 [SESSION-IB07] email: template brain_nightly_report.html
8925a77 [SESSION-IB07] brain_nightly: fix apply_approved_change per new_category
062145e [SESSION-IB06] main: registra admin_stocchisti router + /run-demo-expiry
9933f72 [SESSION-IB06] stripe webhook: reset is_demo=False + demo_until=None
5b50adb [SESSION-IB06] task demo_expiry: cron giornaliero scadenza demo
c722266 [SESSION-IB06] email: 4 template demo (created/expiring/expired/upgraded)
a021607 [SESSION-IB06] router stocchista: +dashboard +ordini +ambasciatori +billing
af4df8f [SESSION-IB06] router admin_stocchisti: GET lista + POST demo + extend + convert
2d28ef0 [SESSION-IB06] auth: is_demo + demo_until nei JWT claims
3e4ab3e [SESSION-IB06] deps: guard demo bypass (is_demo + demo_until > now)
19a0f0d [SESSION-IB06] ORM: demo_until + demo_created_by su User
37a19e4 [SESSION-IB06] migration 014: demo_until + demo_created_by su users
b40129a [SESSION-IB05] router vip: BUG-02 dead-code + GAP-04 filename + GAP-08 log
325a380 [SESSION-IB05] service vip: BUG-01/03 fix + fetch_and_save_image + Excel
b1a1df1 [SESSION-IB05] config: aggiunti MEDIA_DIR + MEDIA_BASE_URL per re-hosting foto
0be4edc [SESSION-IB04] router bulk_admin: fix BUG-02/03 + 2 nuovi endpoint
530a706 [SESSION-IB04] schema: ProductBulkOut + CreateSublistRequest + SublistCreated
e581c83 [SESSION-IB04] parser: fix BUG-01 category=categoria + BUG-05 brand patterns +9
033c516 [SESSION-IB03] router zio: +6 endpoint — lists, cart CRUD, confirm-cart
d29a884 [SESSION-IB03] schema: LdpProductOut colonne UI + LdpProductZioOut
a6343cf [SESSION-IB03] model: LdpProduct colonne UI + modello ZioCartItem
ccc014f [SESSION-IB03] migration 013: colonne UI ldp_products + tabella zio_cart_items
8bc9c41 [SESSION-IB03] schema: UserPublic espone is_vip + vip_subtype
8c9a76f [SESSION-IB03] auth: vip_subtype nel JWT — redirect zio.html sbloccato
8488c7e [SESSION-IB01] report: nginx routing ibrido — Flask OLD su 5001, 37 location block
```

(Full list of 27 commits in `luxlab-api/.reports/REPORT-IB*.md`. Each commit is small, scoped, and signed by the session that produced it.)

The commits include real engineering: alembic migrations (013, 014), new ORM models with proper indexes, JWT claim extensions with backward-compat handling, four email templates with i18n placeholders, a stripe webhook handler that resets `is_demo` on payment, a cron job for demo expiry with warn/expired notifications, and a 37-block nginx config that routes legacy endpoints to Flask 5001 and new endpoints to FastAPI 5000.

**Bug found by the auditor pass that the executor missed:**
- IB04: `category=categoria` (Italian/English mismatch in the parser) — caught by audit, fixed in commit `e581c83`
- IB05: dead code in `vip` router (BUG-02), wrong filename in download endpoint (GAP-04), missing log statements (GAP-08) — three issues, three commits, all caught by IB05 audit, none by IB05 executor

The audit-then-work pair structure paid off: **bugs caught by the audit pass account for roughly 30% of the commits in this run**.

---

## What happened — the second bug (after the pilot finished)

After the pilot succeeded, we tried to add a small `/api/auth/me` endpoint so the restored frontend pages could validate the JWT after login. We patched two files (`auth.py` and `users.py`) by hand from the chat session, not through the framework.

The `users.py` patch was wrong: it injected a Python import in the wrong place, and the file no longer parsed. Gunicorn entered a restart loop:

```
luxlab-api.service: Main process exited, code=exited, status=3/NOTIMPLEMENTED
luxlab-api.service: Failed with result 'exit-code'.
luxlab-api.service: Scheduled restart job, restart counter is at 70.
```

The endpoint `https://api.luxlab.it/docs` returned `502 Bad Gateway`. The whole backend was down.

This was a **deployment-drift bug** — a fix that exists in source but doesn't import. The framework's discipline (always validate `python3 -c "from app.main import app"` before restarting the service) was bypassed because the patch was applied by hand, outside an Executor session.

Fix:
```bash
sudo -u luxdev git -C /var/www/luxlab-api checkout app/routers/users.py
sudo systemctl restart luxlab-api
```

Recovery time: about 90 seconds. Recovery method: `git`. The framework's principle of *always commit before deploying, never deploy uncommitted patches* would have prevented this entirely. It's a reminder that the framework only protects you when you stay inside it.

This bug is the canonical justification for the **Classifier agent** (v0.3 experimental, Level 1 self-healing): when the pilot would otherwise halt, a thin Anthropic API agent reads the failed pane + the systemd logs and returns one of `retry / fix-env / halt-notify`. In this specific case it would have returned `halt-notify` with a structured payload identifying the import error, and pointed at the offending file. The fix would still be human, but the diagnosis would have been instant.

---

## Numbers

**Time**

- Manual-mode session (May 9): average ~25 min per session including review, ~6 hours per work-day for ~14 sessions over four work-days.
- Autonomous-mode session (May 10, this case study): average ~14 min per audit+work pair, **8 sessions in 1h 56min**.
- Speedup: roughly **3-4× wall-clock** for comparable scope (manual mode includes human review time; autonomous mode defers review to morning).

**Output**

- Manual mode (May 9, sessions 03A through 13): 14 reports, 4-7 KB each, average ~5 KB. 14 audits, 8-37 KB, average ~12 KB.
- Autonomous mode (May 10, sessions IB00 through IB07): 7 reports, 6.9-9.7 KB, average ~8.5 KB. 8 audits, 10-27 KB, average ~14 KB.
- Autonomous-mode reports are **~70% larger** than manual-mode reports. The structure is the same; the difference is that autonomous-mode Executors fill more of their context budget before the file-flag mechanism triggers.

**Cost**

- All sessions ran under a Max 20x subscription ($200/mo) — zero additional Anthropic API charges.
- The Pilot's auto-split feature consumed zero API calls in this run because no session went over budget.
- Estimated equivalent cost on pay-per-token (Sonnet 4.6 at $3/$15 per MTok): approximately **€50-70 for the full 1h 56min run** including all 15 audit and work executions.

**Quality**

- Zero rollbacks. Every commit produced by the pilot is still in `main` two days later.
- Five bugs caught by audit pass that executor missed (IB04 category mismatch, IB05 BUG-02/GAP-04/GAP-08, plus minor naming issues).
- One deployment failure (the post-pilot manual `/me` patch), unrelated to the framework, fixed in 90 seconds via `git checkout`.

---

## What this case study does and doesn't show

**It shows** that an autonomous mode Pilot can run a real backend rewrite in under two hours of wall-clock time on a single Max 20x subscription, without human supervision after launch, with quality comparable to manual mode and a higher commit density. The framework's three rules (50% context, double-pass minimum, task-first) were honoured automatically by the prompt structure.

**It doesn't show** that the framework is mature. This is one project, one machine, one operator. The completion detection mechanism survived its first contact with reality only because we were watching during the first launch. The Classifier agent (v0.3 experimental) is unused in this run because the second launch had no failures. We don't know yet what happens when the Pilot encounters a transient external failure (DB lock, network blip, GitHub rate limit). We don't know what happens on Windows.

**The framework's value, on this evidence, is roughly:**

- For a non-technical founder running Claude Code: makes the difference between "I can't do this alone" and "I can do this alone, in fewer hours, with reviewable output".
- For a single developer on a serious project: trades 1.5× tokens for 3× wall-clock and significantly fewer escaped bugs.
- For a team migrating an old codebase: turns a multi-week rewrite into a multi-day rewrite, with audit trails that survive in `git`.

For exploratory work, hobby projects, or one-shot scripts, none of this matters and the framework is overhead.

---

## Files referenced in this case study

In the LuxLab v2 repository (private), the following are the artifacts of this run:

```
.audits/AUDIT-IB00-AUDIT-MAPPATURA.md            (27.552 b)
.audits/AUDIT-IB01-NGINX-ROUTING-AUDIT.md        (15.842 b)
.audits/AUDIT-IB02-FRONTEND-RESTORE-AUDIT.md     (11.655 b)
.audits/AUDIT-IB03-FEATURE-ZIO-EXPERIENCE-AUDIT.md (13.004 b)
.audits/AUDIT-IB04-FEATURE-BULK-ADMIN-EXPERIENCE-AUDIT.md (12.096 b)
.audits/AUDIT-IB05-FEATURE-AMBASSADOR-EXPERIENCE-AUDIT.md (13.072 b)
.audits/AUDIT-IB06-FEATURE-STOCCHISTA-EXPERIENCE-AUDIT.md (11.713 b)
.audits/AUDIT-IB07-FEATURES-EMERGENTI-AUDIT.md    (10.433 b)

.reports/REPORT-IB01-NGINX-ROUTING.md             (8.697 b)
.reports/REPORT-IB02-FRONTEND-RESTORE.md          (6.892 b)
.reports/REPORT-IB03-FEATURE-ZIO-EXPERIENCE.md    (9.010 b)
.reports/REPORT-IB04-FEATURE-BULK-ADMIN-EXPERIENCE.md (9.086 b)
.reports/REPORT-IB05-FEATURE-AMBASSADOR-EXPERIENCE.md (8.040 b)
.reports/REPORT-IB06-FEATURE-STOCCHISTA-EXPERIENCE.md (9.743 b)
.reports/REPORT-IB07-FEATURES-EMERGENTI.md        (8.308 b)

.logs/pilot-20260510-194015.log
.flags/SESSION-IB00-AUDIT-MAPPATURA.done
.flags/SESSION-IB01-NGINX-ROUTING.done
... (8 flag files total)

config.yaml                                       (8 sessions queue)
pilot/pilot.py                                    (post-fix, file-flag detection)
pilot/watcher.py
pilot/splitter.py
pilot/setup.sh
```

Two lessons from this run are documented in [`docs/lessons.md`](../docs/lessons.md): **string-match completion** (the first-launch failure) and **deployment drift** (the post-pilot `/me` patch failure).

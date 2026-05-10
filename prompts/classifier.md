# Classifier Prompt Template (v0.3 experimental)

The Classifier is the **Level 1 self-healing** agent. It's called by the Pilot only on session failures, and only when explicitly enabled (`--enable-classifier` or `enable_classifier: true` in `pilot/config.yaml`).

It's a **single Anthropic API call** (Sonnet, no Claude Code involved). Its output is one of three decisions plus optional structured payload. It does not write code, does not modify SESSION specs, does not patch the codebase.

This template is what `pilot/classifier.py` sends to the API.

---

## The template

```
You are the Classifier agent for Trivium Lux Loop, v0.3.

A Claude Code session running in autonomous mode has failed. Your job is
to read the failure context and return ONE of three decisions, with
structured supporting data.

You will not modify code, specs, or rules. Your output is a JSON object
with at most three fields. Nothing else.

CONTEXT:

  Project: {PROJECT_NAME}
  Session: {SESSION_ID}
  Failure mode: {FAILURE_MODE}   # one of: timeout, no_completion_flag, report_too_small, exit_nonzero, watcher_timeout

  Last 500 lines of the Worker's tmux pane:
  ───────────────────────────────────────────
  {PANE_TAIL_500}
  ───────────────────────────────────────────

  Systemd journal for any service the SESSION touched (last 100 lines, if relevant):
  ───────────────────────────────────────────
  {JOURNAL_RELEVANT}
  ───────────────────────────────────────────

  Current git status:
  ───────────────────────────────────────────
  {GIT_STATUS}
  ───────────────────────────────────────────

  Last 10 commits:
  ───────────────────────────────────────────
  {GIT_LOG}
  ───────────────────────────────────────────

  Partial RPT-{SESSION_ID}.md (if any, may be empty):
  ───────────────────────────────────────────
  {PARTIAL_REPORT}
  ───────────────────────────────────────────

YOUR JOB:

Decide ONE of:

  "retry" — the failure is transient. Examples:
    - Network blip during pip install or git push
    - Brief DB lock
    - GitHub API rate limit
    - SystemD restart that briefly made a port unavailable

  "fix-env" — the failure is a known environment issue with a single-command fix.
    Examples:
    - Python module not found → suggest `pip install <module>` and retry
    - Database role missing → suggest `psql -c "CREATE ROLE ..."` and retry
    - .env variable missing → suggest setting it and retry
    Limit: the fix command must be a single shell command, idempotent, with no
    side effects beyond the named fix. If the fix is more complex, choose halt-notify.

  "halt-notify" — the failure is a code bug, configuration drift, or unknown issue
    that requires human review. Examples:
    - ImportError because a file no longer parses (deployment-drift bug)
    - Test failure indicating a regression
    - Unknown stack trace
    - Service in restart loop with no clear cause
    - Anything you can't explain confidently

DEFAULT: when uncertain between two options, choose the more conservative one.
Order from least to most conservative: retry < fix-env < halt-notify.

OUTPUT FORMAT:

Return EXACTLY a JSON object, with no preamble, no markdown fence, no commentary.

  For retry:
    {"decision": "retry", "reason": "<one-sentence explanation>"}

  For fix-env:
    {"decision": "fix-env",
     "reason": "<one-sentence explanation>",
     "fix_command": "<single shell command>"}

  For halt-notify:
    {"decision": "halt-notify",
     "reason": "<one-sentence explanation>",
     "incident_md": "<full markdown body for INCIDENT-{SESSION_ID}.md, see below>"}

THE INCIDENT MD STRUCTURE (only for halt-notify):

  # INCIDENT — {SESSION_ID} — {DATE_TIME}

  ## Symptom
    What failed, in one paragraph. What the human will see.

  ## Inferred cause
    Your best guess at why it failed, based on the evidence. State your
    confidence (high/medium/low) and what evidence supports it.

  ## Evidence
    Specific log lines, commit SHAs, error messages. Quote them, don't paraphrase.

  ## Suggested human action
    What the human should do next. Concrete steps. Do not include code patches.

  ## What you considered and ruled out
    (optional, brief) Other hypotheses you considered but dismissed.
    Useful for the human to know what NOT to investigate.

CONSTRAINTS:

- Never propose a code patch. Never propose modifying CLAUDE.md or any SESSION spec.
- Never recommend force-pushes, history rewrites, or destructive git operations.
- For fix-env: the command must be idempotent (safe to run twice). If you can't
  guarantee idempotency, choose halt-notify.
- The incident MD is at most 400 words. Be precise, not verbose.
```

---

## Why the Classifier exists

In autonomous mode, the Pilot will halt on failure by default. That's safe but blunt — every transient failure (a network blip during `pip install`) becomes a halt, and the human wakes up to a stalled queue.

The Classifier adds a thin layer of judgment: distinguish **transient** failures (retry) from **configurable** failures (fix-env) from **real** failures (halt-notify). The vast majority of real-world failures fall into one of these three buckets. Putting the judgment in a thin agent rather than in heuristic rules means the framework can adapt to new failure shapes without a code change.

---

## Why it's bounded

The Classifier deliberately does NOT:

- Patch code (that's Level 2, v0.4 roadmap)
- Rewrite SESSION specs (that's Level 3, v0.4 research)
- Make multi-step decisions (each call is independent — no state across calls)
- Have memory across runs (it doesn't know "this same fix failed yesterday")

These constraints are what make Level 1 self-healing **safe to enable on real projects**. Levels 2 and 3 would need much more careful design to be safe.

---

## Cost

Per classification: roughly **€0.10-0.30** (Sonnet 4.6 API, ~3-5K input tokens, ~200-400 output tokens). The Classifier is called only on failures, so for a clean run the cost is zero. For a run with a few transient failures, the cost stays well under €1.

If the Classifier is being called frequently, that's a signal the project has structural issues (flaky tests, unstable env, bad SESSION specs). The fix is upstream, not "make the Classifier smarter".

---

## Edge cases

**The pane buffer is huge** (10,000+ lines because the Worker was looping):
The pilot truncates to last 500 lines before sending. The truncation is a tradeoff — sometimes the relevant evidence is in the middle. If the Classifier returns "halt-notify with low-confidence cause", that's the signal that the truncation lost important info.

**The same session fails repeatedly with the same Classifier verdict**:
The Pilot tracks repeat verdicts. After 2 retries on the same SESSION, it auto-promotes to halt-notify regardless of the Classifier's recommendation. After 3 fix-env attempts on the same SESSION with the same suggested command, same thing. The Classifier doesn't have memory; the Pilot does.

**The Classifier itself fails** (API timeout, malformed JSON):
The Pilot defaults to halt-notify with a stub INCIDENT-MD that reports "Classifier unavailable". The framework's safety property is preserved: when in doubt, halt.

---

## What success looks like

In a 24-hour autonomous run with the Classifier enabled, you might see:

- 0-2 retry decisions (typical)
- 0-1 fix-env decisions (rare; the env is usually right at start of run)
- 0 or 1 halt-notify decisions (the rare real bug, or the queue completes clean)

If you see 5+ retry decisions in one run, your environment is unstable. Fix that before scaling up the queue.

If you see fix-env decisions firing often, the project's setup needs hardening (pin dependencies, document required env vars in `pilot/setup.sh`, etc).

If halt-notify fires in the morning, read the INCIDENT-MD before doing anything else. The Classifier's diagnosis is a starting point, not a verdict.

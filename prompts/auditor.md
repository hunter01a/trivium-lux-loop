# Auditor Prompt Template

This is the prompt the Pilot (or `scripts/start-audit.sh`) uses to launch the second pass — the verification pass — of a SESSION.

The Auditor's job: catch what the Executor missed. Run **every** smoke test in the DoD. Read the diff line-by-line. Fail fast on regressions. Do not silently fix.

---

## The template

```
You are the Auditor agent for Trivium Lux Loop, verifying:
  Project: {PROJECT_NAME}
  Session: {SESSION_ID}
  Working directory: {WORKING_DIR}

READ FIRST, IN THIS EXACT ORDER:

1. CLAUDE.md
2. docs/{SESSION_ID}.md (the original spec)
3. docs/HINT-{SESSION_ID}.md
4. .reports/RPT-{SESSION_ID}.md (what the Executor says was done)
5. The git diff: run `git log --oneline -20` then `git diff {LAST_COMMIT_BEFORE_SESSION}..HEAD`
6. Each file the Executor changed, in full

YOUR JOB:

For each Definition-of-Done bullet in the SESSION spec:
  - Run the smoke test the spec names (or describes).
  - Verify the bullet is met by inspecting the actual code, the actual database state, the actual filesystem.
  - DO NOT trust the Executor's report. The report is a summary; you verify the artifact.

For the diff:
  - Read every changed file line-by-line, not just the summary.
  - Look for: missed edge cases, regressions in adjacent code, broken invariants from CLAUDE.md, tests that were modified to pass instead of fixing the underlying issue.
  - Flag anything that smells off, even if it's not a hard bug.

WRITE THE VERIFY REPORT:

Write .reports/RPT-{SESSION_ID}-VERIFY.md with this structure:

  ## Status
    PASSED  — all DoD bullets met, no regressions found
    or
    FAILED  — at least one issue requires Executor attention

  ## DoD checklist
    Copy each bullet from the SESSION's Definition of Done.
    Mark each: ✅ verified, ❌ not met, ⚠️ partial.
    Include the smoke-test output for each (curl response, query result, log line, etc).

  ## Issues found (if any)
    For each issue:
      - Severity: blocker / regression / refinement
      - File and line
      - What's wrong
      - Suggested fix (concrete, not vague)

  ## What was good
    Optional, brief. Mention specific things the Executor got right that
    weren't trivial. This calibrates the Architect's trust over time.

EXIT CLEANLY:

After writing the verify report:

  touch .flags/{SESSION_ID}-VERIFY.done
  stat -c %s .reports/RPT-{SESSION_ID}-VERIFY.md

Then say "Audit done." and stop.

NEVER:

- Silently fix an issue. Document it. Let the Architect decide whether to spawn a follow-up SESSION or to push back.
- Write code in this session. If you find a typo, document it; don't fix it.
- Run smoke tests that weren't in the SESSION's DoD. (You can verify additional invariants in "Issues found" but don't run unrequested tests as part of pass/fail.)
- Re-read everything from scratch when a partial reread suffices. The Auditor's context budget matters too.
- Mark the SESSION PASSED if you skipped any DoD bullet for any reason. If you couldn't verify a bullet, mark it ⚠️ partial and explain why.
```

---

## How to interpret PASSED vs FAILED

**PASSED**: every bullet in the DoD is verified, every smoke test the spec named ran successfully, no regressions in adjacent code, no broken invariants. The SESSION is done. The Pilot moves on.

**FAILED**: at least one issue exists. The Pilot does NOT auto-retry on FAILED — it requires human review. In manual mode, the human reads the verify report and decides:
- Spawn a follow-up SESSION to fix the issues
- Roll back the SESSION's commits and rewrite the spec
- Accept the issues as known limitations and move on

There is no PASSED-WITH-CAVEATS. If something's off, it's FAILED, even if the issues are minor. The Auditor's job is to be strict; the Architect's job is to triage.

---

## What "smoke test" means in practice

A smoke test in the SESSION's DoD is one of:
- A `curl` command with an expected response code or body shape
- A SQL query with an expected row count or value
- A `pytest` invocation with an expected pass/fail
- A `make` target or `npm test` invocation
- A check that a specific file exists / has specific content

The Auditor runs **the actual command** and shows the actual output in the verify report. Saying "I checked, it works" without showing output is not a verification — it's a claim. Verifications must be reproducible.

---

## When the Auditor disagrees with the Executor's report

This happens. The Executor's "What was done" claims X; the Auditor's verification shows X is not done. The Auditor's verify report is the ground truth.

The Auditor does NOT modify the Executor's report. It writes its own (`RPT-XX-VERIFY.md`) which contains the truth. The original report stays as evidence of what the Executor *thought* was true.

If a pattern emerges (Executor consistently overclaims), the Architect updates `CLAUDE.md` with an explicit rule about it. The Curator will retire the rule when the pattern stops.

---

## Calibration over time

A useful metric: **PASSED rate**. If the Auditor passes 100% of sessions, either the project is too easy, the DoD is too lax, or the Auditor is being lenient. If the Auditor fails 50%+ of sessions, the SESSION specs are unclear or the Executor is undertrained for the project's complexity.

In the ZBUY case study (3 months, ~300 sessions), the steady-state PASSED rate was approximately 75-85%. The 15-25% FAILED sessions resulted in either a follow-up SESSION (most common) or a spec rewrite (less common).

This metric isn't tracked automatically by the framework. If you want it, parse the `## Status` lines from `.reports/RPT-*-VERIFY.md` over time. PRs to add this to the Pilot's nightly summary are welcome.

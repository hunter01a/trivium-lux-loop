# Lessons Learned

This file documents specific, named bugs that shaped the design of Trivium Lux Loop. They are **not** general advice — they are concrete failures that produced concrete fixes that produced concrete code in this repository.

If you skip this file, you will rediscover these bugs on your own time.

---

## Lesson 1 — String-match completion is a false-positive factory

### What happened

On the first launch of the LuxLab v2 hybrid pilot (May 10, 2026, ~18:00 CEST), all eight queued sessions reported `SUCCESS` within 24 seconds. The eight audits that should have produced 10-30 KB of analysis each, and the seven work sessions that should have produced thousands of lines of code, produced **nothing**. The `.audits/` and `.reports/` directories were untouched. `git log` showed no new commits.

The pilot had asked Claude Code to perform each session and to write `SESSION IB0X COMPLETATA` at the end as a completion marker. The watcher polled the tmux pane buffer for that string and, when found, considered the session done.

But the **prompt itself contained the phrase** `SESSION IB0X COMPLETATA` (the pilot was telling Claude what to write). The terminal echoed the prompt before Claude processed it. The watcher saw its own words in the buffer and matched. Three seconds per session, eight sessions, twenty-four seconds total, zero work done.

### Why it's tempting

`grep` on a tmux pane is the most natural way to detect "this session is finished". It works in a console for humans. It works in `expect` scripts for old TTY automation. It feels like the obvious approach.

It fails for LLMs because LLMs are conversational. They echo. They quote. They restate the user's instructions before responding. Anything you tell them to write at the end, they may write in the middle, or at the start, or never, or three times. String-match has no way to distinguish prompt from response.

### The fix in this repo

The pilot now uses a **two-condition file-flag protocol**:

1. The session prompt ends with: `touch .flags/SESSION-XX.done && stat -c %s .reports/RPT-XX.md`
2. The watcher polls **the filesystem**, not the pane.
3. Completion requires both: the flag file exists AND `.reports/RPT-XX.md` is at least 1000 bytes.

Both conditions must hold. The flag alone isn't enough — Claude could `touch` it accidentally. The size check alone isn't enough — a partial report from a previous run might already be there. Together they're robust.

The implementation is in `scripts/watcher.sh`. About fifteen lines of bash. There is no clever logic — there is only the right test.

### Generalization

If your detection mechanism reads anything that the agent itself produces in a stream (stdout, terminal pane, log file), it can confuse the prompt with the response. **Use side-channels** — file flags, exit codes, dedicated output files with size or hash validation. The filesystem is your friend; the tmux pane is not.

---

## Lesson 2 — Deployment drift kills services that "should work"

### What happened

After the LuxLab v2 hybrid pilot ran successfully (1h 56min, eight sessions, zero halts), we tried to add a small `/api/auth/me` endpoint by hand from a chat session — outside the framework, outside an Executor session.

The patch touched two files. The first patch (`auth.py`) was clean. The second patch (`users.py`) injected a Python import in the wrong place: it landed inside an existing block, broke the block's indentation, and produced a file that no longer parsed.

We didn't notice because we restarted the service before validating. Gunicorn entered a restart loop:

```
luxlab-api.service: Main process exited, code=exited, status=3/NOTIMPLEMENTED
luxlab-api.service: Failed with result 'exit-code'.
luxlab-api.service: Scheduled restart job, restart counter is at 70.
```

`https://api.luxlab.it/docs` returned `502 Bad Gateway`. The whole production backend was down. Restart counter climbed past 70 in two minutes.

### Why it's tempting

When you've been running the framework for hours and everything is green, a "small one-line change" feels safe. You skip the Executor session. You skip the audit pass. You patch in your shell and restart the service.

The framework's value comes from its discipline. The moment you operate outside it, you're back to manual deployment with all the manual deployment risks.

### The fix in this repo

The recovery itself was 90 seconds:

```bash
sudo -u luxdev git -C /var/www/luxlab-api checkout app/routers/users.py
sudo systemctl restart luxlab-api
```

The framework-level fix is **`scripts/verify-pilot-integrity.sh`** (mandatory before launching the Pilot in autonomous mode) and **never restart a service without first running the equivalent of `python3 -c "from app.main import app"`**. If the import fails, the service won't start; better to learn that in the foreground than to have systemd restart-loop while you're not looking.

The longer-term fix is the **Classifier agent** (v0.3 experimental). When the pilot's normal completion logic fails, the Classifier reads the systemd journal and the gunicorn error log, classifies the failure as one of `transient (retry) / config (fix-env-and-retry) / code-bug (halt-notify)`, and acts accordingly. For an `ImportError` like this one, it would have returned `code-bug (halt-notify)` with a structured payload identifying the offending file. Diagnosis instant; fix still human; service back up in seconds instead of minutes.

### Generalization

**Never apply a patch outside an Executor session.** Even a one-line import change. Even something obvious. The framework's discipline only protects you when you stay inside it. The moment you patch by hand, you re-enter the world where deployment drift happens — where the source contains the fix but the running process doesn't.

If you must patch by hand:
1. `git status` first — make sure you're patching against a clean tree
2. Validate the file parses: `python3 -c "from app.main import app"` (or your stack's equivalent)
3. Restart only after step 2 returns silently
4. `git commit` immediately, even if you'll squash later

This is true for any framework, not just this one. But it's especially true here because the Pilot in autonomous mode trusts that the codebase you handed it parses. If it doesn't, the audit session will fail to import the modules it's auditing, and you'll get a confusing report about "missing modules" when the actual problem is a broken paste from twenty minutes ago.

---

## Patterns these two lessons share

Both bugs share a structure: **the obvious approach felt safe, and was not**.

- String-match completion: obvious because it's how humans verify things in a console.
- Hand-patching for one-line fixes: obvious because the patch is small and the framework feels like overkill.

The framework's existence is justified by these moments — the moments when "obvious" is wrong. Trivium Lux Loop is opinionated because the unopinionated version of itself is the version that hits these bugs. If you find yourself thinking "I'll just skip the Executor for this one", reread Lesson 2.

---

## Future lessons

This file will grow. v0.4 will document failures from the Auto-fix and Re-architect agents, neither of which exists yet. When they fail (and they will), their failures will live here, with the same structure: **what happened**, **why it was tempting**, **the fix in this repo**, **generalization**. Lessons that don't generalize don't make it into this file — they live in the case studies for the project that produced them.

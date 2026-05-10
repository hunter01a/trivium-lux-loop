#!/usr/bin/env python3
"""
classifier.py — Trivium Lux Loop v0.3 Level 1 self-healing classifier.

Called by pilot.sh on session failure (only when enable_classifier=true).
Reads failure context, calls the Anthropic API, returns a decision.

Three possible verdicts:
  - retry        : transient failure, re-run the same SESSION
  - fix-env      : known env issue, run a single-command fix then retry
  - halt-notify  : real failure, stop the queue, write INCIDENT-*.md

This module deliberately does NOT:
  - Patch code
  - Modify SESSION specs or CLAUDE.md
  - Run multi-step decisions
  - Persist state across calls

See docs/autonomous-mode.md and prompts/classifier.md for the full design.

Usage:
  python3 pilot/classifier.py --session SESSION-AUTH --failure-mode no_completion_flag

Output (stdout): a JSON object matching the schema in prompts/classifier.md.
Exit code: 0 on success (regardless of verdict), non-zero on classifier-internal failure.
"""

import argparse
import json
import os
import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path

try:
    import anthropic
except ImportError:
    print("anthropic package not installed. pip install anthropic", file=sys.stderr)
    sys.exit(1)


PROMPT_TEMPLATE = """\
You are the Classifier agent for Trivium Lux Loop, v0.3.

A Claude Code session running in autonomous mode has failed. Your job is to
read the failure context and return ONE of three decisions, with structured
supporting data.

You will not modify code, specs, or rules. Your output is a JSON object with
at most three fields. Nothing else — no markdown, no preamble, no commentary.

CONTEXT:

  Project: {project}
  Session: {session_id}
  Failure mode: {failure_mode}

  Last 500 lines of the Worker's tmux pane:
  ───────────────────────────────────────────
{pane_tail}
  ───────────────────────────────────────────

  Systemd journal (last 100 lines, if any service was touched):
  ───────────────────────────────────────────
{journal}
  ───────────────────────────────────────────

  Current git status:
  ───────────────────────────────────────────
{git_status}
  ───────────────────────────────────────────

  Last 10 commits:
  ───────────────────────────────────────────
{git_log}
  ───────────────────────────────────────────

  Partial RPT-{session_id}.md (may be empty):
  ───────────────────────────────────────────
{partial_report}
  ───────────────────────────────────────────

YOUR JOB:

Decide ONE of:

  "retry"       — transient failure (network, lock, rate-limit, brief restart)
  "fix-env"     — known env issue with a single-command fix (idempotent)
  "halt-notify" — code bug, drift, or unknown; requires human review

Default to the most CONSERVATIVE decision when uncertain.
Order: retry < fix-env < halt-notify.

OUTPUT FORMAT (JSON only):

For retry:
  {{"decision": "retry", "reason": "<one-sentence>"}}

For fix-env:
  {{"decision": "fix-env",
   "reason": "<one-sentence>",
   "fix_command": "<single shell command, idempotent>"}}

For halt-notify:
  {{"decision": "halt-notify",
   "reason": "<one-sentence>",
   "incident_md": "<full markdown body, see template>"}}

INCIDENT MD TEMPLATE (only for halt-notify, max 400 words):

  # INCIDENT — {session_id} — {timestamp}

  ## Symptom
    What failed, in one paragraph.

  ## Inferred cause
    Best guess + confidence (high/medium/low) + supporting evidence.

  ## Evidence
    Specific log lines, commit SHAs, error messages. Quote, don't paraphrase.

  ## Suggested human action
    Concrete next steps. NO code patches.

  ## What you considered and ruled out (optional, brief)

CONSTRAINTS:
- Never propose a code patch.
- Never propose force-pushes or destructive git operations.
- For fix-env: the command must be idempotent.
- The incident MD is at most 400 words.
"""


def _truncate_lines(text: str, max_lines: int) -> str:
    lines = text.splitlines()
    if len(lines) <= max_lines:
        return text
    return "\n".join(lines[-max_lines:])


def _capture_pane(tmux_session: str, max_lines: int = 500) -> str:
    try:
        result = subprocess.run(
            ["tmux", "capture-pane", "-t", tmux_session, "-p", "-S", f"-{max_lines}"],
            capture_output=True, text=True, timeout=10,
        )
        return result.stdout if result.returncode == 0 else "(pane unavailable)"
    except Exception as e:
        return f"(pane capture failed: {e})"


def _capture_journal(service_name: str | None) -> str:
    if not service_name:
        return "(no service touched)"
    try:
        result = subprocess.run(
            ["journalctl", "-u", service_name, "-n", "100", "--no-pager"],
            capture_output=True, text=True, timeout=10,
        )
        return result.stdout if result.returncode == 0 else "(journal unavailable)"
    except Exception as e:
        return f"(journal capture failed: {e})"


def _git(*args: str) -> str:
    try:
        result = subprocess.run(
            ["git", *args], capture_output=True, text=True, timeout=10,
        )
        return result.stdout if result.returncode == 0 else "(git command failed)"
    except Exception as e:
        return f"(git failed: {e})"


def _read_partial_report(session_id: str) -> str:
    path = Path(f".reports/RPT-{session_id}.md")
    if path.exists():
        return path.read_text()[:8000]   # cap to avoid blowing up the prompt
    return "(no partial report)"


def classify(
    session_id: str,
    failure_mode: str,
    *,
    project: str | None = None,
    tmux_session: str | None = None,
    service_name: str | None = None,
    model: str = "claude-sonnet-4-20250514",
) -> dict:
    project = project or Path.cwd().name
    tmux_session = tmux_session or f"trivium-work-{session_id}"

    pane_tail = _truncate_lines(_capture_pane(tmux_session), 500)
    journal = _truncate_lines(_capture_journal(service_name), 100)
    git_status = _git("status", "--short")
    git_log = _git("log", "--oneline", "-10")
    partial_report = _read_partial_report(session_id)

    prompt = PROMPT_TEMPLATE.format(
        project=project,
        session_id=session_id,
        failure_mode=failure_mode,
        pane_tail=pane_tail,
        journal=journal,
        git_status=git_status,
        git_log=git_log,
        partial_report=partial_report,
        timestamp=datetime.now().isoformat(timespec="seconds"),
    )

    api_key = os.environ.get("ANTHROPIC_API_KEY")
    if not api_key:
        raise RuntimeError("ANTHROPIC_API_KEY not set")

    client = anthropic.Anthropic(api_key=api_key)

    response = client.messages.create(
        model=model,
        max_tokens=2000,
        messages=[{"role": "user", "content": prompt}],
    )

    text = response.content[0].text.strip()

    # Strip code-fence if Claude added one despite instructions
    text = re.sub(r"^```(?:json)?\n?", "", text)
    text = re.sub(r"\n?```$", "", text)

    try:
        decision = json.loads(text)
    except json.JSONDecodeError as e:
        raise RuntimeError(f"Classifier returned non-JSON: {text[:300]}") from e

    if "decision" not in decision:
        raise RuntimeError(f"Classifier missing 'decision' field: {decision}")

    if decision["decision"] not in {"retry", "fix-env", "halt-notify"}:
        raise RuntimeError(f"Invalid decision: {decision['decision']}")

    # Write INCIDENT-XX.md if halt-notify
    if decision["decision"] == "halt-notify" and "incident_md" in decision:
        incident_path = Path(f".reports/INCIDENT-{session_id}-{datetime.now().strftime('%Y%m%d-%H%M%S')}.md")
        incident_path.parent.mkdir(exist_ok=True)
        incident_path.write_text(decision["incident_md"])
        decision["incident_path"] = str(incident_path)

    return decision


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--session", required=True, help="SESSION id")
    p.add_argument("--failure-mode", required=True,
                   choices=["timeout", "no_completion_flag", "report_too_small",
                            "exit_nonzero", "watcher_timeout"])
    p.add_argument("--project", default=None)
    p.add_argument("--tmux-session", default=None)
    p.add_argument("--service-name", default=None,
                   help="systemd service name to read journal from (optional)")
    p.add_argument("--model", default="claude-sonnet-4-20250514")
    args = p.parse_args()

    try:
        decision = classify(
            args.session,
            args.failure_mode,
            project=args.project,
            tmux_session=args.tmux_session,
            service_name=args.service_name,
            model=args.model,
        )
        print(json.dumps(decision))
        return 0
    except Exception as e:
        # Fall back to halt-notify with a stub incident
        fallback = {
            "decision": "halt-notify",
            "reason": f"classifier internal error: {e}",
            "incident_md": f"# INCIDENT — {args.session} — {datetime.now().isoformat(timespec='seconds')}\n\n"
                           f"## Symptom\nClassifier itself failed: {e}\n\n"
                           f"## Suggested human action\nReview Worker pane and reports manually.\n",
        }
        print(json.dumps(fallback))
        return 0  # Pilot reads exit 0 + halt-notify decision


if __name__ == "__main__":
    sys.exit(main())

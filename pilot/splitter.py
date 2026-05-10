#!/usr/bin/env python3
"""
splitter.py — Trivium Lux Loop on-the-fly block-mode splitter.

Called by pilot.sh when the Watcher detects context-budget overrun mid-session.
Reads:
  - The original SESSION spec
  - The partial report (what got done before SIGUSR2)

Calls the Anthropic API to produce:
  - docs/SESSION-XX-PART-A.md — what's already done (verify-only spec)
  - docs/SESSION-XX-PART-B.md — what remains (full scope, fresh context)

Exits with the new SESSION ids on stdout (one per line), so pilot.sh can
enqueue them at the head of the queue.

Usage:
  python3 pilot/splitter.py --session SESSION-MIGRATION-V2

See docs/block-mode.md for the full design.
"""

import argparse
import json
import os
import re
import sys
from datetime import datetime
from pathlib import Path

try:
    import anthropic
except ImportError:
    print("anthropic package not installed. pip install anthropic", file=sys.stderr)
    sys.exit(1)


PROMPT_TEMPLATE = """\
You are splitting a Trivium Lux Loop SESSION mid-flight because it ran out of
context budget. The Worker has already done some work and written a partial
report. You need to produce two new SESSION specs:

PART-A: a short verify-only spec confirming the partial work is integrated.
        Its DoD bullets reference the commits that already exist.
        It runs as a quick Auditor-style check, then declares success.

PART-B: a full SESSION spec for the remaining work.
        It does NOT reread PART-A's content; it picks up from where the
        partial report says it left off.
        It carries forward only what's needed (commit SHAs, file names,
        any decisions made) — NOT the full prose of the original spec.

Output JSON only, no preamble, no markdown fence:

{{
  "part_a": {{
    "id": "SESSION-XXX-PART-A",
    "spec": "<full markdown body>"
  }},
  "part_b": {{
    "id": "SESSION-XXX-PART-B",
    "spec": "<full markdown body>"
  }}
}}

ORIGINAL SESSION SPEC:
─────────────────────────────────────────────────────
{original_spec}
─────────────────────────────────────────────────────

PARTIAL REPORT (what got done before context budget overrun):
─────────────────────────────────────────────────────
{partial_report}
─────────────────────────────────────────────────────

CONSTRAINTS:
- PART-A must be ≤80 lines.
- PART-B must be ≤200 lines.
- Both must have explicit Definition of Done bullets.
- PART-B's spec must NOT include the entire original spec quoted —
  reference it by id, summarize what changed, list what remains.
- The split must be clean: no overlapping work, no orphaned tasks.
"""


def split_session(session_id: str, model: str = "claude-sonnet-4-20250514") -> tuple[str, str]:
    spec_path = Path(f"docs/{session_id}.md")
    if not spec_path.exists():
        raise FileNotFoundError(f"Spec not found: {spec_path}")

    partial_path = Path(f".reports/RPT-{session_id}.md")
    partial_report = (
        partial_path.read_text() if partial_path.exists() else "(no partial report — split blindly)"
    )

    original_spec = spec_path.read_text()

    prompt = PROMPT_TEMPLATE.format(
        original_spec=original_spec,
        partial_report=partial_report[:10_000],   # cap
    )

    api_key = os.environ.get("ANTHROPIC_API_KEY")
    if not api_key:
        raise RuntimeError("ANTHROPIC_API_KEY not set")

    client = anthropic.Anthropic(api_key=api_key)

    response = client.messages.create(
        model=model,
        max_tokens=8000,
        messages=[{"role": "user", "content": prompt}],
    )

    text = response.content[0].text.strip()
    text = re.sub(r"^```(?:json)?\n?", "", text)
    text = re.sub(r"\n?```$", "", text)

    try:
        result = json.loads(text)
    except json.JSONDecodeError as e:
        raise RuntimeError(f"Splitter returned non-JSON: {text[:300]}") from e

    part_a = result["part_a"]
    part_b = result["part_b"]

    a_path = Path(f"docs/{part_a['id']}.md")
    b_path = Path(f"docs/{part_b['id']}.md")

    a_path.write_text(part_a["spec"])
    b_path.write_text(part_b["spec"])

    # Archive the original — we're not deleting, just renaming so future readers
    # know the original spec was split mid-flight
    archive_path = spec_path.with_suffix(f".md.split-{datetime.now().strftime('%Y%m%d-%H%M%S')}")
    spec_path.rename(archive_path)

    return part_a["id"], part_b["id"]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--session", required=True)
    p.add_argument("--model", default="claude-sonnet-4-20250514")
    args = p.parse_args()

    try:
        a_id, b_id = split_session(args.session, model=args.model)
        print(a_id)
        print(b_id)
        return 0
    except Exception as e:
        print(f"Splitter failed: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())

# Changelog

All notable changes to Trivium Lux Loop are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [0.3.0] — 2026-05-11

The autonomous-mode and triple-pass release.

### Added

- **Triple pass** (`docs/triple-pass.md`, `prompts/p3-refiner.md`, `scripts/start-refine.sh`).
  Pass 3 is a Refiner agent that reads only the SESSION spec and the post-P2 codebase,
  with no problem MDs or bug history. Catches what bug-tunneled passes miss.
- **Autonomous mode** (`docs/autonomous-mode.md`, `scripts/pilot.sh`, `scripts/watcher.sh`,
  `pilot/config.yaml.example`). Pilot orchestrates a queue of sessions in tmux with
  file-flag completion detection.
- **Block-mode auto-split** (`pilot/splitter.py`). Pilot detects context budget overrun
  mid-session and automatically splits the SESSION into PART-A and PART-B via the
  Anthropic API.
- **Classifier agent** (`pilot/classifier.py`, `prompts/classifier.md`). Experimental
  Level 1 self-healing — opt-in. On session failure, classifies as retry / fix-env /
  halt-notify. Never writes code.
- **Pilot integrity check** (`scripts/verify-pilot-integrity.sh`). Pre-flight verification
  that catches the deployment-drift bug from `docs/lessons.md` Lesson 2.
- **Lessons file** (`docs/lessons.md`). Documents the two production bugs that shaped
  v0.3's design: string-match completion (Lesson 1) and deployment drift (Lesson 2).
- **Italian README** (`README.it.md`) — full translation of the main README.
- **LuxLab v2 case study** (`examples/case-study-luxlab-v2.md`). First end-to-end
  autonomous-mode pilot run, May 10 2026, with real numbers.

### Changed

- `docs/why-double-pass.md` → `docs/why-multi-pass.md`. The argument is generalized
  to cover triple-pass and explains why P4+ has diminishing returns.
- `examples/case-study.md` → `examples/case-study-zbuy.md`. The original case study
  is renamed to make room for the new LuxLab v2 case study and is rewritten with
  more detail and more honesty about what didn't work.
- `AGENTS.md` updated to define Refiner (P3), Pilot, and Classifier alongside the
  original four agents.

### Did not change

- The four core agents (Architect, Executor, Auditor, Curator).
- The file-system bus design.
- The Compact Protocol (English keys + Chinese values), still opt-in.
- The 50% context rule.
- The MIT license.

### Known limitations

- Autonomous mode has been run end-to-end on one project (LuxLab v2) at the time of
  writing. The Splitter and Classifier are validated by design but have not yet seen
  many production failures.
- Windows is not supported (tmux dependency).
- Levels 2 (auto-fix) and 3 (re-architect) of self-healing are roadmap, not v0.3.

---

## [0.2.0] — 2026-04-19

The block-mode and Curator self-pruning release.

### Added

- Block mode for SESSION specs longer than ~250 lines (`docs/block-mode.md`,
  `scripts/split-task.sh`, `scripts/finalize-task.sh`).
- Curator agent for off-loop pruning of `CLAUDE.md` (`docs/curator-protocol.md`,
  `prompts/curator.md`, `scripts/run-curator.sh`).
- `safe-push` discipline: tags before pushes, force-push forbidden.

### Changed

- `prompts/executor.md` and `prompts/auditor.md` hardened with explicit "never silently fix"
  and report-first rules.

---

## [0.1.0] — 2026-02-27

Initial release.

### Added

- Four-agent design (Architect, Executor, Auditor, Curator).
- File-system bus (`CLAUDE.md`, `docs/SESSION-*.md`, `.reports/RPT-*.md`).
- Context budget rule (50% Sonnet, 40% Opus).
- Compact Protocol (English keys + Chinese values, opt-in).
- ZBUY case study seed.
- MIT license.

# Compact protocol

**Agents talk to each other in compressed notation: English structural keys + Chinese value content. Humans always get full, articulate prose.**

> **Who benefits:** this protocol is primarily useful for **API users paying per-token**, where the 15–30% reduction on intermediate files translates directly into cost savings. On **flat-rate plans** (Claude Pro, Max, Team) the direct cost benefit is zero, but there's still a secondary benefit — less context burned on agent-to-agent files means more headroom for the actual work before auto-compact triggers. Feel free to skip this protocol if you're on a flat plan and your sessions never run out of context.

---

## The insight

Token budgets are the primary constraint on long Claude Code sessions. Most of the context an agent loads is spent on verbose English prose in task files and session reports — prose written *by* an LLM *for* an LLM. That prose doesn't need to be grammatical English. LLMs parse Chinese as fluently as they parse English, and Chinese carries significantly more meaning per token.

The pattern: **structural keys stay in English** (they're short and stable — `TASK:`, `GOAL:`, `S1:`, `F:`, `OK:`, `TAG:`). **Descriptive values go in Simplified Chinese.**

The result is 15–30% fewer tokens on intermediate files, on top of the savings from removing flowing prose entirely. Over a long project with hundreds of sessions, that compression multiplies into real context headroom for the actual work.

---

## Why Chinese specifically

Two properties make it the right choice:

1. **Token density.** Modern BPE tokenizers (including Claude's) treat each Chinese character as 1–2 tokens, but a single character can carry the semantic weight of 3–8 English letters. For descriptive content — which is where TASK and RPT files are heavy — the net compression is material.

2. **It's a natural language.** No proprietary shorthand, no framework-specific DSL, no dependency on any other repo's convention. Agents understand it fluently because it's in their training data; humans who happen to read Chinese can follow along; humans who don't can translate any specific line with one `→ translate` call.

Keys stay English because they're already short (2–5 tokens each) and their stability helps the parser. Mixing them with Chinese gives no benefit.

---

## What compresses and what doesn't

### Compress (agents read these)

- `docs/TASK-*.md` — task files the Architect writes for the Executor
- `docs/RPT-*.md` — session reports the Executor writes for the Auditor
- `docs/RPT-*-VERIFY.md` — Auditor reports for the next session's Architect

### Don't compress (humans read these, or full context matters)

- `CLAUDE.md` — humans maintain this; keep it readable
- `README.md` / `docs/` design docs — for human onboarding
- `rules/retired-rules.md` — the graveyard; humans grep this
- **The final response from any agent to the human** — always full, articulate prose in the user's language

The rule: if the file is only ever consumed by an LLM mid-workflow, compress. If a human might ever read it for understanding, don't.

---

## Task file example

### Verbose (what the agent produces by default, ~240 tokens)

```markdown
# TASK: fix-auth-jwt

**Goal:** Fix the JWT refresh token bug where users are being logged out after 15 minutes

**Prerequisites:**
- Read: /var/www/project/CLAUDE.md
- Read: docs/RPT-previous-verify.md

**Context:**
Users are being logged out after 15 minutes due to a bug in the refresh token logic. The access token expiry is correct (15 min) but the refresh mechanism isn't triggering properly.

## Subtask 1: Diagnose the refresh flow

**What to do:**
Check the middleware that intercepts 401 responses and should trigger the token refresh. Verify that it's actually being called when tokens near expiry.

**Files likely involved:**
- frontend/src/lib/api-client.ts
- backend/auth/jwt.py

**Acceptance:**
Root cause identified and documented in the session report.

[...continues for subtasks 2 and 3]
```

### Compact (English keys + Chinese values, ~140 tokens)

```
TASK: fix-auth-jwt
GOAL: JWT刷新令牌过早过期,用户15分钟后被注销
CTX: CLAUDE.md + RPT-prev-verify.md
BG: 访问令牌过期正确(15分钟),刷新未触发

S1: 诊断刷新流程
F: frontend/src/lib/api-client.ts, backend/auth/jwt.py
DO: 检查401拦截器 + 刷新触发是否生效
OK: 根因已记录

S2: 修复刷新中间件
F: frontend/src/lib/api-client.ts
DO: 基于S1诊断实施修复
OK: 手动登录测试,会话持续超过15分钟

S3: 添加回归测试
F: backend/tests/auth/test_jwt_refresh.py
DO: 测试令牌接近过期,验证自动刷新
OK: pytest 通过

RULES:
- order: task-first, bonus-after
- STOP: 50% ctx → RPT-fix-auth-jwt.md
- TAG: [F][T][B][C][H][M][L]

OUT-OF-SCOPE:
- 会话超时配置重构(单独任务)
- OAuth流程(未涉及)
```

Same information. ~40% fewer tokens. The Executor parses both equally well.

---

## Report file example

### Compact RPT (what the Executor writes)

```
RPT: fix-auth-jwt
MODEL: claude-sonnet-4-x
CTX-AT-STOP: 42%
DATE: 2026-04-20 15:30

SUMMARY:
S1 [DONE] — 根因:axios实例缺少401拦截器
S2 [DONE] — 已添加拦截器,手动测试,会话持续
S3 [PARTIAL] — 测试已写,1断言失败,见findings

FINDINGS:
| # | FILE | PROBLEM | FIX | TAG |
|---|------|---------|-----|-----|
| 1 | api-client.ts:42 | 缺少401拦截器 | 添加axios.interceptors.response | [F] |
| 2 | api-client.ts:55 | 并发请求刷新竞争 | 添加请求队列 | [F] [B] |
| 3 | test_jwt_refresh.py:88 | 测试用同步客户端,刷新是异步 | 需要异步客户端fixture | [T] |
| 4 | auth/models.py:30 | refresh_token字段可为空,应NOT NULL | 需要迁移 | [B][M] |

TOUCHED:
frontend/src/lib/api-client.ts
backend/tests/auth/test_jwt_refresh.py

CMDS:
pytest backend/tests/auth/  # 7通过,1失败(S3异步fixture)
npm run build               # 绿

FOR-AUDITOR:
verify: #2 并发负载下的竞争处理
uncertain: 请求队列是否需要去重
deferred: #3 (需要异步fixture), #4 (schema变更)

RULE-CANDIDATE:
pattern: 处理认证请求的每个axios实例都必须注册401刷新拦截器
verify: grep -r "axios.create" frontend/src/ | xargs grep -L "interceptors.response"
proposed: "每个处理认证请求的axios实例必须注册401刷新拦截器。"
```

The same information in flowing English prose would be roughly 3x the token count.

---

## When the human steps in

The compact format is for **intermediate files**. The moment any agent produces output directly for the human — the final chat message, a summary you asked for, an explanation of a critical finding — that output is full prose in the user's language (Italian, English, or whatever the conversation is in). Always.

Rule of thumb: if the filename starts with `TASK-` or `RPT-`, compact format with Chinese values. Every other output, including the final message in claude.ai, is full prose.

---

## Teaching the agents the format

You don't need verbose instructions in every prompt. One paragraph in `CLAUDE.md` is enough:

```markdown
## Agent-to-agent communication format

For TASK-*.md and RPT-*.md files, use compact notation per docs/compact-protocol.md:
English structural keys (TASK, GOAL, CTX, S1, F, DO, OK, TAG), Simplified Chinese
for all descriptive values. Tables for findings. Full prose only in the final
human-facing response.

This saves ~15-30% tokens on intermediate files while English keys keep parsing reliable.
```

The LLM reads `compact-protocol.md` once at session start, then produces the format correctly thereafter.

---

## Failure modes

### The agent reverts to full English

First time you run a session with the compact rule, the Executor may still write verbose English reports out of training habit. Include an explicit reminder in the prompt: "Use compact format per docs/compact-protocol.md — English keys, Chinese values."

If it still reverts, you've likely asked too much — simplify the task and try again.

### Mixing simplified and traditional

Stick to **Simplified Chinese** (简体中文). It's more token-efficient than Traditional in most tokenizers, and the agents are more fluent in it. If a report comes back in Traditional, just note it in the prompt next time: "用简体中文".

### Over-compression

Don't try to compress file paths, code identifiers, or error messages — those are stable references that must match the codebase exactly. `frontend/src/lib/api-client.ts` stays as-is. Only prose-like value fields (GOAL, BG, DO, OK descriptions, FINDINGS problem/fix columns) get the Chinese treatment.

### Human tries to read a compact file

This is fine, actually. Structure is still visible (keys are in English, tables are tables). If you need to understand a specific line in Chinese, paste it into chat and ask for translation. It's faster than you'd think — the structural keys already tell you what each line *is*, so you only need translation for the content.

But if you find yourself reaching for compact files often, that's a signal — you might be micromanaging when you should trust the reports. The Architect session summary exists precisely to save you from reading every RPT.

---

## Diffing and review

Unexpected benefit: compact format is *easier* to diff. Changes to verbose English reports produce noisy diffs because prose reshuffles. Changes to tabular compact reports produce clean line-level diffs. `git log -p docs/` becomes genuinely useful for seeing what changed across sessions — even if you don't read Chinese fluently, you can see *where* things changed.

# Compact Protocol

The Compact Protocol is an opt-in token-density trick for **agent-to-agent** communication via the file system bus. It uses **English structural keys** with **Simplified Chinese value content**, achieving 15-30% token savings on prose-heavy intermediate files.

This document explains why it works, when to use it, and when not to.

---

## TL;DR

When the Architect writes `docs/SESSION-XX.md`, when the Executor writes `RPT-XX.md`, when the Auditor writes `RPT-XX-VERIFY.md`, those files are **read by other Claude Code sessions**, not by humans. The structure (sections, headers, key names) needs to be readable by tooling and search, but the *content* (what got done, what failed, why) doesn't need to be in English. It just needs to be tokens that the next agent can parse.

Simplified Chinese encodes prose in fewer tokens than English — roughly 60-70% on average for natural-language paragraphs. The structural keys stay in English so `grep` and the Curator and the human reviewer can navigate the files. The values switch to Chinese.

Result: agent-to-agent files are smaller, sessions burn less context budget reading them, more headroom for the actual work.

**Human-facing output stays in whatever language the human is chatting in.** The compact protocol is invisible to you in the chat.

---

## Example

A standard `RPT-XX.md` might look like:

```markdown
# Report SESSION-AUTH

## Summary
We implemented the JWT login endpoint with hybrid password verification.
The endpoint accepts email or username, validates the password using a
lazy migration from werkzeug-scrypt to bcrypt, and returns access and
refresh tokens. We also added the /me endpoint for session validation.

## Files changed
- app/routers/auth.py: new login + refresh + me endpoints (124 lines)
- app/core/security.py: hybrid verify_password with rehash on login
- ...
```

The compact-protocol version of the same file:

```markdown
# Report SESSION-AUTH

## Summary
我们实现了带混合密码验证的 JWT 登录端点。该端点接受邮箱或用户名,
使用从 werkzeug-scrypt 到 bcrypt 的懒迁移验证密码,并返回访问令牌
和刷新令牌。我们还添加了用于会话验证的 /me 端点。

## Files changed
- app/routers/auth.py: 新登录 + 刷新 + me 端点 (124 行)
- app/core/security.py: 混合 verify_password 在登录时重新哈希
- ...
```

The structural sections (`# Report`, `## Summary`, `## Files changed`) stay in English. File names, line counts, identifiers stay verbatim. Only the prose content switches.

Token count for the prose-only portions: roughly 55-65% of the English version, depending on the ratio of named entities to free prose.

---

## Why English keys

Tooling needs to navigate these files. `grep -r '## Definition of Done' docs/` should work. The Curator should be able to find rules by section header. The human reviewer should be able to skim the structure even if they don't read Chinese.

If you put both keys and values in Chinese, you lose all that. The framework stops being navigable, and the Curator can't classify rules because it doesn't know which lines are headers.

If you put both in English, you save no tokens but everything else works. That's fine — Compact Protocol is opt-in.

---

## Why Chinese specifically

We tested several languages for the values:

- **Chinese (Simplified)**: ~60-70% of English token count, native to Claude's tokenizer (it has dedicated tokens for common Chinese characters), no ambiguity in transliteration.
- **Japanese**: ~70-80% of English. Slightly more tokens than Chinese because hiragana/katakana take more tokens than hanzi.
- **Korean**: ~75-85% of English. Hangul is a phonetic script that tokenizes less efficiently than logographic scripts.
- **Arabic**: ~80-90% of English. RTL formatting issues in many editors. We don't recommend it for this protocol.
- **Compressed English (no articles, no prepositions)**: ~85% of English but unreliable — Claude sometimes "fills in" the missing words during recall, introducing errors.

Simplified Chinese won on tokens-per-meaning, on tokenizer support, and on editor compatibility. It's our default.

---

## When to enable Compact Protocol

Enable it when:

- You're on **API pay-per-token billing** and your project is generating many large reports
- Your sessions routinely read 5-10 prior reports as context, and the cumulative token cost of those reports is meaningful
- Your team is comfortable seeing Chinese in `RPT-*.md` files in commits (it's just text, but some teams have aesthetic preferences)

Don't enable it when:

- You're on a **flat-rate plan** (Pro/Max/Team) and the savings don't translate to dollars — you only gain context headroom, which is already not your bottleneck if your sessions are small
- Your reports are predominantly identifier-heavy (lots of file names, function names, SQL fragments) — the savings shrink because Chinese doesn't compress identifiers
- You're publishing the reports for human consumption (case studies, blog posts) — keep those English

---

## How to enable

In `pilot/config.yaml`:

```yaml
behavior:
  compact_protocol: true
```

Or in manual mode, the Architect's prompt template has a flag:

```bash
./scripts/new-task.sh fix-auth-jwt --compact
```

The prompt template will instruct the Executor and Auditor to write reports in Compact Protocol format. The Architect's SESSION specs can also be in Compact Protocol if the Architect is also Claude (not human) — but specs written by humans typically stay in English.

---

## Edge cases

**Search and grep**: Searching for an English phrase inside a Chinese-content file won't match (obviously). Use the structural keys for navigation. If you need to search content, search for identifiers (which stay in English) or use semantic search tooling.

**Diff readability**: `git diff` on a Chinese-content file is readable in modern terminals (UTF-8 has been standard for ~20 years). If your terminal misbehaves, that's a terminal config issue, not a protocol issue.

**Code blocks**: Code stays as-is. ` ```python\nprint("hello")\n``` ` is identical in both versions. Only natural-language prose switches.

**Mixed content**: Tables, JSON snippets, error messages from tools — all stay verbatim. The protocol is for *natural-language prose*, not for structured content.

---

## Honest disclaimers

- The token savings are **for API users**. Flat-plan users get usable context headroom, which is a real but harder-to-measure benefit.
- The protocol introduces a **mild cognitive load** for human reviewers who don't read Chinese. They can still use the structural keys to navigate, but skimming a report is harder. Some teams find this acceptable; others don't. It's a team decision.
- The protocol is **opt-in for a reason**. The default of English-everywhere is fine. Compact Protocol is for teams operating at meaningful API spend or in high-density Pilot runs where every kilobyte of context matters.

---

## Open question

Could we use Korean or Japanese for teams who prefer those? Yes — the protocol is encoding-agnostic. The default of Chinese is empirical (best tokens-per-meaning ratio in our testing) but you can override it in `pilot/config.yaml`:

```yaml
behavior:
  compact_protocol: true
  compact_language: ko   # or 'ja', 'zh' (default), 'en' (no compression)
```

If you measure better ratios with another language, please open an issue.

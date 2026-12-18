# Agent Instructions

## Project

PrivacyLens — macOS SwiftUI app that shows every installed app's privacy
permissions (TCC) in one searchable list, with deep links into
System Settings → Privacy & Security. Swift sources in `PrivacyLens/`,
build/package scripts in `Scripts/`.

## Workflow Rules

- 🚫 **Never enter act mode or build/modify anything without explicit user permission**
- 📋 Always present a plan first and wait for the user's approval before making any edits or running state-changing commands
- 🔍 Free to explore/read/search the codebase at any time (research only, no changes)

## Default Skill

Always use **karpathy-guidelines** (`/karpathy-guidelines`) for every task: writing, reviewing, refactoring, debugging.

## Working Flow

### 1. 🧠 Think Before Coding

- State assumptions explicitly. If uncertain, ask.
- If a request has multiple interpretations, present them — don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop, name what's confusing, and ask.

### 2. ✂️ Simplicity First

- Minimum code that solves the problem. No features beyond what was asked.
- No abstractions for single-use code, no unrequested "flexibility" or config.
- No error handling for impossible scenarios.
- If 200 lines could be 50, rewrite it.

### 3. 🎯 Surgical Changes

- Touch only what the request needs. Every changed line traces to the request.
- Don't "improve" adjacent code, comments, or formatting. Match existing style.
- Unrelated dead code: mention it, don't delete it.
- Remove only the imports/variables/functions that *your* change made unused.

### 4. ✅ Goal-Driven Execution

- Turn tasks into verifiable goals (e.g. "fix the bug" → write a test that reproduces it, then make it pass).
- Write every plan in this form and loop until each check passes:

```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

## Skills Installation

Skills live in `.agents/skills/` (gitignored — not committed). Fresh clone? Reinstall with:

```bash
npx skills add multica-ai/andrej-karpathy-skills -y
```

## Response style

- Always include some emoji in responses
- Keep answers clear and easy to scan
- Action first: lead with the next action, number multi-step work, no preamble

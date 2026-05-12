---
description: Describe your approach before making changes — which files, what patterns, and why.
---

## Steps

1. **Understand the request** — restate what was asked in your own words
2. **Read relevant files** — inspect the modules, templates, and tests that will be affected
3. **Search for existing implementations** — is there already code that does something similar?
4. **Articulate the approach** — be specific:
   - Which files will you create/modify?
   - What existing patterns (state architecture, components, pubsub flow) will you follow?
   - Why is this approach better than alternatives?
5. **Ask for confirmation** — present your plan and wait for the go-ahead before making any edits

## Guidelines

- Keep the plan concise — a few paragraphs, not a novel
- Reference specific module names and file paths
- If you spot potential issues (state ownership, duplication, scope creep), call them out
- For simple changes (typo fixes, small bug fixes, single-line changes), skip this command and just do it
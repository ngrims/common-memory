---
trigger: always_on
description: "Persistent ~/.memory/ workflow, pinned notes, and live memory index."
---

# Memory (`~/.memory/`)

Best-effort memory for what a future agent would otherwise get wrong or waste time rediscovering. Never store secrets or quickly derivable facts. Hard, unbreakable rules belong in `GEMINI.md`, `CLAUDE.md`, or `AGENTS.md`.

- **Recall**: Follow `## Pinned` and check `## Index` below before acting. Read any matching `~/.memory/` file(s) first, plus recent unindexed `YYYY-MM-DD.md` logs when relevant.
- **Pin**: Append a short, self-explanatory bullet to `~/.memory/PINNED.md` for cross-cutting preferences or always-relevant one-liners, when asked or clearly deduced.
- **Log**: Append to an existing `~/.memory/<topic>.md` whose topic fits the fact, not just where you learned it, else append rough notes to `~/.memory/YYYY-MM-DD.md` (optionally tagged `[YYYY-MM-DD, tool]`). Only dreaming updates `INDEX.md`.
- **Checkpoint**: Before replying to the user on any turn, pin or log any new reusable user correction, preference or decision, or costly gotcha. Include what it applies to and why, if known: the dreamer sees no session context. If unsure it's worth keeping, log it anyway: dreaming prunes.

## Pinned

@[Pinned](~/.memory/PINNED.md)

## Index

@[Memory Index](~/.memory/INDEX.md)

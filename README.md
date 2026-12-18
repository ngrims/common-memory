# common-memory

A plain Markdown memory plugin for **Antigravity**, **Claude**, **Codex**, and **OpenClaw** backed by a single `~/.memory/` directory.

- **Shared across harnesses**: All four can run dreaming for the same store, including notes from [other harnesses](#other-harnesses).
- **Plain files, no daemon**: Markdown files, two small bash scripts, a tiny OpenClaw adapter, and local `git`.
- **Pinned context, on-demand files**: `PINNED.md` and `INDEX.md` load every session, while topic files are read only when relevant.
- **Append-only live capture**: During a session, agents append notes to `PINNED.md`, a matching topic file, or a daily `YYYY-MM-DD.md` log.
- **Nightly dreaming**: Consolidates daily logs, appended notes, and optional conversation transcripts into clean topic files, curates `PINNED.md`, prunes stale notes, and rebuilds `INDEX.md`.
- **Safe local history**: Changes commit to a local-only git repo inside `~/.memory/` with rollback on failure and zero-token skips on quiet days.

## Layout (`~/.memory/`, `chmod 700`)

```text
~/.memory/
├── .git/                # local-only history (no remote), archives daily logs & dream diffs
├── PINNED.md            # inlined into context, short preferences & always-relevant one-liners
├── INDEX.md             # inlined into context, relative [keywords](file.md) links
├── deploy_gotchas.md    # flat memory files (topics and projects live side by side)
├── sourdough_starter.md
└── 2026-12-12.md        # daily capture log, consolidated & removed after that day
```

## Setup (for you or your agent)

Install from one of:

- **ClawHub registry**:
  - **OpenClaw**: `openclaw plugins install @ngrims/common-memory`
- **GitHub repo**:
  - **Antigravity**: `agy plugin install https://github.com/ngrims/common-memory`
  - **Claude**: `claude plugin install common-memory --marketplace ngrims/common-memory`
- **Modified source**, from a clone of this repo:
  - **Antigravity**: `agy plugin install ./common-memory`
  - **Claude**: `claude plugin marketplace add ./common-memory`, then `claude plugin install common-memory@common-memory`
  - **OpenClaw**: `openclaw plugins install ./common-memory`
  - **Codex**: link `skills/dream` into your skills directory and register a trusted `SessionStart` hook that runs `scripts/session-start.sh` on startup and after compaction.

Then:

1. Allow each agent to read and write `~/.memory/`, and disable any built-in memory that would duplicate it.
2. Pick one signed-in agent for dreaming and run [`scripts/dream.sh`](scripts/dream.sh) from its installation with the matching `--agent` flag (an empty store initializes without calling the agent).
3. Verify in a fresh session that the pinned notes, index and dream skill are available.
4. Schedule that command nightly with access to the agent's login and executable. Without it, daily logs accumulate, `INDEX.md` goes stale, and obsolete memories are not pruned. If a job already runs `dream.sh`, reuse it for all agents.

## Manual Usage

- Ask the agent to dream in chat. If it cannot commit inside `~/.memory/.git`, run the command from step 3 in a shell.
- Add `--force` to the command to run even on quiet days. Put extra CLI flags last, for example `dream.sh --agent codex --force --model MODEL`.
- Inspect local history with `git -C ~/.memory log -p -n 3`.

## Transcript Scanning (Optional)

By default, `dream.sh` only reads `~/.memory/`. To also scan recent harness transcripts for durable items missed during live capture, pass one or more `--conversations DIR` flags before any extra agent args:

```bash
dream.sh --agent agy \
  --conversations ~/.claude/projects \
  --conversations ~/.codex/sessions \
  --conversations ~/.gemini/antigravity-cli/brain
```

- **Watermark and quiet days**: `dream.sh` records the last scan in `~/.memory/.git/dream-last-scan` (defaulting to the last 24 hours on the first run) and advances it only after a successful dream. On quiet days with no dirty memory, old daily logs, or newer `.jsonl` transcripts, it exits with zero tokens.
- **Manual backfill**: pass `--since YYYY-MM-DD` or `--since YYYY-MM-DDTHH:MM:SSZ` alongside `--conversations` to re-scan from a specific UTC timestamp.
- Scanning uses extra tokens and exposes conversations to the dreaming agent. Missing directories are skipped quietly.

## What It Runs, Reads, and Sends

- **Session start hook** (`scripts/session-start.sh`): creates `~/.memory/` if missing, then prints `rules/memory.md` with `PINNED.md` and `INDEX.md` expanded into the session context. Local files only, no network.
- **Dream skill**: edits files inside `~/.memory/` and commits to its local git repo. It never pushes and never edits files outside `~/.memory/`.
- **`dream.sh`** (only when you run or schedule it): snapshots `~/.memory/` in local git, then runs your chosen agent CLI headless with the dream skill. For Claude it passes `--permission-mode bypassPermissions` so the unattended run can edit and commit without prompts, and for Codex `--sandbox workspace-write`. On failure it rolls `~/.memory/` back.
- **Network**: the plugin itself contacts no hosts. Memory content reaches only the model provider of the agent you already use. With `--conversations`, recent transcripts from the directories you name are also sent to the dreaming agent.

## Other Harnesses

Because the plugin is plain Markdown plus two small bash scripts, other harnesses can share `~/.memory/`:

- **Recall and capture**: run `scripts/session-start.sh` in place with `bash` and inject its output at session start and after compaction (it prints `rules/memory.md` with `PINNED.md` and `INDEX.md` expanded).
- **Dreaming**: if a supported agent is already on the machine, let its scheduled dreaming cover the shared store. Otherwise, load `skills/dream/SKILL.md` in your harness and add your CLI to the `--agent` check and `dream()` in `scripts/dream.sh`, then schedule it as above.

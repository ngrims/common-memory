# common-memory

A plain Markdown memory plugin for **Antigravity**, **Claude Code**, **Codex**, and **OpenClaw** backed by a single `~/.memory/` directory.

- **Shared across harnesses**: All four can run dreaming for the same store, including notes from [other harnesses](#other-harnesses).
- **Plain files, no daemon**: Markdown files, two small bash scripts, and local `git`. No service or database; OpenClaw uses a small native adapter.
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

1. Install [common-memory](https://github.com/ngrims/common-memory) as a plugin for Antigravity or Claude Code. For Codex, clone the repo, link `skills/dream` into your skills directory and register a trusted `SessionStart` hook to run `scripts/session-start.sh` from the clone on startup and after compaction. For OpenClaw, use the [native adapter](#openclaw).
2. Allow each agent to read and write `~/.memory/`. Disable any built-in memory that would duplicate it.
3. Pick one signed-in agent for nightly dreaming. Run [`scripts/dream.sh`](scripts/dream.sh) from its installation with `--agent agy`, `--agent claude`, `--agent codex`, or `--agent openclaw`. An empty store initializes without calling the agent. Verify in a fresh session that the pinned notes, index and dream skill are available.
4. Schedule that command nightly with access to the agent's login and executable. If a job already runs `dream.sh`, reuse it for all agents.

## OpenClaw

The native adapter injects the expanded memory rule on every prompt build, including after compaction, and exposes the `dream` skill. It is an opt-in companion plugin: it does not claim OpenClaw's memory slot or replace OpenClaw's built-in workspace memory.

```bash
git clone https://github.com/ngrims/common-memory.git
openclaw plugins install --link ./common-memory --force --no-enable
openclaw config patch --stdin <<'JSON'
{
  plugins: {
    entries: {
      "common-memory": {
        enabled: true,
        config: {
          memoryDir: "/home/you/.memory",
          agents: ["main"]
        }
      }
    }
  }
}
JSON
openclaw plugins inspect common-memory --runtime
```

- `memoryDir` must be absolute. The adapter creates it with mode `700`, tightens it to that mode when needed, and creates `PINNED.md` and `INDEX.md` with mode `600`. Each injected file must remain a one-link regular UTF-8 file of at most 32 KiB; violations fail closed rather than sending unintended content to the model.
- `agents` is an explicit allowlist. Other OpenClaw agents receive no common-memory context.
- OpenClaw classifies every `before_prompt_build` hook as raw conversation access, so installation asks you to approve **Conversation read**. This adapter does not inspect the prompt or messages; it discards the hook event and only appends the rendered memory rule. The manifest still has to declare `contracts.conversationAccess: ["read"]` for OpenClaw to admit the hook. Review and approve that request when prompted. For an unattended install only after reviewing it, add `--accept-capabilities`.
- To evaluate without switching memory systems, point `memoryDir` at a disposable directory and allowlist only a disposable agent. Remove the plugin later with `openclaw plugins uninstall common-memory`; uninstall preserves memory data, so archive or trash the disposable directory separately when finished.
- For nightly dreaming through OpenClaw, run `scripts/dream.sh --agent openclaw`; extra flags are passed to `openclaw agent exec`. If transcript scanning points outside the memory directory, the OpenClaw agent policy must also allow read access to those paths.

## Manual Usage

- Ask the agent to dream in chat. If it cannot commit inside `~/.memory/.git`, run the command from step 3 in a shell.
- Add `--force` to the command to run even on quiet days. Put extra CLI flags last, for example `dream.sh --agent codex --force --model MODEL`.
- Inspect local history with `git -C ~/.memory log -p -n 3`.
- Add `--diagnose` in a private terminal to see what the runner starts or skips. Agent traces can include raw conversations.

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

## Other Harnesses

Because the plugin is plain Markdown plus two small bash scripts, other harnesses can share `~/.memory/`:

- **Recall and capture**: run `scripts/session-start.sh` in place with `bash` and inject its output at session start and after compaction (it prints `rules/memory.md` with `PINNED.md` and `INDEX.md` expanded).
- **Dreaming**: if a supported agent is already on the machine, let its scheduled dreaming cover the shared store. Otherwise, load `skills/dream/SKILL.md` in your harness and add your CLI to the `--agent` check and `dream()` in `scripts/dream.sh`, then schedule it as above.

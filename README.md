# common-memory

A plain Markdown memory plugin for **Antigravity**, **Claude Code**, and **Codex CLI** backed by a single `~/.memory/` directory.

- **Shared across harnesses**: All three can run dreaming for the same store, including notes from [other harnesses](#other-harnesses).
- **Plain files, no daemon**: Markdown files, two small bash scripts, and local `git`. No service, database, or runtime install.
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

### Antigravity and Claude Code

1. **Install the plugin**:
   - Antigravity: `agy plugin install https://github.com/ngrims/common-memory` (inlines `rules/memory.md`).
   - Claude Code: `claude plugin install common-memory --marketplace ngrims/common-memory` (a `SessionStart` hook inlines `rules/memory.md`).
2. **Permissions and settings**:
   - Antigravity: allow reads/writes to `~/.memory/**`, plus `rm`/`git` inside `~/.memory/` for unattended dreaming, unless already running with `allowNonWorkspaceAccess: true` + `toolPermission: "always-proceed"`.
   - Claude Code: unless running with `bypassPermissions`, add `"Read(~/.memory/**)"` and `"Edit(~/.memory/**)"` to `permissions.allow` in `~/.claude/settings.json`. In the same file, setting `"autoMemoryEnabled": false` is recommended so Claude uses `~/.memory/` instead of its own per-project memory.

### Codex CLI

Clone once and link the dream skill for in-chat use. If you already have a clone, substitute its path below. Update with `git pull --ff-only` in the clone.

```bash
git clone https://github.com/ngrims/common-memory ~/src/common-memory
mkdir -p ~/.agents/skills
ln -s ~/src/common-memory/skills/dream ~/.agents/skills/dream
```

Merge these settings into `~/.codex/config.toml` to enable hooks and turn off built-in memory. For live capture in `workspace-write` sessions, add the **absolute path** of `~/.memory` to `sandbox_workspace_write.writable_roots`, preserving existing entries.

```toml
[features]
hooks = true
memories = false

[memories]
generate_memories = false
use_memories = false
```

Merge this [SessionStart hook](https://developers.openai.com/codex/hooks/) into `~/.codex/hooks.json`. Leave the matcher unset so it also runs after compaction.

```json
{
  "hooks": {
    "SessionStart": [{
      "hooks": [{
        "type": "command",
        "command": "bash ~/src/common-memory/scripts/session-start.sh"
      }]
    }]
  }
}
```

Review and trust the hook in the Codex CLI hook menu, then start a fresh session. Verify that Codex sees the pinned notes, index, and dream skill. If you use a custom `CODEX_HOME`, adjust the config, hook, and transcript paths.

### Bootstrap and schedule once per machine

Choose one signed-in agent for the shared store. Use its command below to bootstrap if `~/.memory/.git` is missing. An empty store initializes without calling the agent. Existing notes trigger a dream.

| Agent | Command |
| --- | --- |
| Antigravity | `~/.gemini/config/plugins/common-memory/scripts/dream.sh --agent agy` |
| Claude Code | `~/.claude/plugins/marketplaces/common-memory/scripts/dream.sh --agent claude` |
| Codex | `~/src/common-memory/scripts/dream.sh --agent codex` |

For a local Claude marketplace, use the script in your clone. Schedule the chosen command nightly with a systemd timer, cron, or a macOS LaunchAgent. If a job already runs `dream.sh`, keep it and add any [transcript directories](#transcript-scanning-optional) there. Make sure the job has the agent's login environment and a `PATH` that finds the CLI and any required runtime. Set `AGENT_BIN` to override the CLI path.

## Manual Usage

- Ask the agent to dream in chat. It needs permission to commit inside `~/.memory/.git`. If sandboxed Git writes are blocked, run the shell command above.
- Add `--force` to the command to run even on quiet days. Put extra CLI flags last, for example `dream.sh --agent codex --force --model MODEL`.
- Inspect local history with `git -C ~/.memory log -p -n 3`.

Codex runs [`codex exec --ephemeral`](https://developers.openai.com/codex/noninteractive/) in `~/.memory/` with `workspace-write`. It reads the bundled skill directly and leaves snapshots and commits to the script. It creates no session transcript. For debugging, set `DREAM_CODEX_LOG` to a private file outside the store. The trace can include raw conversations.

## Transcript Scanning (Optional)

By default, `dream.sh` only reads `~/.memory/`. To also scan recent harness transcripts for durable items missed during live capture, pass one or more `--conversations DIR` flags before any extra agent args:

```bash
dream.sh --agent agy \
  --conversations ~/.claude/projects \
  --conversations ~/.gemini/antigravity-cli/brain \
  --conversations ~/.codex/sessions
```

- **Watermark and quiet days**: `dream.sh` records the last scan in `~/.memory/.git/dream-last-scan` (defaulting to the last 24 hours on the first run) and advances it only after a successful dream. On quiet days with no dirty memory, old daily logs, or newer `.jsonl` transcripts, it exits with zero tokens.
- **Manual backfill**: pass `--since YYYY-MM-DD` or `--since YYYY-MM-DDTHH:MM:SSZ` alongside `--conversations` to re-scan from a specific UTC timestamp.
- **Tradeoffs**: transcript scanning uses more tokens and grants the dreaming agent read access to the configured directories (`agy` gets `--add-dir`, `claude` runs with `bypassPermissions`, and Codex reads the paths without adding writable roots). Missing directories are skipped quietly.

## Other Harnesses

Because the plugin is plain Markdown plus two small bash scripts, other harnesses can share `~/.memory/`:

- **Recall and capture**: run `scripts/session-start.sh` in place with `bash` and inject its output at session start and after compaction (it prints `rules/memory.md` with `PINNED.md` and `INDEX.md` expanded).
- **Dreaming**: if a supported agent is already on the machine, let its scheduled dreaming cover the shared store. Otherwise, load `skills/dream/SKILL.md` in your harness and add your CLI to the `--agent` check and `dream()` in `scripts/dream.sh`, then schedule it as above.

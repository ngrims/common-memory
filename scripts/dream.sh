#!/usr/bin/env bash
# Unattended nightly (or manual) dreaming runner for ~/.memory/.
# Self-bootstraps ~/.memory/.git, skips silently on quiet days, snapshots
# before running a headless agent, checks invariants, and rolls back on failure.
#
# Usage: dream.sh --agent agy|claude|codex|openclaw [--force] [--diagnose] [--conversations DIR ...] [--since ISO-UTC] [extra agent args...]
# Env:   AGENT_BIN (absolute path; default: the agent on PATH, else ~/.local/bin/<agent>)

set -euo pipefail

D="$HOME/.memory"
FORCE=0
DIAGNOSE=0
AGENT=
SINCE_ARG=
CONV_DIRS=()
add_conv_dir() {
  local dir="$1"
  if [ -z "$dir" ]; then
    echo "dream.sh: --conversations requires a non-empty directory path" >&2
    exit 2
  fi
  case "$dir" in
    "~") dir="$HOME" ;;
    "~/"*) dir="$HOME/${dir:2}" ;;
  esac
  case "$dir" in
    /*) ;;
    *) dir="$PWD/${dir#./}" ;;
  esac
  CONV_DIRS+=("$dir")
}
iso_to_touch_ts() {
  local ts="$1"
  printf '%s%s%s%s%s.%s' "${ts:0:4}" "${ts:5:2}" "${ts:8:2}" "${ts:11:2}" "${ts:14:2}" "${ts:17:2}"
}
normalize_since() {
  local raw="$1"
  if [[ "$raw" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    printf '%sT00:00:00Z' "$raw"
  elif [[ "$raw" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]; then
    printf '%s' "$raw"
  else
    return 1
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --force) FORCE=1; shift ;;
    --diagnose) DIAGNOSE=1; shift ;;
    --agent) AGENT="${2:-}"; shift $(( $# > 1 ? 2 : 1 )) ;;
    --agent=*) AGENT="${1#*=}"; shift ;;
    --conversations) add_conv_dir "${2:-}"; shift $(( $# > 1 ? 2 : 1 )) ;;
    --conversations=*) add_conv_dir "${1#*=}"; shift ;;
    --since)
      SINCE_ARG="${2:-}"
      [ -n "$SINCE_ARG" ] || { echo "dream.sh: --since requires a timestamp" >&2; exit 2; }
      shift 2
      ;;
    --since=*)
      SINCE_ARG="${1#*=}"
      [ -n "$SINCE_ARG" ] || { echo "dream.sh: --since requires a timestamp" >&2; exit 2; }
      shift
      ;;
    -h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) break ;;
  esac
done
case "$AGENT" in
  agy|claude) ;;
  codex|openclaw) root="$(CDPATH= cd "$(dirname "$0")/.." && pwd)" ;;
  *) echo "dream.sh: --agent agy|claude|codex|openclaw is required, before any agent flags" >&2; exit 2 ;;
esac
SINCE_NORM=
if [ -n "$SINCE_ARG" ]; then
  if [ "${#CONV_DIRS[@]}" -eq 0 ]; then
    echo "dream.sh: --since requires at least one --conversations DIR" >&2
    exit 2
  fi
  if ! SINCE_NORM="$(normalize_since "$SINCE_ARG")"; then
    echo "dream.sh: --since must be YYYY-MM-DD or YYYY-MM-DDTHH:MM:SSZ" >&2
    exit 2
  fi
fi

# Self-bootstrap private local-only git repo in ~/.memory/.
mkdir -p -m 700 "$D"
chmod 700 "$D"
cd "$D"
git_mem() {
  git -C "$D" -c user.name=dream -c user.email=dream@localhost -c core.hooksPath=/dev/null -c commit.gpgsign=false "$@"
}
[ -d "$D/.git" ] || git_mem init -q -b main

diagnose() {
  if [ "$DIAGNOSE" -eq 1 ]; then
    echo "dream.sh: $*" >&2
  fi
}
diagnose "agent=$AGENT store=$D"

# Portable atomic lock inside .git/ (no .gitignore needed; works on Linux & macOS).
LOCK="$D/.git/dream.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  if [ -f "$LOCK/pid" ] && ! kill -0 "$(cat "$LOCK/pid" 2>/dev/null)" 2>/dev/null; then
    rm -rf "$LOCK"
    mkdir "$LOCK" 2>/dev/null || exit 0
  else
    diagnose "skipping: dream lock held"
    exit 0
  fi
fi
printf '%s\n' "$$" > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

[ -f "$D/INDEX.md" ] || : > "$D/INDEX.md"
[ -f "$D/PINNED.md" ] || : > "$D/PINNED.md"

if ! git_mem rev-parse --verify HEAD >/dev/null 2>&1; then
  [ -s "$D/INDEX.md" ] || git_mem add -- INDEX.md
  [ -s "$D/PINNED.md" ] || git_mem add -- PINNED.md
  git_mem commit -q --allow-empty -m "init: ~/.memory"
elif ! git_mem cat-file -e HEAD:PINNED.md 2>/dev/null && [ ! -s "$D/PINNED.md" ]; then
  git_mem add -- PINNED.md
  git_mem commit -q -m "init: PINNED.md" -- PINNED.md
fi

today="$(date +%F)"
has_old_daily() {
  local f base
  shopt -s nullglob
  for f in "$D"/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].md; do
    base="${f##*/}"
    if [[ "${base%.md}" < "$today" ]]; then
      return 0
    fi
  done
  return 1
}
has_dirty() { [ -n "$(git_mem status --porcelain)" ]; }

MARKER="$D/.git/dream-last-scan"
SINCE_ISO=
SINCE_REF=
EXISTING_CONV_DIRS=()
if [ "${#CONV_DIRS[@]}" -gt 0 ]; then
  for dir in "${CONV_DIRS[@]}"; do
    if [ -d "$dir" ]; then
      EXISTING_CONV_DIRS+=("$dir")
    fi
  done
  if [ -n "$SINCE_NORM" ]; then
    SINCE_ISO="$SINCE_NORM"
    SINCE_REF="$LOCK/since.ref"
    if ! TZ=UTC touch -t "$(iso_to_touch_ts "$SINCE_ISO")" "$SINCE_REF" 2>/dev/null; then
      echo "dream.sh: invalid --since timestamp: $SINCE_ARG" >&2
      exit 2
    fi
  elif [ -f "$MARKER" ]; then
    marker_val="$(tr -d '[:space:]' < "$MARKER")"
    if SINCE_ISO="$(normalize_since "$marker_val")"; then
      SINCE_REF="$MARKER"
    else
      SINCE_ISO=
    fi
  fi
  if [ -z "$SINCE_ISO" ]; then
    epoch="$(( $(date +%s) - 86400 ))"
    SINCE_ISO="$(date -u -d "@$epoch" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$epoch" +%Y-%m-%dT%H:%M:%SZ)"
    SINCE_REF="$LOCK/since.ref"
    TZ=UTC touch -t "$(iso_to_touch_ts "$SINCE_ISO")" "$SINCE_REF"
  fi
fi

has_new_conversations() {
  local dir
  [ "${#EXISTING_CONV_DIRS[@]}" -gt 0 ] || return 1
  for dir in "${EXISTING_CONV_DIRS[@]}"; do
    if [ -n "$(find -H "$dir" -type f -name '*.jsonl' ! -path '*/chunks/*' ! -path '*/subagents/*' ! -name '*_full.jsonl' -newer "$SINCE_REF" -print -quit 2>/dev/null)" ]; then
      return 0
    fi
  done
  return 1
}

NEW_CONVS=0
if has_new_conversations; then
  NEW_CONVS=1
fi

# Silent no-op on quiet days (zero tokens, zero cron noise).
if [ "$FORCE" -eq 0 ] && ! has_old_daily && ! has_dirty && [ "$NEW_CONVS" -eq 0 ]; then
  diagnose "skipping: no new memories or transcripts"
  exit 0
fi

BIN="${AGENT_BIN:-$(command -v "$AGENT" 2>/dev/null || echo "$HOME/.local/bin/$AGENT")}"
if [ ! -x "$BIN" ]; then
  echo "dream.sh: $AGENT binary not found: $BIN" >&2
  exit 1
fi

orig_sha="$(git_mem rev-parse --verify HEAD 2>/dev/null || true)"
if has_dirty; then
  git_mem add -A
  git_mem commit -q -m "pre-dream: $(date '+%F %H:%M')"
fi
pre_sha="$(git_mem rev-parse --verify HEAD 2>/dev/null || true)"

scan_start="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
SCAN_CONVS=0
if [ "${#EXISTING_CONV_DIRS[@]}" -gt 0 ] && { [ "$NEW_CONVS" -eq 1 ] || [ "$FORCE" -eq 1 ]; }; then
  SCAN_CONVS=1
fi

task="Consolidate, prune, curate PINNED.md, and rebuild INDEX.md for ~/.memory/ (today is $today)."
if [ "$SCAN_CONVS" -eq 1 ]; then
  conv_list=""
  for dir in "${EXISTING_CONV_DIRS[@]}"; do
    conv_list="${conv_list}"$'\n'"- $dir"
  done
  task="$task Also scan conversation transcripts (read-only) modified since $SINCE_ISO in:$conv_list"
fi
dream() {
  case "$AGENT" in
    agy)
      local agy_dirs=()
      if [ "$SCAN_CONVS" -eq 1 ]; then
        local dir
        for dir in "${EXISTING_CONV_DIRS[@]}"; do
          agy_dirs+=(--add-dir "$dir")
        done
      fi
      "$BIN" --print-timeout 15m --mode auto ${agy_dirs[@]+"${agy_dirs[@]}"} "$@" -p "/dream $task"
      ;;
    claude)
      "$BIN" -p "/common-memory:dream $task" "$@" --no-session-persistence --permission-mode bypassPermissions < /dev/null
      ;;
    codex)
      # --add-dir would grant write access to transcripts. The trace can contain raw conversations.
      (
        [ "$DIAGNOSE" -eq 1 ] || exec 2>/dev/null
        "$BIN" exec --ephemeral --sandbox workspace-write "$@" "$task
Follow $root/skills/dream/SKILL.md using $root/rules/memory.md.
The memory store is $D. The runner handles Git snapshots and commits. Skip Git operations and report the result." < /dev/null
      ) || {
        echo "dream.sh: codex exec failed. For private diagnostics, rerun with --diagnose." >&2
        return 1
      }
      ;;
    openclaw)
      # The isolated exec uses ~/.memory as its workspace; the trace can contain raw conversations.
      (
        [ "$DIAGNOSE" -eq 1 ] || exec 2>/dev/null
        printf '%s\n' "$task
Follow $root/skills/dream/SKILL.md using $root/rules/memory.md.
The memory store is $D. The runner handles Git snapshots and commits. Skip Git operations and report the result." |
          "$BIN" agent exec --cwd "$D" "$@" --message-file -
      ) || {
        echo "dream.sh: openclaw agent exec failed. For private diagnostics, rerun with --diagnose." >&2
        return 1
      }
      ;;
  esac
}
rollback() {
  if [ -n "$pre_sha" ]; then
    git_mem reset -q --hard "$pre_sha"
    git_mem clean -q -fd
    if [ -n "$orig_sha" ] && [ "$orig_sha" != "$pre_sha" ]; then
      git_mem reset -q "$orig_sha"
    fi
  fi
}

# Portable (Bash 3.2+) post-dream invariant checks.
# Hard-fails (triggers rollback) on @[...](...) includes in PINNED.md/INDEX.md;
# warns to stderr on soft cap/layout/index drift to avoid nightly rollback loops.
check_memory() (
  export LC_ALL=C
  shopt -s dotglob nullglob
  hard_fail=0
  nl=$'\n'
  want=""

  for base in PINNED.md INDEX.md; do
    if sed 's/`[^`]*`//g' "$D/$base" | grep -E '@\[[^]]*\]\(' >/dev/null; then
      echo "dream.sh: error: $base contains an @[...](...) include" >&2
      hard_fail=1
    fi
  done

  lines="$(awk 'END { print NR + 0 }' "$D/PINNED.md")"
  bytes="$(wc -c < "$D/PINNED.md" | tr -d '[:space:]')"
  [ "$lines" -le 25 ] || echo "dream.sh: warning: PINNED.md has $lines lines (limit 25)" >&2
  [ "$bytes" -le 2500 ] || echo "dream.sh: warning: PINNED.md has $bytes bytes (limit 2500)" >&2

  bytes="$(wc -c < "$D/INDEX.md" | tr -d '[:space:]')"
  [ "$bytes" -le 4000 ] || echo "dream.sh: warning: INDEX.md has $bytes bytes (limit 4000)" >&2
  max_line="$(awk 'length($0) > m { m = length($0) } END { print m + 0 }' "$D/INDEX.md")"
  [ "$max_line" -le 150 ] || echo "dream.sh: warning: INDEX.md has a $max_line-byte line (limit 150)" >&2

  for f in "$D"/*; do
    base="${f##*/}"
    if [ -d "$f" ]; then
      [ "$base" = ".git" ] || echo "dream.sh: warning: unexpected subdirectory: $base" >&2
      continue
    fi
    case "$base" in
      INDEX.md|PINNED.md) ;;
      [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].md)
        if [[ "${base%.md}" < "$today" ]]; then
          echo "dream.sh: warning: old daily log still present: $base" >&2
        fi
        ;;
      *.md)
        want="${want:+$want$nl}$base"
        lines="$(awk 'END { print NR + 0 }' "$f")"
        [ "$lines" -le 80 ] || echo "dream.sh: warning: $base has $lines lines (limit 80)" >&2
        ;;
    esac
  done

  bad_lines="$(grep -vnE '^(- \[[^]]+\]\([^)]+\))?$' "$D/INDEX.md" || true)"
  [ -z "$bad_lines" ] || printf 'dream.sh: warning: INDEX.md has unexpected line format:\n%s\n' "$bad_lines" >&2

  have="$(sed -n 's/^- \[[^]]\{1,\}\](\([^)]\{1,\}\))$/\1/p' "$D/INDEX.md")"
  if [ "$have" != "$want" ]; then
    echo "dream.sh: warning: INDEX.md links differ from sorted memory files" >&2
    echo "  want: $(printf '%s' "${want:-<none>}" | tr '\n' ' ')" >&2
    echo "  have: $(printf '%s' "${have:-<none>}" | tr '\n' ' ')" >&2
  fi

  return "$hard_fail"
)

diagnose "running $BIN (force=$FORCE scan=$SCAN_CONVS)"
if ! dream "$@"; then
  rollback
  echo "dream.sh: dreaming failed; rolled back to pre-dream state." >&2
  exit 1
fi

[ -f "$D/INDEX.md" ] || : > "$D/INDEX.md"
[ -f "$D/PINNED.md" ] || : > "$D/PINNED.md"
if ! check_memory; then
  rollback
  echo "dream.sh: post-dream check failed; rolled back to pre-dream state." >&2
  exit 1
fi
if has_dirty; then
  git_mem add -A
  git_mem commit -q -m "dream: $today"
fi
if [ "${#EXISTING_CONV_DIRS[@]}" -gt 0 ]; then
  if [ "$SCAN_CONVS" -eq 1 ] || [ ! -f "$MARKER" ]; then
    printf '%s\n' "$scan_start" > "$MARKER"
  else
    touch "$MARKER"
  fi
fi

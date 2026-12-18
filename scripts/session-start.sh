#!/usr/bin/env bash
# Claude Code, Codex, and OpenClaw SessionStart hook: print rules/memory.md with @[..](~/...) includes expanded.
# Runs on every start, resume, clear and compact. Capped below Claude Code's 10,000-char hook limit.

mkdir -p "$HOME/.memory" && chmod 700 "$HOME/.memory"

out="$(awk '
  NR == 1 && /^---$/ { fm = 1; next }
  fm { if (/^---$/) fm = 0; next }
  /^@\[[^]]*\]\(~\/[^)]*\)$/ {
    p = ENVIRON["HOME"] substr($0, index($0, "](~") + 3)
    sub(/\)$/, "", p)
    while ((getline l < p) > 0) print l
    close(p)
    next
  }
  { print }
' "$(dirname "$0")/../rules/memory.md")"

LC_ALL=C
if [ "${#out}" -gt 9000 ]; then
  out="${out:0:9000}"
  printf '%s\n\n(Truncated: read ~/.memory/PINNED.md and ~/.memory/INDEX.md directly.)\n' "${out%$'\n'*}"
else
  printf '%s\n' "$out"
fi

#!/bin/sh
# Installs the statusline scripts and merges settings.json into ~/.claude/settings.json.
# Your existing settings are backed up first and preserved; only the statusLine
# and hooks keys from this repo are merged in.

set -eu

SRC=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
DEST="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$DEST/settings.json"

command -v jq >/dev/null 2>&1 || { echo "error: jq is required" >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "error: curl is required" >&2; exit 1; }

mkdir -p "$DEST"

install -m 0755 "$SRC/fetch-usage.sh" "$DEST/fetch-usage.sh"
install -m 0755 "$SRC/statusline-command.sh" "$DEST/statusline-command.sh"
echo "installed: $DEST/fetch-usage.sh"
echo "installed: $DEST/statusline-command.sh"

if [ -f "$SETTINGS" ]; then
  backup="$SETTINGS.bak"
  cp -p "$SETTINGS" "$backup"
  echo "backed up: $backup"
  # Deep-merge so unrelated keys (theme, permissions, other hooks) survive.
  # Hook arrays from this repo replace same-named hook arrays rather than
  # appending, which keeps re-runs idempotent.
  tmp=$(mktemp "${TMPDIR:-/tmp}/claude-settings.XXXXXX")
  jq -s '.[0] * .[1]' "$SETTINGS" "$SRC/settings.json" > "$tmp"
  mv -f "$tmp" "$SETTINGS"
  echo "merged:    $SETTINGS"
else
  install -m 0644 "$SRC/settings.json" "$SETTINGS"
  echo "created:   $SETTINGS"
fi

echo
echo "Priming the usage cache..."
sh "$DEST/fetch-usage.sh" || true

CACHE="${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}/claude-statusline/usage"
if [ -r "$CACHE" ]; then
  echo "usage cache ready: $CACHE"
else
  echo "no usage data yet (expected if you bill through ANTHROPIC_API_KEY --"
  echo "see the 'API key vs. subscription' section of the README)."
fi

echo
echo "Done. Restart Claude Code to pick up the new statusline."

#!/bin/sh
# Installs the statusline script and merges settings.json into ~/.claude/settings.json.
# Your existing settings are backed up first and preserved; only the statusLine
# key from this repo is merged in.

set -eu

SRC=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
DEST="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$DEST/settings.json"

command -v jq >/dev/null 2>&1 || { echo "error: jq is required" >&2; exit 1; }
command -v awk >/dev/null 2>&1 || { echo "error: awk is required" >&2; exit 1; }

mkdir -p "$DEST"

install -m 0755 "$SRC/statusline-command.sh" "$DEST/statusline-command.sh"
echo "installed: $DEST/statusline-command.sh"

if [ -f "$SETTINGS" ]; then
  backup="$SETTINGS.bak"
  cp -p "$SETTINGS" "$backup"
  echo "backed up: $backup"
  # Deep-merge so unrelated keys (theme, permissions, hooks) survive.
  tmp=$(mktemp "${TMPDIR:-/tmp}/claude-settings.XXXXXX")
  jq -s '.[0] * .[1]' "$SETTINGS" "$SRC/settings.json" > "$tmp"
  mv -f "$tmp" "$SETTINGS"
  echo "merged:    $SETTINGS"
else
  install -m 0644 "$SRC/settings.json" "$SETTINGS"
  echo "created:   $SETTINGS"
fi

# This statusline needs no hooks. A previous claude-watch install leaves hooks
# behind that spawn a background fetch on every tool call; the merge above
# preserves your hooks rather than editing them, so just point them out.
if grep -q 'fetch-usage\.sh' "$SETTINGS" 2>/dev/null; then
  echo
  echo "note: $SETTINGS still has hooks calling fetch-usage.sh."
  echo "      This statusline does not need them. They were left in place --"
  echo "      remove the PreToolUse/Stop entries by hand to stop the background"
  echo "      process on every tool call."
fi

echo
echo "Done. Restart Claude Code to pick up the new statusline."

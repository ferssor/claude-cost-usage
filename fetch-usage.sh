#!/bin/sh
# Fetches Claude Code subscription usage stats into a private cache file.
#
# Cache layout ($CACHE_FILE, one value per line):
#   1: five_hour.utilization  (integer %)
#   2: seven_day.utilization  (integer %)
#   3: five_hour.resets_at    (raw ISO 8601)
#   4: seven_day.resets_at    (raw ISO 8601)
#
# Security notes:
#   - The OAuth token is NEVER written to disk. It is read from its source on
#     each run and lives only in a shell variable for the duration of the call.
#   - The token is passed to curl via stdin (--config -), not argv, so it does
#     not show up in `ps` output for other users on the machine.
#   - The cache lives under $XDG_RUNTIME_DIR (mode 0700, tmpfs, per-user) and
#     the file itself is created with umask 077.
#
# All output is suppressed; meant to be run in the background.

set -u

URL="https://api.anthropic.com/oauth/usage"
USER_AGENT="claude-code/2.1.11"

CACHE_DIR="${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}/claude-statusline"
CACHE_FILE="$CACHE_DIR/usage"
STAMP_FILE="$CACHE_DIR/last-attempt"

# Minimum seconds between network attempts. The hooks fire on every tool call,
# so without this the statusline would hammer the API.
MIN_INTERVAL="${CLAUDE_STATUSLINE_MIN_INTERVAL:-60}"

# Where to look for the OAuth credentials. Overridable for unusual setups.
CREDS_FILE="${CLAUDE_CREDENTIALS_FILE:-$HOME/.claude/.credentials.json}"
SECRET_ATTR="${CLAUDE_SECRET_ATTR:-service}"
SECRET_VALUE="${CLAUDE_SECRET_VALUE:-Claude Code-credentials}"

command -v jq >/dev/null 2>&1 || exit 0
command -v curl >/dev/null 2>&1 || exit 0

mkdir -p "$CACHE_DIR" 2>/dev/null || exit 0
chmod 700 "$CACHE_DIR" 2>/dev/null

now=$(date -u +%s)

# --- throttle on attempts, not on successes, so a failing network or an
# --- expired token cannot turn every tool call into an outbound request ---
if [ -f "$STAMP_FILE" ]; then
  last=$(stat -c %Y "$STAMP_FILE" 2>/dev/null || echo 0)
  [ $(( now - last )) -lt "$MIN_INTERVAL" ] && exit 0
fi
( umask 077; : > "$STAMP_FILE" ) 2>/dev/null

# --- read the OAuth access token from its source (no on-disk token cache) ---
read_token() {
  if [ -r "$CREDS_FILE" ]; then
    tok=$(jq -r '.claudeAiOauth.accessToken // empty' "$CREDS_FILE" 2>/dev/null)
    if [ -n "${tok:-}" ]; then
      printf '%s' "$tok"
      return
    fi
  fi

  # libsecret / gnome-keyring backend, when Claude Code stores creds there.
  if command -v secret-tool >/dev/null 2>&1; then
    json=$(secret-tool lookup "$SECRET_ATTR" "$SECRET_VALUE" 2>/dev/null)
    if [ -n "${json:-}" ]; then
      tok=$(printf '%s' "$json" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
      [ -n "${tok:-}" ] && printf '%s' "$tok"
    fi
  fi
}

# Pass the bearer token through stdin instead of argv so it stays out of `ps`.
fetch_usage() {
  printf 'header = "authorization: Bearer %s"\n' "$1" | curl -s -m 3 --config - \
    -H 'accept: application/json' \
    -H 'anthropic-beta: oauth-2025-04-20' \
    -H "user-agent: $USER_AGENT" \
    "$URL" 2>/dev/null
}

token=$(read_token)

# No OAuth credentials: nothing to report. This is the normal case when billing
# goes through ANTHROPIC_API_KEY, which has no 5h/7d subscription windows. The
# API key is deliberately not used here -- /oauth/usage would only reject it.
[ -n "${token:-}" ] || exit 0

usage_json=$(fetch_usage "$token")
token=""

[ -n "${usage_json:-}" ] || exit 0

five_h_raw=$(printf '%s' "$usage_json" | jq -r '.five_hour.utilization // empty' 2>/dev/null)
seven_d_raw=$(printf '%s' "$usage_json" | jq -r '.seven_day.utilization // empty' 2>/dev/null)
five_h_reset=$(printf '%s' "$usage_json" | jq -r '.five_hour.resets_at // ""' 2>/dev/null)
seven_d_reset=$(printf '%s' "$usage_json" | jq -r '.seven_day.resets_at // ""' 2>/dev/null)

# On any error response (expired token, rate limit, outage) the fields are
# missing -- keep the previous cache rather than blanking the statusline.
[ -n "${five_h_raw:-}" ] || exit 0
[ -n "${seven_d_raw:-}" ] || exit 0

five_h=$(printf '%.0f' "$five_h_raw")
seven_d=$(printf '%.0f' "$seven_d_raw")

# Write atomically so the statusline never reads a half-written cache.
(
  umask 077
  printf '%s\n%s\n%s\n%s\n' "$five_h" "$seven_d" "$five_h_reset" "$seven_d_reset" \
    > "$CACHE_FILE.tmp"
) 2>/dev/null && mv -f "$CACHE_FILE.tmp" "$CACHE_FILE" 2>/dev/null

exit 0

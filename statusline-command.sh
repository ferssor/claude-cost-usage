#!/bin/sh
# Renders the Claude Code statusline from the JSON piped in on stdin.
#
#   line 1: model (effort) | folder - branch
#   line 2: 5h % (reset) - 7d % (reset) | ctx % (used/total)
#
# Reads only the usage cache written by fetch-usage.sh. Never touches
# credentials of any kind.

set -u

input=$(cat)

CACHE_DIR="${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}/claude-statusline"
CACHE_FILE="$CACHE_DIR/usage"
FETCH_SCRIPT="${CLAUDE_STATUSLINE_FETCH:-$HOME/.claude/fetch-usage.sh}"

if ! command -v jq >/dev/null 2>&1; then
  printf 'statusline: jq not found\n'
  exit 0
fi

jqr() { printf '%s' "$input" | jq -r "$1" 2>/dev/null; }

# --- model + reasoning effort ---
# models with "1M context" -> "(1M - <effort>)", others -> "<model> (<effort>)"
model=$(jqr '.model.display_name // ""')
effort=$(jqr '.effort.level // ""')
if [ -n "$effort" ]; then
  case "$model" in
    *"1M context"*) model=$(printf '%s' "$model" | sed "s/1M context/1M - ${effort}/") ;;
    *)              model="${model} (${effort})" ;;
  esac
fi

# --- folder ---
dir=$(jqr '.workspace.current_dir // .cwd // ""')
dir_name=""
[ -n "$dir" ] && dir_name=$(basename "$dir")

# --- git branch ---
branch=""
if [ -n "$dir" ] && command -v git >/dev/null 2>&1; then
  if git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
    branch=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null \
      || git -C "$dir" rev-parse --short HEAD 2>/dev/null)
  fi
fi

# --- usage stats (5h / 7d) from cache ---
five_h=""; seven_d=""; five_h_reset=""; seven_d_reset=""
if [ -r "$CACHE_FILE" ]; then
  five_h=$(sed -n '1p' "$CACHE_FILE" 2>/dev/null)
  seven_d=$(sed -n '2p' "$CACHE_FILE" 2>/dev/null)
  five_h_reset=$(sed -n '3p' "$CACHE_FILE" 2>/dev/null)
  seven_d_reset=$(sed -n '4p' "$CACHE_FILE" 2>/dev/null)
elif [ -r "$FETCH_SCRIPT" ]; then
  # First run: populate the cache without blocking the statusline. fetch-usage.sh
  # throttles itself, so this cannot turn into a request storm.
  sh "$FETCH_SCRIPT" >/dev/null 2>&1 &
fi

# --- human-readable time until an ISO 8601 reset timestamp ---
# GNU date parses fractional seconds and offsets directly.
compute_delta() {
  reset_epoch=$(date -u -d "$1" +%s 2>/dev/null) || return
  [ -n "${reset_epoch:-}" ] || return
  now_epoch=$(date -u +%s)
  diff=$(( reset_epoch - now_epoch ))
  if [ "$diff" -le 0 ]; then printf 'now'; return; fi
  days=$(( diff / 86400 ))
  hours=$(( (diff % 86400) / 3600 ))
  minutes=$(( (diff % 3600) / 60 ))
  if   [ "$days"  -gt 0 ]; then printf '%dd %dh' "$days" "$hours"
  elif [ "$hours" -gt 0 ]; then printf '%dh %dm' "$hours" "$minutes"
  else                          printf '%dm' "$minutes"
  fi
}

# --- context window ---
ctx_str=""; ctx_tokens_str=""
used=$(jqr '.context_window.used_percentage // empty')
if [ -n "$used" ]; then
  ctx_str="$(printf '%.0f' "$used")%"
  ctx_used=$(jqr '[.context_window.current_usage | .cache_read_input_tokens, .cache_creation_input_tokens, .input_tokens, .output_tokens] | map(. // 0) | add')
  ctx_total=$(jqr '.context_window.context_window_size // empty')
  if [ -n "$ctx_used" ] && [ -n "$ctx_total" ] && [ "$ctx_total" -gt 0 ] 2>/dev/null; then
    ctx_tokens_str="$(( ctx_used / 1000 ))k/$(( ctx_total / 1000 ))k"
  fi
fi

# --- assemble output ---
SEP="\033[90m • \033[0m"
DIM_GREY="\033[38;2;156;162;175m"
RESET="\033[0m"

# line 1: model | folder • branch
[ -n "$model" ] && printf "\033[38;5;208m\033[1m%s\033[22m%b" "$model" "$RESET"
if [ -n "$dir_name" ]; then
  [ -n "$model" ] && printf "\033[90m | %b" "$RESET"
  printf "\033[1m\033[38;2;76;208;222m%s\033[22m%b" "$dir_name" "$RESET"
fi
if [ -n "$branch" ]; then
  printf '%b' "$SEP"
  printf "\033[1m\033[38;2;192;103;222m%s\033[22m%b" "$branch" "$RESET"
fi

# line 2: usage | ctx
printf '\n'
if [ -n "$five_h" ]; then
  printf '%b5h %s%%%b' "$DIM_GREY" "$five_h" "$RESET"
  if [ -n "$five_h_reset" ]; then
    delta=$(compute_delta "$five_h_reset")
    [ -n "$delta" ] && printf ' \033[2m%b(%s)%b' "$DIM_GREY" "$delta" "$RESET"
  fi
fi
if [ -n "$seven_d" ]; then
  [ -n "$five_h" ] && printf '%b' "$SEP"
  printf '%b7d %s%%%b' "$DIM_GREY" "$seven_d" "$RESET"
  if [ -n "$seven_d_reset" ]; then
    delta=$(compute_delta "$seven_d_reset")
    [ -n "$delta" ] && printf ' \033[2m%b(%s)%b' "$DIM_GREY" "$delta" "$RESET"
  fi
fi
if [ -n "$ctx_str" ]; then
  # Only prefix the separator when there is usage data to separate from.
  { [ -n "$five_h" ] || [ -n "$seven_d" ]; } && printf "\033[90m | %b" "$RESET"
  printf '%bctx %s%b' "$DIM_GREY" "$ctx_str" "$RESET"
  [ -n "$ctx_tokens_str" ] && printf ' \033[2m%b(%s)%b' "$DIM_GREY" "$ctx_tokens_str" "$RESET"
fi

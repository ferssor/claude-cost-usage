#!/bin/sh
# Renders the Claude Code statusline from the JSON piped in on stdin.
#
#   line 1: model (effort) | folder - branch
#   line 2: $cost | ctx % (used/total)
#
# Everything shown comes from stdin. This script reads no credentials, makes no
# network calls, and writes nothing to disk.

set -u

input=$(cat)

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

# --- session cost ---
# .cost.total_cost_usd is the running total for the current session. Sub-dollar
# amounts get an extra digit so the figure still moves early in a session.
cost_str=""
cost=$(jqr '.cost.total_cost_usd // empty')
if [ -n "$cost" ]; then
  cost_str=$(awk -v c="$cost" 'BEGIN {
    if (c >= 100)    printf "$%.0f", c
    else if (c >= 1) printf "$%.2f", c
    else             printf "$%.3f", c
  }' 2>/dev/null)
fi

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
PIPE="\033[90m | \033[0m"
DIM_GREY="\033[38;2;156;162;175m"
RESET="\033[0m"

# line 1: model | folder • branch
[ -n "$model" ] && printf "\033[38;5;208m\033[1m%s\033[22m%b" "$model" "$RESET"
if [ -n "$dir_name" ]; then
  [ -n "$model" ] && printf '%b' "$PIPE"
  printf "\033[1m\033[38;2;76;208;222m%s\033[22m%b" "$dir_name" "$RESET"
fi
if [ -n "$branch" ]; then
  printf '%b' "$SEP"
  printf "\033[1m\033[38;2;192;103;222m%s\033[22m%b" "$branch" "$RESET"
fi

# line 2: $cost | ctx
printf '\n'
[ -n "$cost_str" ] && printf '%b%s%b' "$DIM_GREY" "$cost_str" "$RESET"
if [ -n "$ctx_str" ]; then
  # Only prefix the separator when there is a cost figure to separate from.
  [ -n "$cost_str" ] && printf '%b' "$PIPE"
  printf '%bctx %s%b' "$DIM_GREY" "$ctx_str" "$RESET"
  [ -n "$ctx_tokens_str" ] && printf ' \033[2m%b(%s)%b' "$DIM_GREY" "$ctx_tokens_str" "$RESET"
fi

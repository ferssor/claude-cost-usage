# claude-clean-statusline

A two-line Claude Code statusline for **Linux**, showing model, folder, git branch,
subscription usage (5h / 7d windows) and context-window consumption.

```
Opus 5 (1M - medium) | claude-clean-statusline • main
5h 12% (3h 41m) • 7d 48% (4d 6h) | ctx 31% (62k/200k)
```

This is a Linux port of the macOS-only [`xleddyl/claude-watch`](https://github.com/xleddyl/claude-watch),
rewritten to remove its plaintext token cache. See [Differences](#differences-from-claude-watch).

## Install

```sh
git clone <this-repo> && cd claude-clean-statusline
sh install.sh
```

`install.sh` copies both scripts to `~/.claude/`, backs up your existing
`~/.claude/settings.json` to `settings.json.bak`, and deep-merges only the
`statusLine` and `hooks` keys so the rest of your config is untouched. Restart
Claude Code afterwards.

To do it by hand instead: copy `fetch-usage.sh` and `statusline-command.sh` into
`~/.claude/`, `chmod +x` them, and merge the `statusLine` and `hooks` blocks from
`settings.json` into `~/.claude/settings.json`.

### Dependencies

- `jq`, `curl`, GNU `coreutils` (`date -d`, `stat -c`) — standard on any glibc distro
- `git` (optional, for the branch display)

## How it works

| File | Role |
|---|---|
| `statusline-command.sh` | Reads the JSON Claude Code pipes on stdin and renders the two lines. Reads the usage cache. **Never touches credentials.** |
| `fetch-usage.sh` | Reads the OAuth token from its source, calls `https://api.anthropic.com/oauth/usage`, writes four integers/timestamps to a private cache. Nothing else, no other network destination. |
| `settings.json` | Registers the statusline and runs `fetch-usage.sh` in the background on the `PreToolUse` and `Stop` hooks. |

The cache lives at `$XDG_RUNTIME_DIR/claude-statusline/usage` (falling back to
`$XDG_CACHE_HOME`, then `~/.cache`), and holds only the two utilization
percentages and their two reset timestamps.

## Security design

The whole point of this fork. `fetch-usage.sh` handles your OAuth token, so:

- **The token is never written to disk.** It is read from its source on each run
  and exists only as a shell variable for the duration of one HTTP call. There is
  no token cache to leak, expire stale, or leave behind on logout.
- **The token is never passed in `argv`.** It goes to `curl` through stdin via
  `--config -`, so it does not appear in `ps` output — where any other local user
  could read it.
- **The cache directory is `0700` and files are created with `umask 077`.** It
  defaults to `$XDG_RUNTIME_DIR`, which is per-user tmpfs cleared at logout —
  not a world-readable path under `/tmp`.
- **Exactly one network destination: `api.anthropic.com`.** No telemetry, no
  analytics, no third party. Grep the scripts; there is nothing else.
- **Network attempts are throttled** to one per 60s (`CLAUDE_STATUSLINE_MIN_INTERVAL`).
  The hooks fire on every single tool call; without the throttle that is one
  outbound request per tool use.
- **The cache is written atomically** (`.tmp` + `mv`), so the statusline can never
  render a half-written file, and a failed fetch leaves the last good values in place.

## API key vs. subscription

The `/oauth/usage` endpoint reports **subscription** limits and only accepts an
OAuth token. If you bill through `ANTHROPIC_API_KEY`, there are no 5h/7d windows
to report — so the second line simply shows `ctx …` and omits the usage figures.
`ANTHROPIC_API_KEY` is deliberately never sent to this endpoint: it would only be
rejected, and there is no reason to put your API key on the wire for a status
display.

`fetch-usage.sh` looks for OAuth credentials in this order:

1. `~/.claude/.credentials.json` — override with `CLAUDE_CREDENTIALS_FILE`
2. `secret-tool lookup service "Claude Code-credentials"` — for libsecret /
   gnome-keyring setups; override the attribute with `CLAUDE_SECRET_ATTR` /
   `CLAUDE_SECRET_VALUE`

If neither yields a token it exits silently — no errors, no partial statusline.

## Differences from `claude-watch`

| | `claude-watch` | this repo |
|---|---|---|
| Platform | macOS (`security`, `stat -f`, `date -j`) | Linux (credentials file / libsecret, `stat -c`, `date -d`) |
| Token on disk | plaintext in `/tmp/.claude_token_cache`, 15 min, default umask | never written to disk |
| Token in `ps` | yes, via `curl -H` argv | no, passed via stdin |
| Cache location | `/tmp`, default permissions | `$XDG_RUNTIME_DIR`, `0700` + `umask 077` |
| Request rate | one per tool call | throttled to one per 60s |
| Cache writes | direct redirect | atomic `.tmp` + `mv` |
| Install | manual copy + hand-merge JSON | `install.sh` with backup and deep merge |

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `CLAUDE_STATUSLINE_MIN_INTERVAL` | `60` | Seconds between usage fetch attempts |
| `CLAUDE_CREDENTIALS_FILE` | `~/.claude/.credentials.json` | OAuth credentials path |
| `CLAUDE_SECRET_ATTR` / `CLAUDE_SECRET_VALUE` | `service` / `Claude Code-credentials` | `secret-tool` lookup attributes |
| `CLAUDE_STATUSLINE_FETCH` | `~/.claude/fetch-usage.sh` | Fetch script path, for the first-run trigger |
| `XDG_RUNTIME_DIR` | set by systemd | Cache parent directory |

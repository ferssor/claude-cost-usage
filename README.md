# claude-cost-usage

A two-line Claude Code statusline for **Linux**, showing model, reasoning effort,
folder, git branch, **session cost** and context-window consumption.

```
Opus 5 (1M - medium) | claude-cost-usage • main
$0.412 | ctx 31% (265k/1000k)
```

It reads nothing but the JSON Claude Code pipes to it: **no credentials, no
network calls, no files written.** See [Security design](#security-design).

Started as a Linux port of the macOS-only [`xleddyl/claude-watch`](https://github.com/xleddyl/claude-watch)
and diverged from it. See [Differences](#differences-from-claude-watch).

## Install

```sh
git clone <this-repo> && cd claude-cost-usage
sh install.sh
```

`install.sh` copies the script to `~/.claude/`, backs up your existing
`~/.claude/settings.json` to `settings.json.bak`, and deep-merges only the
`statusLine` key so the rest of your config is untouched. Restart Claude Code
afterwards.

To do it by hand instead: copy `statusline-command.sh` into `~/.claude/`,
`chmod +x` it, and merge the `statusLine` block from `settings.json` into
`~/.claude/settings.json`.

### Dependencies

- `jq`, `awk`, GNU `coreutils`
- `git` (optional, for the branch display)

No `curl`. Nothing to fetch.

## What it shows

| Field        | Source                   | Notes                                                                |
| ------------ | ------------------------ | -------------------------------------------------------------------- |
| model        | `.model.display_name`    | —                                                                    |
| effort       | `.effort.level`          | `1M context` is rewritten to `1M - <effort>` to keep the line short  |
| folder       | `.workspace.current_dir` | basename only                                                        |
| branch       | `git symbolic-ref`       | falls back to a short SHA on a detached HEAD; omitted outside a repo |
| session cost | `.cost.total_cost_usd`   | running USD total for the current session                            |
| context      | `.context_window`        | percentage plus `used/total` in thousands of tokens                  |

Cost precision scales with the amount: `$0.412` under a dollar, `$4.12` under a
hundred, `$412` above. Each field is omitted cleanly (with its separator) when
Claude Code does not supply it, so the line never renders a stray `|` or `$`.

## Security design

The original design fetched subscription usage windows from
`api.anthropic.com/oauth/usage`, which meant handling your OAuth token on every
tool call. Reporting **session cost** instead removes that whole class of risk
rather than mitigating it:

- **No credentials are read.** No OAuth token, no `~/.claude/.credentials.json`,
  no keyring lookup, no `ANTHROPIC_API_KEY`. The cost figure already arrives on
  stdin.
- **No network calls.** Zero outbound requests, so no destination to audit, no
  token on the wire, no bearer header to leak through `ps`.
- **Nothing is written to disk.** No cache files, no permissions to get wrong, no
  secrets left behind at logout.
- **No hooks.** The statusline is not wired into `PreToolUse`/`Stop`, so it
  cannot fire background processes or slow down tool execution.

The script is ~100 lines of POSIX `sh` that reads stdin and prints two lines.
That is the entire attack surface.

## Differences from `claude-watch`

|               | `claude-watch`                                                 | this repo                               |
| ------------- | -------------------------------------------------------------- | --------------------------------------- |
| Platform      | macOS (`security`, `stat -f`, `date -j`)                       | Linux                                   |
| Usage metric  | 5h / 7d subscription windows                                   | session cost in USD                     |
| Credentials   | reads OAuth token from the keychain                            | none read                               |
| Token on disk | plaintext in `/tmp/.claude_token_cache`, 15 min, default umask | no token handled at all                 |
| Token in `ps` | yes, via `curl -H` argv                                        | n/a                                     |
| Network       | one request per tool call to `/oauth/usage`                    | none                                    |
| Cache files   | `/tmp`, default permissions                                    | none                                    |
| Hooks         | `PreToolUse` + `Stop` background fetches                       | none                                    |
| Install       | manual copy + hand-merge JSON                                  | `install.sh` with backup and deep merge |

## API key vs. subscription

Session cost works in both billing modes, which is a second reason to prefer it:
`/oauth/usage` reports subscription windows and rejects an API key, so on an
`ANTHROPIC_API_KEY` setup the old 5h/7d display had nothing to show.
`.cost.total_cost_usd` is always populated.

If you specifically want subscription-window percentages back, that requires the
OAuth token and the network call this repo deliberately dropped — see the
`claude-watch` upstream, or the `fetch-usage.sh` removed in commit history.

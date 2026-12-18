# Agents

A macOS menu bar app that shows how much of your Claude Code and Codex plans you have used, account by account.

<img src="docs/screenshot.png" alt="The Agents panel: three Claude accounts and Codex with session and weekly usage bars" width="304">

- **Session and weekly bars** per account, with the time left until each window resets. A bar turns red at 90 %. The thin mark on a weekly bar is where an even pace through the week would be.
- **Tokens today** across all accounts, counted from the transcripts on disk (cached input included).
- **ⓘ** when an account's numbers are old; hover it for the reason.
- **`>_`** opens that account in Terminal. **★** marks your main account; hover another one to move it.
- **Make something cool** starts Claude on the main account with a prompt for a theme, a plugin, an app or a game.
- **+** adds a Claude account; the document button has refresh, open at login and quit.

It starts at login (a LaunchAgent, `~/Library/LaunchAgents/dev.agents-bar.plist`), which you can switch off in its menu.

## Install

Needs macOS 14 or later and the Xcode command line tools.

```sh
git clone https://github.com/etoundi2nd/agents-bar.git
cd agents-bar
./build.sh
```

`build.sh` compiles the app, signs it ad hoc, copies it to `~/Applications/Agents.app` and opens it.

## Where the numbers come from

Everything is read from local files; the app makes no network calls.

**Claude accounts** are config folders, one per login: `~/.claude` and `~/.claude-<name>` (used with `CLAUDE_CONFIG_DIR`). If `~/.claude-shared/profiles` exists, its first column sets the list and the order; otherwise every such folder with a `usage.json` is shown. Accounts with the same email appear once. The plan (Max 5x, Team…) comes from the folder's `.claude.json`.

Claude Code does not keep usage limits on disk, so a [status line](https://docs.claude.com/en/docs/claude-code/statusline) has to write them. Add this to your status line script; Claude Code passes `rate_limits` to it on stdin:

```sh
input=$(cat)
if echo "$input" | jq -e '.rate_limits.five_hour' >/dev/null 2>&1; then
    usage_file="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/usage.json"
    echo "$input" | jq -c '{at: (now | floor), rate_limits}' > "$usage_file.$$" && mv "$usage_file.$$" "$usage_file"
fi
```

The numbers are as fresh as the last session of that account.

**Codex** shows up when `~/.codex/sessions` exists: the latest `rate_limits` of the newest session file.

**Terminal**: `>_` runs `claude-as <name>` for `~/.claude-<name>` and `claude` for `~/.claude`. `claude-as` is a shell function you define in `~/.zshrc`, for example:

```sh
claude-as() { local name=$1; shift; CLAUDE_CONFIG_DIR="$HOME/.claude-$name" command claude "$@"; }
```

## Code

| File                 | What                                                               |
| -------------------- | ------------------------------------------------------------------ |
| `Sources/Data.swift` | Reading accounts, usage windows, Codex limits, tokens of the day   |
| `Sources/Views.swift`| The panel in SwiftUI, colours, drawn icons                         |
| `Sources/App.swift`  | Menu bar item, panel window, Terminal, open at login, demo data    |

`Agents --snapshot out.png --demo` renders the panel with made-up accounts, as in the picture above.

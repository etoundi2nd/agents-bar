# Agents

A macOS menu bar app that shows how much of your Claude Code and Codex plans you have used, account by account.

<p>
  <img src="docs/screenshot-light.png" alt="The Agents panel in light mode: three Claude accounts and Codex with session and weekly usage bars, and an inactive account" width="340">
  <img src="docs/screenshot.png" alt="The same panel in dark mode" width="340">
</p>

- **Session and weekly bars** per account, with the percentage used and the time left until each window resets. Bars turn orange at 75 % and red at 90 %. The thin mark on a weekly bar is where an even pace through the week would be.
- **Tokens today** across all accounts, counted from the transcripts on disk (cached input included).
- **ⓘ** when an account's numbers are old; hover it for the reason.
- **Terminal button** opens that account in the app you choose under ⚙ → Open sessions in: Herdr, Terminal, iTerm or Ghostty, whichever are installed (Herdr by default).
- **★** marks your main account. Hover a card to make another one main, or to mark it inactive; right-click a card for the same.
- **Inactive accounts** go into a section you can fold away: the ones you mark inactive, and any not used for two weeks. An account comes back by itself as soon as it is used again.
- **+** adds a Claude account. **⚙** has the terminal choice, refresh, open at login and quit.

The panel follows the system: light or dark mode, your accent colour, the translucent popover background.

It starts at login (a LaunchAgent, `~/Library/LaunchAgents/dev.agents-bar.plist`), which you can switch off in its menu.

## Supported providers

- **Claude Code** — supported
- **Codex** — supported
- **Gemini** — not currently supported

Gemini accounts and usage data do not have an integration in the current source code.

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

**Opening an account** runs `claude-as <name>` for `~/.claude-<name>` and `claude` for `~/.claude`, in an interactive zsh. In Herdr it becomes a new tab in the space of your home folder (made if missing, named Agents), through Herdr.app's core (`~/.local/bin/herdr-core`); if that fails it opens Terminal instead. `claude-as` is a shell function you define in `~/.zshrc`, for example:

```sh
claude-as() { local name=$1; shift; CLAUDE_CONFIG_DIR="$HOME/.claude-$name" command claude "$@"; }
```

## Code

| File                 | What                                                               |
| -------------------- | ------------------------------------------------------------------ |
| `Sources/Data.swift` | Reading accounts, usage windows, Codex limits, tokens of the day   |
| `Sources/Views.swift`| The panel in SwiftUI, colours, drawn icons                         |
| `Sources/Launcher.swift` | Opening an account in Herdr, Terminal, iTerm or Ghostty        |
| `Sources/App.swift`  | Menu bar item, panel window, Terminal, open at login, demo data    |

`Agents --snapshot out.png --demo [--dark]` renders the panel with made-up accounts, as in the pictures above.

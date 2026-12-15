# taskpanel

A floating, colour-coded to-do panel for macOS that you manage by talking to [Claude Code](https://claude.com/claude-code).

It's meant for the commitments that never make it into Jira: the thing you volunteered for in a meeting, the release automation you said you'd look at, the dev-experience fix you keep meaning to do. Tell Claude "add this to my list" from any project, and the task appears in a small always-on-top panel, coloured by how urgent it is.

![TaskPanel](docs/screenshot.png)

## What you get

- **Floating panel.** It stays above other windows on every Space, can be dragged anywhere, and collapses to a single line of counts. Click the circle on a task to mark it done.
- **Colour-coded urgency.** Each task's colour is whichever is more urgent, its priority or its deadline:

  | Colour | Priority | Deadline |
  |--------|----------|----------|
  | 🔴 red    | —      | overdue, today or tomorrow |
  | 🟠 orange | high   | within 3 days |
  | 🟡 yellow | medium | within 7 days |
  | 🟢 green  | low    | further out |

- **Claude Code skill.** Say "add this to my list", "what's pending?", "mark #3 done" or "push the QA one to Friday" in any directory. Claude writes a clear title, tags the repo you're in, and fills in notes (who asked, links, files, first step) from the conversation. Right-click a task and choose **Copy as Claude prompt** to start a session on it.
- **`todo` command.** It's the same list from the terminal, for when you'd rather type.
- **Lightweight.** A native Swift app with no dependencies, one Python script, and one JSON file. It's idle except for a cheap file check every 1.5 seconds.

## Install

Requires macOS 13 or newer and Apple's Command Line Tools (`xcode-select --install` if you don't have them).

```bash
git clone https://github.com/humshubham/taskpanel.git
cd taskpanel
./install.sh
```

The installer builds the panel on your machine, so there's no unsigned download for macOS to block. It installs:

| What | Where |
|------|-------|
| Panel app | `~/Applications/TaskPanel.app` (also findable in Spotlight) |
| `todo` CLI | `~/.local/bin/todo` |
| Claude Code skill | `~/.claude/skills/todo/` (skipped if Claude Code isn't installed) |
| Start at login | `~/Library/LaunchAgents/local.taskpanel.plist` |
| Your tasks | `~/.tasks/tasks.json` |

Options: `--no-login` skips starting at login, and `--no-skill` skips the Claude skill. `BIN_DIR` and `APP_DIR` override the install locations.

**Upgrading:** run `git pull && ./install.sh`. Your tasks are kept.

**Stopping Claude from asking permission every time.** Add this to `~/.claude/settings.json`:

```json
"permissions": { "allow": ["Bash(todo:*)"] }
```

## Using the CLI

```bash
todo add "Automate release tagging" -p high -d fri -c release -n "Agreed in standup; start with the deploy script"
todo                     # list pending, most urgent first
todo list --all          # include done
todo show 3              # full details
todo done 3 5
todo undo 3
todo edit 3 -d +2w -a "Blocked on infra until the 20th"
todo rm 3
todo panel               # reopen the panel if you closed it
todo panel --quit
```

Due dates accept `YYYY-MM-DD`, `today`, `tomorrow`, a weekday (`fri` means the next Friday), `+3d` or `+2w`. Priority is `high`, `med` (the default) or `low`.

## Uninstall

```bash
./uninstall.sh           # keeps your tasks in ~/.tasks
./uninstall.sh --purge   # deletes them too
```

## Troubleshooting

- **The build fails with a message about the Xcode license.** Either accept it with `sudo xcodebuild -license`, or switch to the Command Line Tools with `sudo xcode-select -s /Library/Developer/CommandLineTools`.
- **`todo: command not found`.** `~/.local/bin` isn't on your PATH. Add `export PATH="$HOME/.local/bin:$PATH"` to `~/.zshrc`.
- **The panel is gone.** Run `todo panel`. If it's running but off-screen (say, after unplugging a monitor), run `defaults delete local.taskpanel panelTopLeft && todo panel --quit && todo panel`.

## Development

```bash
python3 -m unittest discover -s tests   # CLI tests
./install.sh --no-login                 # rebuild and run the panel
TP_DEBUG=1 ~/Applications/TaskPanel.app/Contents/MacOS/TaskPanel   # log sizing
TASKS_HOME=/tmp/demo todo add "try me"  # use a scratch task file
```

The panel's urgency rules in `panel/TaskPanel.swift` mirror `urgency()` in `cli/todo.py`. Change both together.

## License

MIT

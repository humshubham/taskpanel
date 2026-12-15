#!/bin/sh
# Installs (or upgrades) taskpanel for the current user. Safe to re-run.
#
#   ./install.sh               everything: panel, `todo` CLI, Claude skill, start at login
#   ./install.sh --no-login    don't start the panel at login
#   ./install.sh --no-skill    don't install the Claude Code skill
#
# Overridable: BIN_DIR (default ~/.local/bin), APP_DIR (default ~/Applications)
set -eu

REPO="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
APP_DIR="${APP_DIR:-$HOME/Applications}"
APP="$APP_DIR/TaskPanel.app"
SKILL_DIR="$HOME/.claude/skills/todo"
AGENT_LABEL="local.taskpanel"
AGENT="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
BUILD="$REPO/build"

login=1
skill=1
for arg in "$@"; do
  case "$arg" in
    --no-login) login=0 ;;
    --no-skill) skill=0 ;;
    -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || die "taskpanel is macOS-only."
major="$(sw_vers -productVersion | cut -d. -f1)"
[ "$major" -ge 13 ] || die "macOS 13 (Ventura) or newer is required."

if ! xcrun --find swiftc >/dev/null 2>&1; then
  die "Apple's Command Line Tools are needed to build the panel. Run: xcode-select --install   then re-run ./install.sh"
fi
command -v python3 >/dev/null 2>&1 || die "python3 not found (it ships with the Command Line Tools)."

# ---------------------------------------------------------------- build
say "Building TaskPanel.app"
rm -rf "$BUILD"
mkdir -p "$BUILD/TaskPanel.app/Contents/MacOS"
if ! xcrun swiftc -O -swift-version 5 -o "$BUILD/TaskPanel.app/Contents/MacOS/TaskPanel" "$REPO/panel/TaskPanel.swift"; then
  die "build failed. If the error mentions the Xcode license, run 'sudo xcodebuild -license' or 'sudo xcode-select -s /Library/Developer/CommandLineTools'."
fi
cp "$REPO/panel/Info.plist" "$BUILD/TaskPanel.app/Contents/Info.plist"
codesign --force --sign - "$BUILD/TaskPanel.app" >/dev/null 2>&1 || warn "ad-hoc codesign failed; the app should still run."

# ---------------------------------------------------------------- stop old copy
launchctl bootout "gui/$(id -u)/$AGENT_LABEL" 2>/dev/null || true
pkill -x TaskPanel 2>/dev/null || true

# ---------------------------------------------------------------- install
say "Installing app to $APP"
mkdir -p "$APP_DIR"
rm -rf "$APP"
cp -R "$BUILD/TaskPanel.app" "$APP"
rm -rf "$BUILD"  # otherwise Spotlight lists a second TaskPanel

say "Installing todo CLI to $BIN_DIR/todo"
mkdir -p "$BIN_DIR"
existing="$(command -v todo 2>/dev/null || true)"
if [ -n "$existing" ] && [ "$existing" != "$BIN_DIR/todo" ] && ! grep -q taskpanel-cli "$existing" 2>/dev/null; then
  warn "another 'todo' is on your PATH at $existing; whichever comes first in PATH wins."
fi
rm -f "$BIN_DIR/todo"
install -m 755 "$REPO/cli/todo.py" "$BIN_DIR/todo"
mkdir -p "$HOME/.tasks"

if [ "$skill" = 1 ]; then
  if [ -d "$HOME/.claude" ] || command -v claude >/dev/null 2>&1; then
    say "Installing Claude Code skill to $SKILL_DIR"
    mkdir -p "$SKILL_DIR"
    cp "$REPO/skill/todo/SKILL.md" "$SKILL_DIR/SKILL.md"
  else
    say "Claude Code not found; skipping the skill (re-run install.sh after installing Claude Code)"
  fi
fi

if [ "$login" = 1 ]; then
  say "Starting TaskPanel at login ($AGENT)"
  mkdir -p "$(dirname "$AGENT")"
  cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$AGENT_LABEL</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/TaskPanel</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
</dict></plist>
PLIST
  launchctl bootstrap "gui/$(id -u)" "$AGENT"
else
  rm -f "$AGENT"
  open "$APP"
fi

# ---------------------------------------------------------------- done
echo
say "Installed. The panel is in the top-right corner of your screen."
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) warn "$BIN_DIR is not on your PATH. Add this to ~/.zshrc:  export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac
cat <<EOF

  todo add "Write the release notes" -d fri -p high
  todo list
  todo panel            # reopen the panel if you closed it

In Claude Code, just say "add this to my list". To stop Claude asking
permission for every todo command, add to ~/.claude/settings.json:
  "permissions": { "allow": ["Bash(todo:*)"] }
EOF

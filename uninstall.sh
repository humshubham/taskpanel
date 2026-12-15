#!/bin/sh
# Removes taskpanel. Your tasks in ~/.tasks are kept unless you pass --purge.
set -eu

BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
APP_DIR="${APP_DIR:-$HOME/Applications}"
AGENT_LABEL="local.taskpanel"

purge=0
[ "${1:-}" = "--purge" ] && purge=1

launchctl bootout "gui/$(id -u)/$AGENT_LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
pkill -x TaskPanel 2>/dev/null || true
rm -rf "$APP_DIR/TaskPanel.app"

# Only delete files we installed, never someone else's `todo` or skill.
if grep -q taskpanel-cli "$BIN_DIR/todo" 2>/dev/null; then rm -f "$BIN_DIR/todo"; fi
if grep -q TaskPanel "$HOME/.claude/skills/todo/SKILL.md" 2>/dev/null; then rm -rf "$HOME/.claude/skills/todo"; fi

if [ "$purge" = 1 ]; then
  rm -rf "$HOME/.tasks"
  echo "taskpanel removed, including your tasks."
else
  echo "taskpanel removed. Your tasks are still in ~/.tasks (use --purge to delete them)."
fi

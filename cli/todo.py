#!/usr/bin/env python3
"""Personal task list shared by the `todo` CLI, the Claude `todo` skill and the floating TaskPanel.

Part of taskpanel (installed by install.sh). uninstall.sh looks for the marker below
so it only ever deletes its own `todo`: taskpanel-cli
"""

import argparse
import fcntl
import json
import os
import re
import sys
import tempfile
from contextlib import contextmanager
from datetime import date, datetime, timedelta
from pathlib import Path

HOME = Path(os.environ.get("TASKS_HOME", Path.home() / ".tasks"))
STORE = HOME / "tasks.json"
LOCK = HOME / ".lock"
APP = Path(os.environ.get("TASKPANEL_APP", Path.home() / "Applications" / "TaskPanel.app"))

PRIORITIES = {"high": 2, "med": 1, "low": 0}
PRIORITY_ALIASES = {"h": "high", "hi": "high", "m": "med", "medium": "med", "l": "low", "lo": "low"}
LEVEL_NAMES = ["green", "yellow", "orange", "red"]
WEEKDAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]


@contextmanager
def locked_store():
    HOME.mkdir(parents=True, exist_ok=True)
    with open(LOCK, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        data = load()
        yield data
        save(data)


def load():
    if not STORE.exists():
        return {"next_id": 1, "tasks": []}
    with open(STORE) as f:
        return json.load(f)


def save(data):
    # Atomic replace so the panel never reads a half-written file.
    fd, tmp = tempfile.mkstemp(dir=HOME, prefix=".tasks-", suffix=".json")
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.replace(tmp, STORE)


def parse_due(value):
    if value is None:
        return None
    v = value.strip().lower()
    if v in ("", "none", "clear"):
        return None
    today = date.today()
    if v == "today":
        return today.isoformat()
    if v == "tomorrow":
        return (today + timedelta(days=1)).isoformat()
    m = re.fullmatch(r"\+?(\d+)([dw])", v)
    if m:
        n = int(m.group(1)) * (7 if m.group(2) == "w" else 1)
        return (today + timedelta(days=n)).isoformat()
    if v[:3] in WEEKDAYS:
        ahead = (WEEKDAYS.index(v[:3]) - today.weekday()) % 7 or 7
        return (today + timedelta(days=ahead)).isoformat()
    try:
        return date.fromisoformat(v).isoformat()
    except ValueError:
        sys.exit(f"todo: can't read due date {value!r} (use YYYY-MM-DD, today, tomorrow, fri, +3d, +2w)")


def parse_priority(value):
    p = PRIORITY_ALIASES.get(value.lower(), value.lower())
    if p not in PRIORITIES:
        sys.exit(f"todo: priority must be high, med or low (got {value!r})")
    return p


def days_left(task):
    return (date.fromisoformat(task["due"]) - date.today()).days if task.get("due") else None


def urgency(task):
    """0 green .. 3 red: the higher of what the priority and the deadline call for."""
    level = PRIORITIES[task.get("priority", "med")]
    d = days_left(task)
    if d is not None:
        level = max(level, 3 if d <= 1 else 2 if d <= 3 else 1 if d <= 7 else 0)
    return level


def sort_key(task):
    d = days_left(task)
    return (-urgency(task), d if d is not None else 10**6, task["id"])


def due_label(task):
    d = days_left(task)
    if d is None:
        return ""
    if d < 0:
        return f"overdue {-d}d"
    if d == 0:
        return "due today"
    if d == 1:
        return "due tomorrow"
    return f"due in {d}d ({task['due']})"


def find(data, task_id):
    for t in data["tasks"]:
        if t["id"] == task_id:
            return t
    sys.exit(f"todo: no task #{task_id}")


def fmt(task):
    colour = LEVEL_NAMES[urgency(task)]
    parts = [f"#{task['id']}", f"[{colour}]", task["title"]]
    meta = [m for m in (task.get("priority"), due_label(task), task.get("context")) if m]
    line = " ".join(parts) + (f"  — {', '.join(meta)}" if meta else "")
    if task.get("done_at"):
        line = f"✓ {line}  (done {task['done_at'][:10]})"
    if task.get("notes"):
        line += "\n      " + task["notes"].replace("\n", "\n      ")
    return line


def cmd_add(a):
    with locked_store() as data:
        task = {
            "id": data["next_id"],
            "title": a.title,
            "notes": a.notes or "",
            "priority": parse_priority(a.priority),
            "due": parse_due(a.due),
            "context": a.context or "",
            "created": datetime.now().isoformat(timespec="seconds"),
            "done_at": None,
        }
        data["next_id"] += 1
        data["tasks"].append(task)
    print(f"added {fmt(task)}")


def cmd_list(a):
    data = load()
    tasks = [t for t in data["tasks"] if a.all or not t.get("done_at")]
    tasks.sort(key=lambda t: (bool(t.get("done_at")), sort_key(t)))
    if a.json:
        print(json.dumps([dict(t, urgency=LEVEL_NAMES[urgency(t)]) for t in tasks], indent=2))
    elif not tasks:
        print("nothing pending")
    else:
        print("\n".join(fmt(t) for t in tasks))


def cmd_done(a, undo=False):
    with locked_store() as data:
        for i in a.ids:
            t = find(data, i)
            t["done_at"] = None if undo else datetime.now().isoformat(timespec="seconds")
            print(("reopened " if undo else "done ") + fmt(t))


def cmd_edit(a):
    with locked_store() as data:
        t = find(data, a.id)
        if a.title is not None:
            t["title"] = a.title
        if a.notes is not None:
            t["notes"] = a.notes
        if a.append_note:
            t["notes"] = (t.get("notes", "") + "\n" + a.append_note).strip()
        if a.priority is not None:
            t["priority"] = parse_priority(a.priority)
        if a.due is not None:
            t["due"] = parse_due(a.due)
        if a.context is not None:
            t["context"] = a.context
    print(f"updated {fmt(t)}")


def cmd_rm(a):
    with locked_store() as data:
        for i in a.ids:
            t = find(data, i)
            data["tasks"].remove(t)
            print(f"removed #{i} {t['title']}")


def cmd_show(a):
    t = find(load(), a.id)
    print(json.dumps(dict(t, urgency=LEVEL_NAMES[urgency(t)]), indent=2))


def cmd_panel(a):
    import subprocess

    if a.quit:
        subprocess.run(["pkill", "-x", "TaskPanel"])
        print("TaskPanel closed")
    elif subprocess.run(["pgrep", "-x", "TaskPanel"], capture_output=True).returncode == 0:
        print("TaskPanel is already running")
    else:
        if not APP.exists():
            sys.exit(f"todo: {APP} not found — run install.sh from the taskpanel repo")
        subprocess.run(["open", str(APP)], check=True)
        print("TaskPanel started")


def main():
    p = argparse.ArgumentParser(prog="todo", description="Personal task list (shown in TaskPanel).")
    sub = p.add_subparsers(dest="cmd")

    add = sub.add_parser("add", help="add a task")
    add.add_argument("title")
    add.add_argument("-p", "--priority", default="med", help="high | med | low (default med)")
    add.add_argument("-d", "--due", help="YYYY-MM-DD, today, tomorrow, fri, +3d, +2w")
    add.add_argument("-n", "--notes", help="details: links, files, who asked")
    add.add_argument("-c", "--context", help="repo or area, e.g. my-repo")
    add.set_defaults(fn=cmd_add)

    ls = sub.add_parser("list", aliases=["ls"], help="list pending tasks, most urgent first")
    ls.add_argument("-a", "--all", action="store_true", help="include done tasks")
    ls.add_argument("--json", action="store_true")
    ls.set_defaults(fn=cmd_list)

    done = sub.add_parser("done", help="mark tasks done")
    done.add_argument("ids", nargs="+", type=int)
    done.set_defaults(fn=cmd_done)

    undo = sub.add_parser("undo", help="reopen done tasks")
    undo.add_argument("ids", nargs="+", type=int)
    undo.set_defaults(fn=lambda a: cmd_done(a, undo=True))

    edit = sub.add_parser("edit", help="change a task")
    edit.add_argument("id", type=int)
    edit.add_argument("-t", "--title")
    edit.add_argument("-p", "--priority")
    edit.add_argument("-d", "--due", help="new due date, or 'none' to clear")
    edit.add_argument("-n", "--notes", help="replace notes")
    edit.add_argument("-a", "--append-note", help="add a line to notes")
    edit.add_argument("-c", "--context")
    edit.set_defaults(fn=cmd_edit)

    rm = sub.add_parser("rm", help="delete tasks outright")
    rm.add_argument("ids", nargs="+", type=int)
    rm.set_defaults(fn=cmd_rm)

    show = sub.add_parser("show", help="full detail of one task")
    show.add_argument("id", type=int)
    show.set_defaults(fn=cmd_show)

    panel = sub.add_parser("panel", help="start the floating panel (or --quit it)")
    panel.add_argument("-q", "--quit", action="store_true")
    panel.set_defaults(fn=cmd_panel)

    a = p.parse_args()
    if not a.cmd:
        a = p.parse_args(["list"])
    a.fn(a)


if __name__ == "__main__":
    main()

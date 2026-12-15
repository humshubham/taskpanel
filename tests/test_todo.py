"""Run with: python3 -m unittest discover -s tests"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from datetime import date, timedelta
from pathlib import Path

TODO = Path(__file__).resolve().parent.parent / "cli" / "todo.py"


class TodoCLITest(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, TASKS_HOME=self.home.name)

    def tearDown(self):
        self.home.cleanup()

    def run_todo(self, *args, check=True):
        result = subprocess.run([sys.executable, str(TODO), *args], env=self.env, capture_output=True, text=True)
        if check and result.returncode != 0:
            self.fail(f"todo {' '.join(args)} failed: {result.stderr}")
        return result

    def tasks(self, *flags):
        return json.loads(self.run_todo("list", "--json", *flags).stdout)

    def in_days(self, n):
        return (date.today() + timedelta(days=n)).isoformat()

    def test_add_stores_every_field(self):
        self.run_todo("add", "Ship it", "-p", "high", "-d", "tomorrow", "-c", "release", "-n", "after QA")

        [task] = self.tasks()
        self.assertEqual(task["title"], "Ship it")
        self.assertEqual(task["priority"], "high")
        self.assertEqual(task["due"], self.in_days(1))
        self.assertEqual(task["context"], "release")
        self.assertEqual(task["notes"], "after QA")

    def test_urgency_is_the_higher_of_priority_and_deadline(self):
        self.run_todo("add", "low but due tomorrow", "-p", "low", "-d", "tomorrow")
        self.run_todo("add", "high, no deadline", "-p", "high")
        self.run_todo("add", "med, due in 5 days", "-d", "+5d")
        self.run_todo("add", "low, far off", "-p", "low", "-d", "+3w")

        self.assertEqual(
            [(t["title"], t["urgency"]) for t in self.tasks()],
            [
                ("low but due tomorrow", "red"),
                ("high, no deadline", "orange"),
                ("med, due in 5 days", "yellow"),
                ("low, far off", "green"),
            ],
        )

    def test_overdue_is_red(self):
        self.run_todo("add", "late", "-p", "low", "-d", self.in_days(-2))
        self.assertEqual(self.tasks()[0]["urgency"], "red")

    def test_equal_urgency_sorts_nearest_deadline_first(self):
        self.run_todo("add", "no deadline", "-p", "high")
        self.run_todo("add", "due in 3 days", "-d", "+3d")
        self.assertEqual([t["title"] for t in self.tasks()], ["due in 3 days", "no deadline"])

    def test_weekday_means_the_next_one_never_today(self):
        weekday = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"][date.today().weekday()]
        self.run_todo("add", "weekly", "-d", weekday)
        self.assertEqual(self.tasks()[0]["due"], self.in_days(7))

    def test_unreadable_due_date_is_rejected_and_nothing_is_saved(self):
        result = self.run_todo("add", "x", "-d", "someday", check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("can't read due date", result.stderr)
        self.assertEqual(self.tasks(), [])

    def test_done_hides_a_task_and_undo_brings_it_back(self):
        self.run_todo("add", "a")
        self.run_todo("done", "1")
        self.assertEqual(self.tasks(), [])
        self.assertEqual(len(self.tasks("--all")), 1)

        self.run_todo("undo", "1")
        self.assertEqual([t["title"] for t in self.tasks()], ["a"])

    def test_edit_appends_notes_and_clears_due(self):
        self.run_todo("add", "a", "-n", "first", "-d", "today")
        self.run_todo("edit", "1", "-a", "second", "-d", "none")

        [task] = self.tasks()
        self.assertEqual(task["notes"], "first\nsecond")
        self.assertIsNone(task["due"])

    def test_ids_are_never_reused_after_removal(self):
        self.run_todo("add", "a")
        self.run_todo("rm", "1")
        self.run_todo("add", "b")
        self.assertEqual(self.tasks()[0]["id"], 2)

    def test_unknown_id_is_an_error(self):
        result = self.run_todo("done", "42", check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no task #42", result.stderr)


if __name__ == "__main__":
    unittest.main()

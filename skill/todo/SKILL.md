---
name: todo
description: Personal task list for commitments that aren't tracked in Jira (things volunteered for, dev-experience ideas, follow-ups). Use whenever the user says to add something to "the list", "my list", "my todos", "my tasks", asks to be reminded to do something, or asks what's pending, what they committed to, or to mark something done, reprioritise or change a deadline. Works from any directory. Items show up in the floating TaskPanel on their screen.
---

# Personal task list

Tasks live in `~/.tasks/tasks.json` and are managed only through the `todo` command (on PATH). The floating TaskPanel watches the file and colours each task by urgency, so whatever you set here is what the user sees on their screen.

Never edit `tasks.json` directly; the CLI takes a lock and writes atomically.

## Commands

```bash
todo add "Title" [-p high|med|low] [-d DUE] [-c CONTEXT] [-n "NOTES"]
todo list [--all] [--json]       # pending, most urgent first; --all includes done
todo show ID                     # full JSON of one task
todo done ID [ID...]             # complete
todo undo ID                     # reopen
todo edit ID [-t TITLE] [-p P] [-d DUE|none] [-c CTX] [-n NOTES | -a "LINE TO APPEND"]
todo rm ID                       # delete outright (prefer done)
```

DUE accepts `YYYY-MM-DD`, `today`, `tomorrow`, a weekday (`fri` = the next Friday), `+3d` or `+2w`. For anything else ("end of month", "before the sprint ends", "the 22nd"), work out the ISO date yourself from today's date.

## Adding a task well

The panel shows about 2 lines per task, so the entry has to make sense when the user looks at it days later with none of this context.

- **Title**: short and starting with a verb, so it names the action ("Automate release tagging in the deploy script", not "release stuff"). Keep it under 60 characters.
- **Context** (`-c`): the repo or area. When the task relates to the current working directory, use that repo's name. Otherwise use a short area like `qa`, `release`, `dx` or `team`.
- **Notes** (`-n`): anything needed to resume the task cold, such as who asked, where it came up, links, PR or ticket numbers, relevant file paths, and the first step. Pull these from the conversation. This is where your knowledge of the code makes the list more useful than a sticky note.
- **Priority**: use `high` only when the user signals importance or someone else is blocked on it. Use `low` for "someday" ideas. Otherwise leave the default `med`.
- **Due**: set it only when the user gives or implies a deadline. Don't invent one.

If the user says "add this" or "add that" mid-conversation, the task is whatever was just being discussed. Write it up from that discussion rather than asking them to repeat it. Ask only if it's ambiguous.

After adding, confirm in one line, e.g. `Added #7 (orange, due Fri): Automate release tagging`. Don't print the whole list unless asked.

## Urgency colours

The colour is the higher of the levels that priority and deadline each call for:

| Colour | Priority | Deadline |
|--------|----------|----------|
| red    | —        | overdue, today or tomorrow |
| orange | high     | within 3 days |
| yellow | med      | within 7 days |
| green  | low      | further out |

To push something to the top, raise its priority or bring its due date closer.

## Reviewing and working the list

- For "what's pending" or "what did I commit to", run `todo list` and summarise it, leading with the red and orange items.
- When the user starts working on a task (or pastes "Let's work on todo #N" from the panel's right-click menu), run `todo show N` and use its notes as the starting brief.
- When work in the session clearly finishes a task, offer to mark it done. Don't mark it without asking.
- If a task grows into a real piece of work, offer to draft a Jira ticket from it, then mark the todo done or append the ticket key with `-a`.

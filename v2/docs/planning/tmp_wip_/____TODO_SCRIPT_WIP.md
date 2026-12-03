# TODO Script — Design

> Status: built 2026-12-03 (`scripts/todo/`). Approved approach: Node command (A).

## Why

Tasks get written in other docs (scratchpad, Marketing, Demo) and never make it into TODO unless
remembered. TODO should be **built from the task files**, while the user keeps control of priority.
Todo Sidebar MD is replaced; it was only used to move checked items to Done.

## Goals / non-goals

- Goals: new tasks can't be lost; finishing a task archives its full section; progress is visible without opening the file.
- Non-goals: reordering TODO, auto-completing tasks, editing subtasks, a VS Code extension (later).
- Anti-goals: silently moving half-done work to Done; touching lines the user wrote that aren't task links.

## Approaches

- **A. Node command, pure core + thin CLI — picked.** Usable now; the core is reused when it becomes an extension.
- B. VS Code extension now — runs on save, but front-loads packaging before the rules are proven.
- C. git pre-commit hook — fires only on commit, too late to see checked tasks move. Could be added on top of A later.

## Model

- **Task** = a `###` heading in a task file, its section running until the next `#`/`##`/`###` heading or EOF (`####` belongs to the task).
- **Subtask** = a top-level `- [ ]` / `- [x]` bullet in that section. Plain bullets are notes; deeper bullets are details. Neither counts.
- `##` headings in task files are groupings only.
- **Task files**: every `*.md` in `docs/planning/tasks/` plus `docs/Scratchpad.md`.
  Files are areas: `marketing`, `features`, `bugs`, `polish`, `misc`, `map`, `release` (2026-12-03: `demo`/`fullrelease` merged in; the TODO section is the milestone).
- **Task id** = GitHub-style slug of the heading (what Foam and VS Code links use). Links: `[Heading](./tasks/file.md#slug)`.

## TODO.md (`docs/TODO.md`)

```
# TODO
> Run `node scripts/todo/cli.js` (from v2/) after adding, moving or finishing tasks.
...user notes kept as-is...

## Queue
- [ ] [Some new task](./tasks/bugs.md#some-new-task)
## NOW
- [ ] [Steam Trailer](./tasks/marketing.md#steam-trailer) 2/7
- [ ] [Console cmds](./tasks/demo.md#console-cmds) 3/3 ✅ ready
## NEXT
## Backlog
## FullGame
## Wish
```

- The user owns order and section placement; the script never reorders.
- `##` section names are the user's (renamed freely, e.g. NEXT → Demo MVP); only `## Queue` is fixed.
- The script rewrites **only task-link lines** (`- [ ]/[x] [text](path#slug) ...`); everything else (notes, blockquotes, blank lines) is preserved.

## What a run does

1. Parse all task files → tasks with subtask counts.
2. Parse TODO → task-link lines (with section + checked state).
3. For each TODO line:
   - **Checked**: if open subtasks remain → refuse, print them, leave the line checked. Otherwise cut the section from its file, prepend it to `Done.md` with a `> done YYYY-MM-DD · from tasks/<file>.md` line, and remove the TODO line.
   - **Target heading missing**: if exactly one task with that slug exists in another file → relink (task was moved). Otherwise keep the line, append `⚠ missing`, warn.
   - **Otherwise**: refresh text and `n/m` count; add `✅ ready` when all subtasks are checked.
4. Any task not linked from TODO → append to `## Queue`.
5. Warn on duplicate slugs (link stays file-specific).
6. Print a summary: new → Queue, moved → Done, refused, missing, duplicates.

Running twice with no edits produces no diff.

## Done.md

`docs/Done.md`. New entries go at the top. TODO's existing Done list moves to the bottom as `## Archive` unchanged.

## Code

- `v2/scripts/todo/core.js` — pure functions, strings in/out (parse, sync, render). No `fs`.
- `v2/scripts/todo/cli.js` — reads/writes files, prints the summary.
- `v2/scripts/todo/core.test.js` — `node --test scripts/todo/`. No dependencies.

## One-time migration (by hand, not script code)

- `planning/Demo.md` + `planning/SteamRelease.md` → `tasks/demo.md`; task headings in `Marketing.md` (Steam Trailer, Trailer Clips, Replay studio, Social Media) → `tasks/marketing.md`. Marketing.md keeps strategy/notes.
- TODO's Tasks sections become `###` tasks (their bullets become subtasks):
  Game-breaking bugs → `bugs`; HUD, Gamemodes, Tricks, Cutscenes, Tutorials, Audio → `features`; Juice, Polish → `polish`; Misc → `misc`; New Large Map, Progression & Customization → `fullrelease`.
- Initial placement: In-Progress → NOW, Next → NEXT, `fullrelease` tasks → FullGame, the rest → Backlog. Wish starts empty.
- Remove `todoSidebar.*` settings and the extensions.json recommendation; update CLAUDE.md + links.

## Builder's calls (check these)

- Scratchpad lives at `docs/Scratchpad.md`; script scans it by path.
- Done entries get a date + source line.
- Renaming a heading with F2 updates the TODO link (built-in); renaming by hand shows `⚠ missing` + a new Queue entry.
- No VS Code task/keybinding; just the reminder line.
- The script owns a task-link line's text, count and markers; anything typed after the link is overwritten. Notes go on their own line or in the task file.

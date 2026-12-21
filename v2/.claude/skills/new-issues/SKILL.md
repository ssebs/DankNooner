---
name: new-issues
description: Turn a pasted list of notes (bugs, ideas, tweaks) into GitHub issues on the Dank Nooner project, attached to related existing issues. Use when the user pastes notes and asks to make tasks or issues from them.
---

# New issues from notes

Repo `ssebs/DankNooner` (public), project https://github.com/users/ssebs/projects/1.

1. **Read open issues**: `gh issue list --repo ssebs/DankNooner --state open --limit 500 --json number,title,labels,milestone`.
   Open a candidate's body (`gh issue view N`) when the title alone can't tell you if it's related.
2. **Place each note**, first match wins:
   - Same thing as an existing issue: propose an edit or comment on it, not a new issue.
   - Fits under an existing parent: new sub-issue of it.
   - 3+ new notes share a theme no existing parent covers: new parent issue.
   - Otherwise: standalone issue.
   Small steps of one task are `- [ ]` checkboxes in its body, not sub-issues.
3. **Write each issue**: short title, typos fixed. If the title rewords the note, put the note verbatim
   in the body. Don't add details, scope or priority the note doesn't have; if a note is too vague to
   title, ask. Link related issues as `#N` in the body.
4. **Fields**: one area label (feature, bug, polish, map, release, marketing, misc). Sub-issues take
   the parent's milestone; otherwise the user's milestone, else the open milestone
   (`gh api repos/ssebs/DankNooner/milestones`; ask if there's more than one). Priority (P0/P1/P2)
   is P1 unless the user gives one. Leave Status alone: new issues land in Inbox.
5. **Preview and wait**: show the tree (existing issues as `#N title`, new ones marked `+`, with label,
   milestone, checkboxes), then any edits to existing issues. Create nothing until the user OKs it.
6. **Create**: `gh api -X POST repos/ssebs/DankNooner/issues --input -` with JSON
   `{title, body, labels, milestone: <number>}` (read `id` and `number` from the result), then
   `gh api -X POST repos/ssebs/DankNooner/issues/<parent>/sub_issues -F sub_issue_id=<child id>`.
   Set Priority: `gh project item-add 1 --owner ssebs --url <issue url> --format json` (returns the
   item id; safe if auto-add already added it), then `gh project item-edit --id <item id>
   --project-id <id> --field-id <id> --single-select-option-id <id>`, taking the ids from
   `gh project view 1 --owner ssebs --format json` and `gh project field-list 1 --owner ssebs --format json`.
   Report the new issue numbers and links.

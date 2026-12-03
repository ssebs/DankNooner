// Run: node --test scripts/todo/
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const { slugify, parseTasks, sync } = require("./core.js");

const TODAY = "2026-12-03";
const todo = (body) => `# TODO\n> note\n\n## Queue\n\n## NOW\n${body}\n## Backlog\n`;

test("slugify matches GitHub anchors", () => {
  assert.equal(slugify("Steam Trailer"), "steam-trailer");
  assert.equal(slugify("Progression / Challenges"), "progression--challenges");
  assert.equal(slugify('Juice / "Feel"'), "juice--feel");
  assert.equal(slugify("Fix `dbg_` cmds"), "fix-dbg_-cmds");
});

test("parseTasks counts only top-level checkbox bullets", () => {
  const text = [
    "## Group",
    "### Task A",
    "- [x] one",
    "- [ ] two",
    "  - [ ] nested detail",
    "- plain note",
    "#### sub heading stays in task",
    "- [ ] three",
    "```",
    "### not a heading",
    "```",
    "## Next group",
    "- [ ] not in task A",
  ].join("\n");
  const [a] = parseTasks("tasks/x.md", text);
  assert.equal(a.title, "Task A");
  assert.equal(a.done, 1);
  assert.deepEqual(a.open, ["two", "three"]);
  assert.equal(parseTasks("tasks/x.md", text).length, 1);
});

test("new tasks go to Queue; counts and ready marker render", () => {
  const files = { "tasks/a.md": "### Alpha\n- [x] one\n- [ ] two\n\n### Beta\n- [x] done\n\n### Gamma\nno subtasks\n" };
  const out = sync(todo(""), files, "", TODAY);
  assert.match(out.todo, /## Queue\n- \[ \] \[Alpha\]\(\.\/tasks\/a\.md#alpha\) 1\/2\n/);
  assert.match(out.todo, /\[Beta\]\(\.\/tasks\/a\.md#beta\) 1\/1 ✅ ready/);
  assert.match(out.todo, /\[Gamma\]\(\.\/tasks\/a\.md#gamma\)\n/);
  assert.equal(out.report.queued.length, 3);
});

test("sync is idempotent and keeps user lines and order", () => {
  const files = { "tasks/a.md": "### Alpha\n- [ ] two\n" };
  const first = sync(todo("user note\n- [ ] [Alpha](./tasks/a.md#alpha)\n"), files, "", TODAY);
  const second = sync(first.todo, first.files, first.done, TODAY);
  assert.equal(second.todo, first.todo);
  assert.match(first.todo, /## NOW\nuser note\n- \[ \] \[Alpha\]\(\.\/tasks\/a\.md#alpha\) 0\/1\n/);
  assert.equal(second.report.queued.length, 0);
});

test("checked finished task moves its section to the top of Done", () => {
  const files = { "tasks/a.md": "## G\n### Alpha\n- [x] one\n  - detail\n\n### Beta\n- [ ] b\n" };
  const done = "# Done\n\n### Older\n";
  const out = sync(todo("- [x] [Alpha](./tasks/a.md#alpha)\n"), files, done, TODAY);
  assert.equal(out.files["tasks/a.md"], "## G\n### Beta\n- [ ] b\n");
  assert.equal(out.done, `# Done\n\n### Alpha\n> done ${TODAY} · from tasks/a.md\n- [x] one\n  - detail\n\n### Older\n`);
  assert.doesNotMatch(out.todo, /Alpha/);
  assert.deepEqual(out.report.completed, ["Alpha (tasks/a.md)"]);
});

test("Done entries go below the title's intro blockquote", () => {
  const files = { "tasks/a.md": "### Alpha\n- [x] one\n" };
  const done = "# Done\n> intro\n\n## Archive\n- [x] old\n";
  const out = sync(todo("- [x] [Alpha](./tasks/a.md#alpha)\n"), files, done, TODAY);
  assert.equal(out.done, `# Done\n> intro\n\n### Alpha\n> done ${TODAY} · from tasks/a.md\n- [x] one\n\n## Archive\n- [x] old\n`);
});

test("Queue inserts stay inside the section's --- separators", () => {
  const layout = (queue) => `# TODO\n---\n\n## Queue\n> hint\n---\n\n${queue}\n---\n\n## NOW\n---\n`;
  const files = { "tasks/a.md": "### Alpha\n### Beta\n" };
  const first = sync(layout(""), { "tasks/a.md": "### Alpha\n" }, "", TODAY);
  assert.equal(first.todo, layout("- [ ] [Alpha](./tasks/a.md#alpha)\n"));
  const second = sync(first.todo, files, "", TODAY);
  assert.equal(second.todo, layout("- [ ] [Alpha](./tasks/a.md#alpha)\n- [ ] [Beta](./tasks/a.md#beta)\n"));
});

test("finished task leaves the file's --- separators in place", () => {
  const files = { "tasks/a.md": "---\n\n## G\n---\n\n### Alpha\n- [x] one\n\n---\n\n## H\n---\n" };
  const out = sync(todo("- [x] [Alpha](./tasks/a.md#alpha)\n"), files, "", TODAY);
  assert.equal(out.files["tasks/a.md"], "---\n\n## G\n---\n\n---\n\n## H\n---\n");
  assert.match(out.done, /### Alpha\n> done .*\n- \[x\] one\n$/);
});

test("checked task with open subtasks is refused and stays", () => {
  const files = { "tasks/a.md": "### Alpha\n- [x] one\n- [ ] two\n" };
  const out = sync(todo("- [x] [Alpha](./tasks/a.md#alpha)\n"), files, "", TODAY);
  assert.match(out.todo, /- \[x\] \[Alpha\]\(\.\/tasks\/a\.md#alpha\) 1\/2/);
  assert.equal(out.files["tasks/a.md"], files["tasks/a.md"]);
  assert.deepEqual(out.report.refused, [{ title: "Alpha", file: "tasks/a.md", open: ["two"] }]);
  assert.equal(out.done, "");
});

test("task moved to another file is relinked, not re-queued", () => {
  const files = { "tasks/a.md": "", "tasks/b.md": "### Alpha\n- [ ] x\n" };
  const out = sync(todo("- [ ] [Alpha](./tasks/a.md#alpha)\n"), files, "", TODAY);
  assert.match(out.todo, /## NOW\n- \[ \] \[Alpha\]\(\.\/tasks\/b\.md#alpha\) 0\/1/);
  assert.equal(out.report.queued.length, 0);
  assert.equal(out.report.relinked.length, 1);
});

test("missing task keeps its line with a marker", () => {
  const out = sync(todo("- [ ] [Gone](./tasks/a.md#gone)\n"), { "tasks/a.md": "" }, "", TODAY);
  assert.match(out.todo, /- \[ \] \[Gone\]\(\.\/tasks\/a\.md#gone\) ⚠ missing/);
  const again = sync(out.todo, { "tasks/a.md": "" }, "", TODAY);
  assert.equal(again.todo, out.todo);
});

test("duplicate headings in one file are reported", () => {
  const out = sync(todo(""), { "tasks/a.md": "### Dup\n### Dup\n" }, "", TODAY);
  assert.deepEqual(out.report.duplicates, ["tasks/a.md#dup"]);
});

test("missing Queue heading fails loudly", () => {
  assert.throws(() => sync("# TODO\n", { "tasks/a.md": "### New\n" }, "", TODAY), /Queue/);
});

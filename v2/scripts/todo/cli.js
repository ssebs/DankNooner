#!/usr/bin/env node
// Syncs docs/TODO.md with the ### tasks in docs/planning/tasks/*.md + the scratchpad, archives finished ones to docs/Done.md.
// Usage (from v2/): node scripts/todo/cli.js
"use strict";

const fs = require("node:fs");
const path = require("node:path");
const { sync } = require("./core.js");

const DOCS = path.resolve(__dirname, "../../docs");
const TODO = path.join(DOCS, "TODO.md");
const DONE = path.join(DOCS, "Done.md");
const TASK_FILES = [
  ...fs
    .readdirSync(path.join(DOCS, "planning/tasks"))
    .filter((f) => f.endsWith(".md"))
    .sort()
    .map((f) => `planning/tasks/${f}`),
  "Scratchpad.md",
];

function writeIfChanged(file, before, after) {
  if (before !== after) fs.writeFileSync(file, after);
}

function today() {
  const d = new Date();
  const pad = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

const read = (file) => fs.readFileSync(file, "utf8");
const todoText = read(TODO);
const doneText = fs.existsSync(DONE) ? read(DONE) : "";
const files = Object.fromEntries(TASK_FILES.map((f) => [f, read(path.join(DOCS, f))]));

const out = sync(todoText, files, doneText, today());

writeIfChanged(TODO, todoText, out.todo);
writeIfChanged(DONE, doneText, out.done);
for (const f of TASK_FILES) writeIfChanged(path.join(DOCS, f), files[f], out.files[f]);

const r = out.report;
console.log(`todo: ${r.queued.length} new → Queue, ${r.completed.length} → Done`);
r.queued.forEach((t) => console.log(`  + queued    ${t}`));
r.completed.forEach((t) => console.log(`  ✔ done      ${t}`));
r.relinked.forEach((t) => console.log(`  → relinked  ${t}`));
r.refused.forEach((t) => console.log(`  ✖ refused   ${t.title} (${t.file}), open: ${t.open.join(" | ")}`));
r.missing.forEach((t) => console.log(`  ⚠ missing   ${t}`));
r.duplicates.forEach((t) => console.log(`  ⚠ duplicate ${t}`));

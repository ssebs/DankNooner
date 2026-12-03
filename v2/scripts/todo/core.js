// Pure TODO sync logic: strings in, strings out. No fs, so a VS Code extension can reuse it.
// Design: docs/planning/tmp_wip_/____TODO_SCRIPT_WIP.md
"use strict";

const HEADING_RE = /^(#{1,6})\s+(.*?)\s*#*\s*$/;
const SUBTASK_RE = /^[-*+] \[([ xX])\] (.*)$/;
const TASK_LINE_RE = /^- \[([ xX])\] \[((?:\\.|[^\]\\])*)\]\(([^)#\s]+)#([^)\s]+)\)/;
const FENCE_RE = /^(```|~~~)/;
const QUEUE_HEADING = "## Queue";

const isBlank = (line) => line.trim() === "";
const isRule = (line) => line.trim() === "---";

/** GitHub-style heading anchor, the one Foam and VS Code links resolve. */
function slugify(text) {
  return text
    .trim()
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s_-]/gu, "")
    .replace(/\s/g, "-");
}

/** Headings outside code fences: [{ index, level, title }]. */
function findHeadings(lines) {
  const headings = [];
  let inFence = false;
  lines.forEach((line, index) => {
    if (FENCE_RE.test(line)) inFence = !inFence;
    if (inFence) return;
    const m = HEADING_RE.exec(line);
    if (m) headings.push({ index, level: m[1].length, title: m[2] });
  });
  return headings;
}

/** Every `###` section in a task file, with its top-level checkbox subtasks. */
function parseTasks(file, text) {
  const lines = text.split("\n");
  const headings = findHeadings(lines);
  const tasks = [];
  headings.forEach((h, i) => {
    if (h.level !== 3) return;
    const next = headings.slice(i + 1).find((o) => o.level <= 3);
    // Trailing blanks and `---` separators belong to the layout, not the task.
    let end = next ? next.index : lines.length;
    while (end > h.index + 1 && (isBlank(lines[end - 1]) || isRule(lines[end - 1]))) end--;
    const open = [];
    let done = 0;
    for (const line of lines.slice(h.index + 1, end)) {
      const m = SUBTASK_RE.exec(line);
      if (!m) continue;
      if (m[1] === " ") open.push(m[2]);
      else done++;
    }
    tasks.push({ file, title: h.title, slug: slugify(h.title), start: h.index, end, done, open });
  });
  return tasks;
}

function escapeLinkText(text) {
  return text.replace(/([[\]\\])/g, "\\$1");
}

function renderLine(checked, title, file, slug, suffix) {
  return `- [${checked ? "x" : " "}] [${escapeLinkText(title)}](./${file}#${slug})${suffix}`;
}

function progress(task) {
  const total = task.done + task.open.length;
  if (total === 0) return "";
  return ` ${task.done}/${total}` + (task.open.length === 0 ? " ✅ ready" : "");
}

/** Inserts lines at the end of the Queue section, above its closing `---` if it has one. */
function appendToQueue(lines, newLines) {
  const start = lines.indexOf(QUEUE_HEADING);
  if (start === -1) throw new Error(`TODO.md has no "${QUEUE_HEADING}" heading`);
  let end = lines.findIndex((l, i) => i > start && /^#{1,2} /.test(l));
  if (end === -1) end = lines.length;
  let insertAt = end;
  while (insertAt > start + 1 && isBlank(lines[insertAt - 1])) insertAt--;
  if (insertAt > start + 1 && isRule(lines[insertAt - 1])) {
    insertAt--;
    while (insertAt > start + 1 && isBlank(lines[insertAt - 1])) insertAt--;
  }
  // Empty section: keep a blank line under the intro `---`.
  if (isRule(lines[insertAt - 1]) && isBlank(lines[insertAt] ?? "x")) insertAt++;
  lines.splice(insertAt, 0, ...newLines);
}

/** Prepends finished sections under Done.md's title and intro blockquote. */
function prependDone(doneText, entries) {
  const lines = doneText === "" ? ["# Done", ""] : doneText.split("\n");
  let insertAt = lines.findIndex((l) => l.startsWith("# ")) + 1;
  while (insertAt < lines.length && (lines[insertAt].trim() === "" || lines[insertAt].startsWith(">"))) insertAt++;
  lines.splice(insertAt, 0, ...entries.flatMap((e) => [...e, ""]));
  return lines.join("\n");
}

/**
 * @param {string} todoText  TODO.md
 * @param {Object<string,string>} files  task file path (relative to TODO.md's folder) → text
 * @param {string} doneText  Done.md ("" if new)
 * @param {string} today  YYYY-MM-DD
 * @returns {{todo: string, files: Object<string,string>, done: string, report: object}}
 */
function sync(todoText, files, doneText, today) {
  const report = { queued: [], completed: [], refused: [], missing: [], relinked: [], duplicates: [] };

  const tasks = Object.entries(files).flatMap(([file, text]) => parseTasks(file, text));
  const byKey = new Map();
  const bySlug = new Map();
  for (const t of tasks) {
    const key = `${t.file}#${t.slug}`;
    if (byKey.has(key)) report.duplicates.push(key);
    else byKey.set(key, t);
    bySlug.set(t.slug, [...(bySlug.get(t.slug) || []), t]);
  }

  const linked = new Set();
  const toComplete = [];
  const todoLines = [];
  for (const line of todoText.split("\n")) {
    const m = TASK_LINE_RE.exec(line);
    if (!m) {
      todoLines.push(line);
      continue;
    }
    const checked = m[1] !== " ";
    const [file, slug] = [m[3].replace(/^\.\//, ""), m[4]];
    let task = byKey.get(`${file}#${slug}`);
    if (!task && (bySlug.get(slug) || []).length === 1) {
      task = bySlug.get(slug)[0];
      report.relinked.push(`${task.title}: ${file} → ${task.file}`);
    }
    if (!task) {
      const title = m[2].replace(/\\(.)/g, "$1");
      report.missing.push(`${title} (${file}#${slug})`);
      todoLines.push(renderLine(checked, title, file, slug, " ⚠ missing"));
      continue;
    }
    linked.add(task);
    if (checked && task.open.length === 0) {
      toComplete.push(task);
      continue;
    }
    if (checked) report.refused.push({ title: task.title, file: task.file, open: task.open });
    todoLines.push(renderLine(checked, task.title, task.file, task.slug, progress(task)));
  }

  const newTasks = tasks.filter((t) => !linked.has(t));
  if (newTasks.length > 0) {
    appendToQueue(todoLines, newTasks.map((t) => renderLine(false, t.title, t.file, t.slug, progress(t))));
    report.queued = newTasks.map((t) => `${t.title} (${t.file})`);
  }

  const outFiles = { ...files };
  const doneEntries = [];
  for (const task of toComplete) {
    const lines = files[task.file].split("\n");
    const body = lines.slice(task.start + 1, task.end);
    doneEntries.push([lines[task.start], `> done ${today} · from ${task.file}`, ...body]);
    report.completed.push(`${task.title} (${task.file})`);
  }
  // Cut bottom-up so earlier sections' indices stay valid.
  for (const task of [...toComplete].sort((a, b) => b.start - a.start)) {
    const lines = outFiles[task.file].split("\n");
    let cutEnd = task.end;
    while (cutEnd < lines.length && isBlank(lines[cutEnd])) cutEnd++;
    lines.splice(task.start, cutEnd - task.start);
    outFiles[task.file] = lines.join("\n");
  }

  return {
    todo: todoLines.join("\n"),
    files: outFiles,
    done: doneEntries.length > 0 ? prependDone(doneText, doneEntries) : doneText,
    report,
  };
}

module.exports = { slugify, parseTasks, sync };

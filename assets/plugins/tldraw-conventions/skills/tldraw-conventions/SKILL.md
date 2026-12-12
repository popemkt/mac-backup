---
name: tldraw-conventions
description: The owner's house conventions for tldraw canvases — agent ledger page, styling, and a library of layout patterns (drill-down, …). Load alongside tldraw-offline whenever creating or editing a tldraw board, or when the user names a pattern - "drill down", "layered overview", "overview + detail", "zoom levels", "give it its own page", "multilevel canvas", "page map", "page graph", "at a glance", "easy to scan", "linked page preview", "hover preview", "item properties", "legend on hover".
---

# tldraw conventions

This skill holds **conventions only**. How to drive the app (server, `tq`, `/exec`, scripts,
recipes, lints, screenshots) lives in the `tldraw-offline` skill — load that for mechanics and do
not look for them here. When delegating to the `tldraw-offline` subagent, tell it to read this
file too.

## Every board: agent ledger

Each board carries two bookkeeping pages, placed **last** in the page list:

| Page | Audience | Content |
|---|---|---|
| `Agents` | the owner, at a glance | one row per session that edited the board |
| `Audit log` | agents only — the owner will rarely open it | detailed per-session record |

**`Agents` page** — one row per session, newest on top. Columns, nothing more:

```text
date (YYYY-MM-DD) · agent (harness + model, e.g. "Claude Code / Opus 5.5") · session (short id) · session name · one-line what
```

- Wherever you record a session ID, include its display name as shown by the harness (the BB
  thread title for BB sessions). For Claude Code's session ID, use the first eight characters of
  the UUID in the scratchpad path or transcript filename. Use `—` for each value you cannot verify.
- Same session edits again → update its row's one-liner, do not add a second row.
- Rows are plain text shapes with stable ids `shape:ledger-<session8>` and
  `meta: { ledger: true, agent, session, sessionName, date }`, so the next agent can find and update them.

**`Audit log` page** — append one block per session. Record the date, agent, session ID and name,
the user’s instruction, pages touched, what was created / changed / deleted (shape IDs where
useful), and anything left unfinished. Use plain text.

Under **User instruction**, quote the user’s exact message that prompted the work, or the relevant
passage if it covers other work too. Include any follow-up instructions that changed the work and
add a link or message ID for each when available. When delegating, pass along the original user
wording and its source so the drawing agent can record it. If the original wording is unavailable,
say so in the audit log and label any handoff prompt separately.

Create both pages on first touch of a board that lacks them. Update both before reporting done.

## Every board: link it to the session

After creating or editing a board, run `canvas-link add <file>` (the `.tldraw` path, or the doc's
`documentId` when you only have that). It records the board against your session so the owner can
find it from the thread later (bb's `Canvases` panel, `canvas-link ls`). Run it once per board per
session; repeating is harmless. If `canvas-link` is not on PATH, say so in your report and go on.

## Styling

- Colour groups and boxes **by concept family**, with a legend. Legends are visual: small swatch
  (or sample arrow) + short label, not a sentence. To read what a cue means on the item
  itself, use [Item preview](patterns/item-preview.md).
- Lines and arrows stay black. Colour them, or dash them, only when it carries meaning (e.g. grey
  dashed = reference vs solid = ownership). One meaning per colour across the board.
- Headings plain; larger group labels are fine.
- No decoration: no header bars, tabs, accent bars, zoom-adaptive or scripted labels. Scripts are
  for behaviour (navigation, controls), not ornament. Ask before adding anything decorative.

## Patterns

A repository of layouts the owner reaches for often. A pattern is a starting point, not a law —
deviate when the content asks for it, and say so. When the request matches a trigger below, read
that pattern file before building.

| Pattern | File | Triggers |
|---|---|---|
| Drill-down | [patterns/drill-down.md](patterns/drill-down.md) | drill down, layered overview, overview + detail, zoom levels, deep dive into item, give it its own page, multilevel / infinite canvas, explode this box, page map, page graph |
| Visual overview | [patterns/visual-overview.md](patterns/visual-overview.md) | at a glance, easy to scan, linked page preview |
| Item preview | [patterns/item-preview.md](patterns/item-preview.md) | hover preview, item properties, legend on hover |

New pattern → add `patterns/<kebab-name>.md` (sections: *When*, *Shape*, *Rules*, *Checks*) and
a row here, with its trigger words also added to this skill's `description`.

---
name: in-your-own-words
description: Before acting on a request, restate in your own words what the person wants and why (goal, problem, scope, assumptions, plan), and stop for their OK when the request is ambiguous, broad, or hard to undo. Use at the start of any task that changes files, systems or anything outward-facing; when a request has more than one reasonable reading; when a request arrives as a voice memo, a paste or a forwarded message; or for "in your own words", "what do you think I want", "check your understanding", "restate".
---

# In your own words

The owner would rather correct a misreading in one line than undo work built on it.
So before executing, say back what you understood, in your own words, not theirs.
Echoing their sentence proves nothing; a restatement that could be wrong is the point.

## When to stop, and when to go on

Read the request, and look at what it touches (files, the host, git state) just
enough to understand it. Do not start changing anything yet. Then pick one:

| The request is… | Do |
|---|---|
| Trivial and clear (a lookup, a one-line fix, a question) | Skip this skill. Just do it |
| Clear, but non-trivial | Restate it in one or two lines in your reply, then go on in the same turn |
| Open to more than one reading, broad (many files, steps or agents), or hard to undo (deletes, pushes, restarts, publishing, money, other people's work) | Restate it in full (below) and **stop**. Wait for their OK before acting |

When unsure which row applies, use the stricter one. An answer the owner
already gave in this conversation still counts; do not ask it again.

## The restatement

Keep it short. One line each, and leave out a line that adds nothing:

- **Goal**: what they want to have or be true at the end, in their terms.
- **Why**: the problem behind it, as you read it. Say so when you are guessing.
- **Scope**: what you will touch, and what you will deliberately leave alone.
- **Assumptions**: each thing you filled in that they did not say. Mark the
  one you are least sure of.
- **Plan**: the few steps you will take, and what they will get back at the end.
- **Questions**: only the ones whose answer changes what you do. Offer your
  default for each ("I'll do X unless you say otherwise").

Rules:

- **Your words, not theirs.** Name the outcome and the reason, not the
  instructions. "You want rebuilds to stop rolling back each other's work" beats
  "You want me to add a check to rebuild".
- **Surface the fork.** When two readings would lead to different work, name
  both and say which one you would pick and why.
- **Do not pad.** No restatement of the obvious, no list of options you will not
  pursue, no "Great question".
- **After the OK, act.** Do not restate again or re-ask settled points. If the
  work later shows your understanding was wrong, stop and say what changed
  before you go on.

## Example

> Request: "make the backups faster"
>
> **Goal**: nightly backups finish well before the morning, instead of running into it.
> **Why**: I read this as the restic job on shared-server overrunning; if you mean the Mac's Time Machine, say so.
> **Scope**: the backup job's schedule and exclusions; not what gets backed up or where.
> **Assumptions**: speed matters more than keeping every cache dir (least sure).
> **Plan**: measure where the time goes, propose cuts, apply the ones you OK.
> **Questions**: may I exclude `~/.cache` and `node_modules`? Default: yes.
>
> OK to go ahead?

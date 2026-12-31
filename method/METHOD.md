# A method for working with coding agents

Coding agents are fast and confident. These rules keep that from turning into unfinished work reported as finished. They are plain text: paste what you need into your `CLAUDE.md`, `AGENTS.md` or system prompt.

## 1. A goal with a yes/no answer

Before starting, write what must be true for the work to be finished, and the command or screenshot that shows it. "Improve the parser" is not a goal. "`pytest tests/parser` passes, including the three new quoted-field cases" is.

Break it down: goal, phases, tasks, each with its own check. Loop: change, check for real, fix, check again. After two failed rounds on the same point, change approach.

## 2. Proof before "done"

- Reproduce a bug before fixing it.
- Write the failing check first. A test that would have passed before the change proves nothing.
- "Done" means a command was run and its output is in the report.
- What was not verified is stated as such.

## 3. Budget as a daily ration

A usage percentage alone is misleading: 60% used is fine near the reset and alarming on day one. Use **ration per day = what is left / days until reset**, compare the last 24 hours with it, and slow down when you are over. Slowing down means fewer parallel agents, targeted commands and smaller tasks, not stopping. Exceptions are explicit, with a ceiling and an expiry time. See [budget and agents](chapters/budget-and-agents.md).

## 4. State lives in a file, not in the chat

Keep a short [`STATE.md`](templates/STATE.md): goal, where things stand, exact paths and numbers, decisions and why, what is running, next step. Update it after every closed step; rewrite it, do not append. A new session, or the same one after compaction, starts from that file.

## 5. Two independent reviewers

Work is reviewed by two reviewers who did not write it, ideally two different models, and neither reads the other's verdict before giving its own. Every rejection that comes with evidence goes back. A finding is closed by a fix or by proof that it is wrong, never because the other reviewer approved. If they disagree, a measurement decides. Use the [review checklist](templates/review-checklist.md).

Every defect that reaches a human goes into a checks file that reviewers must go through, so it does not come back.

## 6. One work site at a time

One task in progress per project, one agent writing at a time, one working copy. Close it (merged, verified, cleaned up) before opening the next. Parallel reading is cheap; parallel writing creates conflicts and half-finished work.

## 7. Brief and report formats

An agent starts with no context. Give it a [brief](templates/agent-brief.md):

```
GOAL: what the whole effort is for, in one line
TASK: what you do, and what you must not touch
DONE WHEN: a yes/no check and the proof expected
CONTEXT: only the files and facts needed
```

and require the same report back:

```
OUTCOME: done | blocked | redo, one line
EVIDENCE: command or file -> actual result, one line each
NOT VERIFIED: what and why (or "nothing")
RISKS: what could break (or "nothing")
```

## Chapters

- [Research before building](chapters/research.md)
- [Budget and agents](chapters/budget-and-agents.md)
- [Disk hygiene](chapters/disk-hygiene.md)
- [Anti-slop checklist](chapters/anti-slop.md)

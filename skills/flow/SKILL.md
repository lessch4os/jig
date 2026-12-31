---
name: flow
description: Improve the user's own dev-flow skills. "/flow log <text>" records a friction in $FLOW/issues.md. "/flow review" reads the open entries, proposes exact edits to the flow skills as diffs, applies the approved ones and marks them done. Use when the user says flow issue, log this, improve the flow or the skills, review the flow, or after a ticket to collect friction.
---

# flow: log frictions, then fix the skills

Folder: `$FLOW` (`$FLOW` comes from `~/jig/data/env.sh`; start Bash calls with `source ~/jig/data/env.sh;`).

| File | Content |
|---|---|
| `issues.md` | the backlog: one entry per friction, open or done |
| `tickets/<project>/<KEY>.md` | the state of a ticket, used to resume (see `dev-start`) |

The skills are in `~/jig/skills`, part of the local git repo `~/jig`, and linked into `~/.claude/skills`. It tracks only the flow skills: `flow`, `dev-start`, `dev-work`, `dev-mr`, `jira`, plus `init.sh`, `tools/` (scripts that cost no tokens), `docs/`, `examples/`, `agents/` and `tests/`. `data/` is never committed. Project values belong in the project file, not in a skill.

## Entry format (append to the end of `issues.md`)

```
## F-007 | 2026-11-26 | ABC-123 | skill: dev-mr | status: open
What happened: one or two lines, facts only.
Fix proposed: the change to the skill, in one or two lines.
```

The id is the highest existing number plus one, read right before appending, because other sessions log too. When applied, change the status to `done`, and add `Done: <date>, commit <sha>, <what changed>`.

## /flow log <text>

With no text, draft entries from the session, show them, and log the ones the user keeps.

1. Write the entry with the facts of what just happened (a command that failed, a correction from the user, a missing step). Do not blame; say what the skill should have said.
2. Name the skill that should change. If none fits, use `skill: new`.
3. Confirm in one line with the id. Do not stop the current work for it.

Log without being asked when the user corrects how the process works (not the code), when a command from a skill failed and needed a workaround, or when the same step was done by hand twice.

## /flow review

1. Read the open entries. Group them by skill. Merge duplicates and mark entries that repeat (a repeated entry is stronger evidence).
2. For each skill with entries, read its current `SKILL.md` and propose the exact edit as a diff, with the entry ids it fixes. Prefer replacing or tightening text over adding. Say the line count of the file before and after.
3. Show the proposals and wait. The user approves, edits or drops each one.
4. Apply only the approved edits. Then in `~/jig`: `git add` the changed files and commit with `flow: <summary> (F-007, F-008)`. No `Co-Authored-By` trailer. Never push.
5. Mark the entries `done` with the date and commit sha. Entries the user dropped become `status: dropped` with the reason.
6. Report what changed, which entries stay open, and the longest skill file.

## Collect at the end of a ticket

After the MR is created (or when the user says the ticket is finished), draft entries from the session: corrections from the user first, then failed or retried commands, then wrong assumptions. Show the drafts, and log the ones the user keeps.

## Rules

- Only the flow skills and their helper files are edited. Never `settings.json`, permissions, hooks or `CLAUDE.md`, and not the skills managed by other tools (`rex`, `tuios`, `synced`).
- An edit needs a real entry behind it. No improvements by guess.
- Keep each skill short. A skill file over about 150 lines is a signal to split or trim, and the review says so.
- Entries and skill text have no em dash, no secrets, no personal data.
- Never run `git push` or `git reset --hard` in the skills repo. To undo a change, `git revert` it.

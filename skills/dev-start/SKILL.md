---
name: dev-start
description: Start work on a ticket. Input is "TICKET-123 description" (pasted ticket text, the ticket system of the project, or only a description). Creates or resumes the worktree with the user's tools, makes sure the .env files are there, gives the folder, loads the project notes, investigates conventions and installed packages, and ends with a short plan. Use when the user sends a ticket number with a description, or says to start, resume or pick up a ticket.
---

# dev-start: from "TICKET + description" to an approved plan

Nothing is edited until the user approves the plan. After the plan, follow `dev-work`. For the MR, follow `dev-mr`.

## Environment

Start each Bash call that needs the folders with `source ~/jig/data/env.sh;`, followed by the project's `env_setup` when it has one. Shell state does not persist between calls. If `env.sh` is missing, ask the user to run `~/.claude/skills/init.sh`.

| Variable | Folder |
|---|---|
| `$WORKTREES`, `$REPOS_DIR` | worktrees live in `$WORKTREES/<repo>/<branch>`, main checkouts in `$REPOS_DIR` (set it in `~/jig/data/env.sh`) |
| `$MEMORIES` | notes about all repos, index in `README.md` |
| `$TECHNICAL_DESIGNS` | design docs per feature |
| `$PLANS`, `$FLOW` | per ticket: the approved plan `$PLANS/<project>/<KEY>.md`, the state `$FLOW/tickets/<project>/<KEY>.md` |

## Project settings

Everything specific to a project is in one YAML file per repo. Read `~/jig/docs/project-settings.md` for the keys and for a repo that has no file yet.

```bash
bash ~/jig/tools/jig-config.sh -C <repo>    # prints the path, exit 1 when there is none
```

`<project>` in paths is that file's name without `.yaml` (`jig-config.sh -C <repo> name`). Plans and ticket files are kept per project; move one that still lies flat into its project folder when you resume it. Read the file once, at the start. A key that is missing or `none` means the step is skipped, and the report says so. **Never deploy and never merge.** When `deploy.mode` is `auto`, a merge or a push to the base branch needs an explicit `yes` that says it deploys.

## Flow commands

Keep the human turn short. These are the only words needed to move between gates. A free form numbered answer to the plan's open questions is also valid and means "update the plan".

| Command | Meaning | Where it stops |
|---|---|---|
| `start <KEY> [title or description]` | Read, create or resume the worktree, investigate, write the plan | After the plan, before code |
| `start work` | Plan approved, implement with `dev-work` | After checks and review, before the MR |
| `mr` | The work is validated, open the MR with `dev-mr` | At the MR draft |
| `yes` | Approve the one thing currently on hold (MR draft, suggested fix, cleanup) | At the next natural gate |
| `fix` | Act on the reported review thread, failed job or reviewer finding | After the fix is pushed and replied to |
| `check` | Pipeline and open threads, report short, change nothing | Immediately |
| `finish` | Cleanup, only after the MR is merged | After the worktree is removed |

When a command is ambiguous, say which gate is pending and ask for one of these words. Do not guess.

## 1. Read the input

- **Flow:** when the user corrects how the process works, or a command from this skill needs a workaround, run `/flow log` with what happened.

- Repo: the one of the current directory, or the one the user or the ticket names (under `$REPOS_DIR`). If neither gives one, ask. Then read its project file.
- With `ticket.type: jira`: the key is like `ABC-123`; title and details come from the user's message or from the `jira` skill. Never guess ticket details.
- With `ticket.type: none`: the user's description is the ticket, and the key is a short slug of it.
- Branch and folder name: `<KEY>-<kebab-case words of the title>`, three to six words, plain characters only.

## 2. Resume or create the worktree

1. Look first: `ls $WORKTREES/<repo> | grep -i <KEY>`, and read `$FLOW/tickets/<project>/<KEY>.md` if it exists (the saved state). If a worktree exists, do not create another one. Report the path, `git status -sb`, `git log --oneline -5`, how far the branch is behind `origin/<base>` after a fetch, and the MR state (see `dev-mr`). If the MR is open, start its watcher again (`dev-mr`, "watch the MR"). Then continue at step 4.
2. Create with the project's `setup` script (normally `~/jig/tools/new-worktree.sh`), from the repo's main checkout, never by hand. Without a `setup` key, work on a new branch from `origin/<base>` in the main checkout.

   ```bash
   source ~/jig/data/env.sh; <env_setup>
   <setup> <name> [--repo <repo>] [--base-mr <iid>] [<base>]
   ```

   - Without a base argument the script fetches `origin/develop`. For another base, run `git fetch origin <base>` and pass `origin/<base>`.
   - Use `--base-mr <iid>` to stack on an open MR (a ticket that depends on an unmerged one).
   - Use `--dry-run` first for a repo or a base you have not used before.
   - The script copies the ignored `.env` files and runs the `install` command of the project file. The new branch has no upstream on purpose; push with `git push -u origin <name>`.
3. Read `~/jig/tools/new-worktree.md` if the script's behavior is in doubt. It is the source of truth.

**One session per ticket.** Before creating or resuming, take the lock; `dev-work` and `dev-mr` do the same before they change anything:

```bash
bash ~/jig/tools/ticket-lock.sh acquire <project> <KEY>
```

Exit 1 means another running session has this ticket: say which, and stop. Do not remove its lock. It frees itself when that session closes, or with `release` at `finish`.

**The base of a ticket** is the project's `base`, unless the ticket is stacked with `--base-mr`. Right after creating a stacked worktree, record in the ticket file Settings: `base: <parent branch>`, `parent_mr: !<iid>`, `parent_sha: <git rev-parse HEAD>`. Every later `<base>` means the ticket's base.

## 3. Environment files

- List the ignored env files in the main checkout and in the worktree by name (`git -C <repo> ls-files --others --ignored --exclude-standard | grep -E '(^|/)\.env'`), never their contents.
- If the project needs an env file that the main checkout does not have (for example one created in an older worktree), copy it with `cp -p` from the newest sibling worktree that has it. Say which one you copied.
- Never read, print or log `.env` files or secret values. Report names and keys only.

## 4. Name the session and give the handoff

Use one name for the branch, the worktree folder and the Claude session: `<KEY>-<kebab title>`.

Give one compact handoff block with the real values filled in, and nothing else about naming:

    ticket   <KEY>
    repo     <repo>  <git -C <repo> remote get-url origin>
    branch   <name>  on <base>
    worktree $WORKTREES/<repo>/<name>
    session  <name>
    plan     $PLANS/<project>/<KEY>.md

For the Claude Code session name, give the one filled in line: `/rename <name>` for the current session, or `cd "$WORKTREES/<repo>/<name>" && claude -n "<name>"` for a new one. Never edit transcript files. Run every later command from the worktree, not from the main checkout.

## 5. Load context (read only)

1. `$MEMORIES/README.md`: open the capsules that match the project or area. Snapshots can be old; verify what matters against the code.
2. `$TECHNICAL_DESIGNS`: look for a design doc or ticket list of the feature (`ls`, then grep for the key and keywords).
3. The repo's `CLAUDE.md` and `AGENTS.md`.
4. The project's own README and manifest files.
5. If a project note exists (see "Project notes" below), use its env keys, commands and gotchas instead of rediscovering them.

## 6. Investigate

Goal: align with the real conventions before writing anything.

- **Installed first:** use packages that are already in the repo (`package.json`, the lockfile, what neighbours import) before proposing a new dependency. Say which version is installed.
- **Convention order:** the wide convention of the whole repo wins (count it: `grep -rl` of the library or pattern across the repo); among that, follow the closest similar packages (same type and tags, same kind of integration); minor or local conventions only break a tie. Give the evidence as numbers and file paths. Example: library A in 966 files against library B in 58.
- **Neighbours:** read one or two similar projects end to end (structure, errors, logging, tests, README) and the `git log` of how they were added.
- **Projects and targets:** read what the project can run (`notes` in the project file, manifest scripts).
- **Run it, do not only read it:** exercise the exact current behavior through the project's CLI, scripts or targets (sandbox or local, never production). Record what really happens and where docs disagree with it.
- **No changes:** investigation edits nothing, except to copy the env files in step 3.

## 7. Plan, then wait

Give a short plan: what changes and in which files, the conventions chosen with their evidence, what is explicitly out of scope, risks, and open questions. Keep the change minimal.

The plan always has a **Verification** table, written before any code (see `dev-work/verification.md` for the levels):

| Behavior | Level | Exact check and expected result | Not provable here because |
|---|---|---|---|

- Every behavior of the ticket gets a row, with a command or an action that can fail and the result that means "works".
- Mark what cannot be proven in one place (cloud functions, queues, workflows, several services, real env, real data). Those rows use level 3, a deployed dev environment, and name what must be deployed, how it is triggered and where the result is read.
- End with a "Done when" line: the rows that must pass.

Write the plan verbatim to `$PLANS/<project>/<KEY>.md` and the handoff block from step 4 to `$FLOW/tickets/<project>/<KEY>.md`. These two files are the only writes allowed before approval. Tell the user their paths.

Wait for `start work`, or for answers to the open questions. No repo edit and no commit before that.

## 8. Project notes (for the next time)

When something non-obvious was learned about a project, write or update one note in `$MEMORIES`, named `dev-<project>-<part>.md` (older notes keep their names; find them through the index), and add its line to `$MEMORIES/README.md` under "Developer setup per project". Keep it short and use `project-note-template.md` in this skill's folder. Env files: key names only, never values. No em dashes. Update the note when a command or a gotcha changes.

## Ticket state (for resuming)

Keep `$FLOW/tickets/<project>/<KEY>.md` short, with these sections: Where (the step 4 handoff block, plus MR and ticket status), Settings (the resolved values of the project file, its path and its modification time), Pending and next step, Decisions (with the reason), Commands (the ones that work), Findings worth keeping. The plan text itself lives in `$PLANS/<project>/<KEY>.md`, not here. Write the Where block when the plan is produced, fill the rest when it is approved, and update at each milestone (MR created, comments answered, deploy asked) and before a long pause or when the user asks to save state. Later skills and agents read Settings from here; read the YAML again only when it is newer than the time recorded, or when resuming without a ticket file. No secrets, no em dash. At the end of the ticket, offer to collect frictions (`/flow`).

## Finish (optional, only when the user asks)

Cleaning up is never automatic. A branch may wait for approval for days, so ask first and check the MR state:

With `review.type: mr` or `pr`, check the request state; with `none`, check that the branch was pushed and merged.

```bash
source ~/jig/data/env.sh; <env_setup>
bash ~/jig/tools/host.sh -C <repo> view <id> | jq -r .state    # must be "merged"
git -C <repo> worktree remove "$WORKTREES/<repo>/<name>"
git -C <repo> branch -D <name>
bash ~/jig/tools/ticket-lock.sh release <project> <KEY>
```

Warn about uncommitted changes first (`git status`). Never remove a worktree whose MR is not merged unless the user says so.

---
name: dev-work
description: How to implement a change in the user's repos once the plan is approved. Minimal changes, follow the repo's real conventions, test through the real CLI or targets, and run the checks. Use while implementing, fixing or refactoring a ticket, after dev-start.
---

# dev-work: implement with the smallest correct change

Run it from the ticket's worktree (`$WORKTREES/<repo>/<branch>`). It starts when the user says `start work` after the plan in `$PLANS/<project>/<KEY>.md` was approved. If there is no approved plan, go back to `dev-start` and wait. Take the ticket lock first (`dev-start`, "One session per ticket"); if it is held, stop. For the MR, use `dev-mr`. Commands and project rules come from the Settings section of `$FLOW/tickets/<project>/<KEY>.md` (see `dev-start`, "Project settings").

## Rules

- **Minimal:** change only what the ticket needs. Do not refactor, rename, reformat or "improve" code the change does not touch. If a refactor looks necessary, stop and ask, and say what it would cost.
- **Their conventions, not mine:** follow the widest convention of the repo, then the closest similar package (see `dev-start`, step 6). Copy the shape of the neighbour: file layout, errors, logging, config injection, tests, README. No new dependency when an installed one does the job.
- **Project rules:** follow `notes` of the project file and the repo's `CLAUDE.md` / `AGENTS.md`, including how commands may be run (for example one at a time).
- **Types:** type what you send precisely and what you receive loosely, unless the neighbour does it differently. Plain types before a runtime schema library when the sibling code uses plain types.
- **Docs in the change:** a lib or script that changes behavior updates its README in the same change, with only facts that were observed.
- **Comments:** a comment states what the code does or a non-obvious constraint, as a fact in the present tense. No conversational comments ("in some cases X happens, so this prevents X"): that is for the commit message. No comment when a rename or a named function makes the code say it, and no lone comment next to one new enum member or field. Fewer comments than the neighbours, never more.
- **Text:** no em dashes in code comments, docs, commits or messages.
- **Commands for the user:** when handing over commands to run, define a shell function (`ev() { <command> "$@"; }`) and never an unquoted variable holding a command: zsh does not split it.
- **Editing shared files:** edit by exact line or with a replace that asserts one match. Never a global substitution on a shared index or note, and check the diff of a shared file afterwards.
- **Secrets:** never read `.env` files, never print tokens, never log request bodies with personal data.
- **Flow:** when the user corrects how the process works, or a command from this skill needs a workaround, run `/flow log` with what happened.

## Work loop

1. Make one small change.
2. **Run the real thing:** use the project's CLI, script or target against the sandbox or local setup and look at the actual output. Do not assume what an API returns; check it. Compare with docs (swagger, collection) and write down differences.
3. Write the test that fails without the change, then make it pass. Mock the HTTP or system layer, not the logic.
4. Fix at the root. If a test fails, find out why instead of loosening it.

## Verify with the plan's table

The plan has a Verification table. Run each row, in the order of the levels, and record the real result next to it. The levels, the commands and the rules for a deployed environment are in `verification.md` in this folder (local automated, local real, deployed). A row that was not run is reported as not run, never as passed.

## Before saying it is done

From the worktree root, run every command of `checks`, with `{project}` filled in. When several projects or shared libs changed, add `checks_shared`, with `{base}` filled in with the ticket's base. No `checks` key means there is no automated gate: say so.

- Lint warnings count as work to fix.
- Report what was run and the numbers (tests passed, lint warnings), and the result of every row of the Verification table. If something was not run, say it. Never say "should work".
- **Fresh review:** spawn the `diff-reviewer` agent (`~/.claude/agents/diff-reviewer.md`, read-only). Give it only the worktree path, the ticket key and goal, the plan's Verification table and the path of the ticket file, never your conclusions. Its report must name the tree it read (a review of the main checkout reads other tickets' code). Fix the `must fix` and `should fix` findings or say why not, and show the user the rest.
- **Open the worktree for the user:** run `smerge .` from the worktree so the user can look at the changes. `smerge` is on the PATH (Homebrew symlink in `/opt/homebrew/bin`). If it is not found, the app's own binary is `"$HOME/Applications/Sublime Merge.app/Contents/SharedSupport/bin/smerge"`. Do it once the checks pass and again when the review fixes change the diff. Say that you did it.
- Then wait for `mr` (the user's validation) before handing over to `dev-mr`.

## Report

Short: what changed and why, what the real run showed, what is out of scope, what is left. Capture lasting knowledge in a project note (`dev-start`, step 8).

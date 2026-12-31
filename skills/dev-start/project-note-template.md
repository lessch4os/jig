---
name: dev-<project>-<part>
description: One line. How to run and test <project> locally (env keys, targets, CLI, gotchas).
---

# <project> (<repo>, project `<name>`)

Snapshot of YYYY-MM-DD. Verify before acting.

## Where
Path, owner tickets, related capsules and technical designs.

## Env
Key names only, where the file lives, where to get it. Never values.

## Commands
- Check: the `checks` of the project file, with anything special for this project.
- CLI or script: exact command with the main flags.
- Anything that talks to a real system: which host is safe (sandbox) and what is refused.

## Gotchas
What the docs say against what happens, shared local resources (for example one local database for all worktrees), things that only fail in CI.

## Related
Links to other capsules.

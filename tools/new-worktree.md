# new-worktree.sh

Creates a git worktree of a GitLab repo (default: the current one), copies every `.env` file from the main checkout and installs dependencies, so the new folder is ready to run.

```
~/jig/tools/new-worktree.sh <name> [base] [--repo <repo>] [--base-mr <iid>] [--no-install] [--dry-run]
```

| Argument | Meaning |
|---|---|
| `<name>` | Branch and folder name, for example `ABC-123-short-title`. Letters, digits, `.`, `-`, `_` only. The worktree goes in `$WORKTREES/<repo>/<name>` on a new branch with the same name. |
| `[base]` | What to branch from. Default `origin/develop`, fetched first. Pass a branch name to stack on it. A repo that has no `origin/develop` (for example the `main` or `master` repos) is never guessed: the script stops, lists the candidate remote branches and asks you to pass one. |
| `--repo <repo>` | The repo folder under `$REPOS_DIR` (default `~/GitLab`). Default: the repo of the current directory. |
| `--base-mr <iid>` | Stack on the source branch of that GitLab merge request. The script reads the MR with `glab` (project path taken from the repo's `origin`), requires it to be open, fetches its branch and branches from it. Cannot be combined with `[base]`. |
| `--no-install` | Skip the `install` command of the project file. Nothing is installed when the file has no `install` key. |
| `--dry-run` | Print the plan and the `.env` files that would be copied, change nothing (fetches are printed, not run). |

Examples:

```
# fresh branch from the latest develop, in mono
~/jig/tools/new-worktree.sh ABC-123-short-title

# stack on the branch of MR !42
~/jig/tools/new-worktree.sh ABC-123-short-title --base-mr 42

# stack on a branch by name
~/jig/tools/new-worktree.sh ABC-123-short-title ABC-100-parent-branch

# another repo under ~/GitLab (develop is the default base)
~/jig/tools/new-worktree.sh my-change --repo claims

# a repo without develop: pass the base explicitly
~/jig/tools/new-worktree.sh my-change origin/main --repo eks-cluster

# see what it would do
~/jig/tools/new-worktree.sh ABC-123-short-title --dry-run
```

What it does, in order:

1. Checks that `$WORKTREES` is set, that the repo exists, that the folder and the branch do not exist yet, and that the name is plain.
2. Resolves the base. With no base it fetches `origin/develop`; with `--base-mr` it reads the MR from GitLab and fetches its source branch. If a fetch fails it stops: it never branches from a stale base.
3. `git worktree add --no-track -b <name> $WORKTREES/<repo>/<name> <base>`. The new branch has no upstream on purpose: a plain `git push` would otherwise target the base (`develop`). Push with `git push -u origin <name>`.
4. Copies every `.env` and `.env.*` file that git ignores (the real ones, such as `.env`, `apps/services/api-x/.env`, `apps/web/admin/.env`) to the same relative path in the worktree. Tracked files (`.env.default`, `.env.test`) are not copied because the checkout already has them. Contents are never read, only copied. It skips `node_modules`, `.git`, `.nx`, `dist`, `.claude/worktrees`, `tmp` and `.tmp`.
5. Runs the `install` command of the project file in a new worktree. Tokens it needs come from the environment (the project's `env_setup`).
6. Prints the path. It does not change your shell's directory, so `cd` to it.

Environment:

- `WORKTREES` is required (from `~/jig/data/env.sh`).
- `REPOS_DIR` overrides `~/GitLab`.
- `--base-mr` uses the `GITLAB_TOKEN` of the environment; run the project's `env_setup` first if it can be stale.

If GitLab answers with an HTML `403 Forbidden` (to `git fetch` or `glab`), it is most likely a network-level block (VPN or allowlist) and not a bad token (a bad token gives a JSON 401). Check the VPN, then retry.

Removing a worktree later:

```
git -C ~/GitLab/<repo> worktree remove $WORKTREES/<repo>/<name>
git -C ~/GitLab/<repo> branch -D <name>   # only when the branch is merged or abandoned
```

Notes:

- Worktrees share whatever local database the checkouts point to. Only one worktree should run migrations at a time.

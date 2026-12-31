# Project settings

Everything specific to a project is in one YAML file, `~/jig/data/projects/<name>.yaml`, matched by the repo's `origin` remote. Skills say what to do; the file says how.

```bash
bash ~/jig/tools/jig-config.sh -C <repo>    # prints the path, exit 1 when there is none
```

Read the file once, at the start. A key that is missing or `none` means the step is skipped, and the report says so.

| Key | Used for |
|---|---|
| `base`, `setup`, `env_setup` | branch, worktree creation, shell setup |
| `install` | command run in a new worktree, for example `pnpm i --frozen-lockfile`; without it nothing is installed |
| `checks`, `checks_shared` | the commands that must pass; `{project}` is the project that changed, `{base}` the base branch of the ticket |
| `ticket` | `jira` (skill `jira`) or `none` |
| `review`, `commit` | `dev-mr` |
| `pipeline` | `gitlab`, `github`, `none` |
| `deploy` | `manual`, `auto`, `none`, and how to verify |
| `notes` | project rules and traps; follow them like the repo's own rules |

**No file for this repo:** look at `nx.json`, `turbo.json`, the lockfile, `package.json` scripts, `Makefile` and the CI files, and take the default branch from `origin/HEAD`. Show a draft (start from `examples/`) and where each value came from. Ask what cannot be found, `deploy.mode` first; never guess it. Write the file only after the user approves. A command found in an unfamiliar repo is shown before it first runs.

**Rules for every project:** never deploy and never merge. When `deploy.mode` is `auto`, a merge or a push to the base branch needs an explicit `yes` that says it deploys.

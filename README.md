# jig

A ticket-to-merge flow for coding agents: plan, implement, merge request, watch, finish. Skills say what to do; one YAML file per project says how.

Not built: released GitHub backend, OpenCode support, DB/port sandbox.
Not proven: a full ticket-to-merge run on a real ticket (fake-host tests only so far).

## Set up a machine

Copy this into your coding agent:

```text
Set up jig on this machine.
1. If ~/jig does not exist, run: git clone git@github.com:lessch4os/jig.git ~/jig
2. Run ~/jig/init.sh --dry-run, show me what it will do, and wait for my ok.
3. Run ~/jig/init.sh. Tell me which tools it reports missing.
4. Ask where my code checkouts are. If not ~/GitLab, set REPOS_DIR in ~/jig/data/env.sh.
5. Ask which project to set up first. Follow ~/jig/docs/project-settings.md:
   inspect the repo, show me a draft project file, and write it only after I approve.
6. Check that ~/jig/tools/jig-config.sh -C <repo> prints that file, then tell me
   to start a new session so the skills load.
```

By hand: clone to `~/jig`, run `./init.sh`, add a project file from `examples/`.

## Daily use

`start <KEY or description>` > `start work` > `mr` > `yes` > `finish`. In between: `fix`, `check`. `/flow log` records friction, `/flow review` improves the skills.

## Folders

| Folder | Content |
|---|---|
| `skills/`, `agents/` | what the agent reads, linked into `~/.claude` |
| `tools/` | scripts that run without using the model; `host.sh` is the only door to GitLab or GitHub |
| `docs/`, `examples/` | project file keys and samples |
| `tests/` | watcher scenarios: `bash tests/watch.test.sh` |
| `data/` | this machine only, ignored by git: project files, plans, ticket state, notes, `env.sh` |

`data/` can hold employer details. Do not copy it to another machine, and note that `git clean -x` deletes it.

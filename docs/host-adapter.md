# The code host adapter

`tools/host.sh [-C <repo>] <command>` is the only way the flow talks to GitLab or GitHub. Backends live in `tools/host/<host>.sh`. Today: `gitlab`, `github`.

## Contract

Every command prints JSON (except `me` and `job-log`, plain text) and exits non-zero with a message on failure.

| Command | Output |
|---|---|
| `me` | the user name |
| `view <id>` | `{id, state: open\|merged\|closed, sha, title, url, draft, source, target, assignees, reviewers, labels, squash, delete_branch, auto_merge, conflicts}` |
| `merged [n]` | `[{id, title, url, description}]` |
| `create --source --target --title --body-file [--reviewer] [--squash] [--delete-branch]` | `{id, url}` |
| `update <id> [--target] [--body-file]` | host output |
| `threads <id>` | `[{thread, resolvable, resolved, notes: [{id, author, body, system, updated_at, resolvable, resolved, file, line}]}]` |
| `reply <id> <thread> <body>`, `comment <id> <body>` | `{id}` |
| `push <id> [sha]` | `{sha, at}` of the latest push; empty until the host has `sha` |
| `pipeline <id> [since]` | `{id, url, status: running\|success\|failed\|canceled\|skipped\|manual}`; empty when there is none |
| `failed-jobs <pipeline>` | `[{id, name, stage, url}]`, without jobs allowed to fail |
| `job-log <job>` | plain text, no colour codes |

## GitHub backend

`tools/host/github.sh` uses `gh` and needs `review.type: pr` in the project file. It resolves the target `owner/repo` from `review.repo` (or `origin`) and the hostname from `origin`, with `JIG_REPO` and `JIG_HOSTNAME` as overrides. Points that differ from GitLab:

- Comments come in three kinds: review threads, reviews and issue comments. All are returned as threads. Review threads carry `prrt:<node-id>` so `reply` can post into the thread through GraphQL; other comments share the `issue` thread and get an issue comment reply.
- The resolved state of a review thread is only in the GraphQL API.
- `push` reads the head commit's `pushedDate` through GraphQL.
- Checks come as check runs and commit statuses. `pipeline` folds them into one status for the head commit and uses its SHA as the pipeline id for `failed-jobs`.
- `squash` and `delete-branch` come from the repo settings (`allow_squash_merge`, `delete_branch_on_merge`); `create` ignores those flags because GitHub sets them at merge time.
- Scenarios with a fake `gh` are in `tests/host.test.sh`.

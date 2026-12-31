# Verification levels

Choose the lowest level that really proves the behavior, and go up when it cannot. Say in the plan which level each behavior needs and why.

## Level 1: local, automated

Unit and integration tests with the HTTP or system layer mocked, plus the project checks.

Run the `checks` of the project file from the worktree root.

Proves logic and contracts. Does not prove that the real system behaves like the mock.

## Level 2: local, real

- **CLI or script** of the project against a sandbox or local resource. Read the actual output. Compare with the docs and write down differences.
- **Web pages:** drive a real browser. The project `notes` say which tool and which shared local resources (database, ports) need care.

Proves behavior with real input and output on one machine. Does not prove cloud wiring (IAM, queues, step functions, triggers, env config).

## Level 3: deployed environment

Use it for what cannot be proven in one place: cloud functions, queues, workflows, flows across several services, anything that needs the real env and real resources. Also when running locally is not possible.

What to do depends on `deploy` in the project file; `deploy.verify` says where and how to check.

| `deploy.mode` | Steps |
|---|---|
| `manual` | The user deploys. Say exactly what must be deployed (project and stack or function, branch, pushed commit, config or env values), then wait |
| `auto` | The merge or push deploys. Say so before asking for `yes`, then check after it |
| `none` | There is no level 3; mark those rows not run |

Rules:

- **Never deploy** and never touch production.
- **Before checking, confirm the deployed version** is the expected commit. Say what you relied on.
- **Record:** which commit was deployed, the ids used, what was observed, and what test data was created and must be cleaned.
- **After:** say what stays deployed and whether it needs to be reverted or redeployed from the base branch.

Proves the real wiring. Slow and shared, so do the cheaper levels first and use this to confirm.

## The table in the plan and in the report

| Behavior | Level | Check and expected result | Result (filled in during work) |
|---|---|---|---|

Every row ends as passed, failed or not run, with the evidence (command and output summary, execution id, log line). "Not run" has a reason.

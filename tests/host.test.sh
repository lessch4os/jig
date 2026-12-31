#!/usr/bin/env bash
# Contract tests of tools/host.sh with a fake glab. No network.
T=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$T"' EXIT
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export JIG_HOME="$T/data" JIG_HOST=gitlab JIG_PROJECT_ID=1
mkdir -p "$T/bin" "$JIG_HOME/projects"
cat >"$T/bin/glab" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >>"$CALLS"
case "$1 $2" in
  "mr create") echo "Created: https://example.com/acme/x/-/merge_requests/42" ;;
  "api user") echo '{"username":"me"}' ;;
  "api -X") echo '{"id":5}' ;;
  *"/merge_requests/3") echo '{"iid":3,"state":"opened","source_branch":"parent","target_branch":"develop","title":"t","web_url":"u","assignees":[{"username":"me"}]}' ;;
  *"/pipelines?"*) echo '[{"id":1,"status":"pending","source":"merge_request_event","web_url":"u","created_at":"2026-01-01T10:00:00.000Z"},{"id":2,"status":"success","source":"push","web_url":"u","created_at":"2026-01-01T11:00:00.000Z"}]' ;;
esac
STUB
chmod +x "$T/bin/glab"
export CALLS="$T/calls"
pass=0 fail=0
host() { PATH="$T/bin:$PATH" bash "$ROOT/tools/host.sh" "$@"; }
check() { if eval "$2"; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

check "view normalizes the state" '[[ $(host view 3 | jq -r "[.state,.source,.target,.assignees[0]]|join(\" \")") == "open parent develop me" ]]'
echo "body text" >"$T/body"
out=$(host create --source b --target develop --title "T x" --body-file "$T/body" --squash --delete-branch)
check "create returns id and url" '[[ $(jq -r .id <<<"$out") == 42 ]]'
check "create passes the flags" 'grep -qx -- --squash-before-merge "$CALLS" && grep -qx -- --remove-source-branch "$CALLS" && grep -qx "body text" "$CALLS" && grep -qx "T x" "$CALLS"'
: >"$CALLS"; host reply 3 abc "@someone done" >/dev/null
check "reply sends a leading @ as text" 'grep -qx -- -f "$CALLS" && grep -qx "body=@someone done" "$CALLS" && ! grep -qx -- -F "$CALLS"'
check "pipeline skips branch pipelines, maps pending" '[[ $(host pipeline 3 | jq -r "[.id,.status]|join(\" \")") == "1 running" ]]'
check "pipeline older than since is nothing" '[[ -z $(host pipeline 3 2026-01-02T00:00:00.000Z) ]]'
check "unknown command fails" '! host nope >/dev/null 2>&1'
check "a host without backend fails" '! JIG_HOST=unknown host view 3 >/dev/null 2>&1'

git init -q -b develop "$T/repos/x"; git -C "$T/repos/x" -c user.email=t@t -c user.name=t commit -q --allow-empty -m i
git -C "$T/repos/x" remote add origin "$T/origin.git"; git init -q --bare "$T/origin.git"; git -C "$T/repos/x" push -q origin develop develop:parent
out=$(PATH="$T/bin:$PATH" REPOS_DIR="$T/repos" WORKTREES="$T/wt" bash "$ROOT/tools/new-worktree.sh" child --repo x --base-mr 3 2>&1)
check "stacked worktree reads the parent through host.sh" '[[ "$out" == *"branch parent"* && -d "$T/wt/x/child" ]]'
echo "passed $pass failed $fail"
((fail == 0))

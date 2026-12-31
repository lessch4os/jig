#!/usr/bin/env bash
# Contract tests of tools/host.sh with the GitHub backend and a fake gh. No network.
T=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$T"' EXIT
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export JIG_HOME="$T/data" JIG_HOST=github JIG_REPO=acme/x JIG_HOSTNAME=github.com FIX="$T/fix"
mkdir -p "$T/bin" "$JIG_HOME/projects" "$FIX"
cat >"$T/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >>"$CALLS"
if [[ "$1 $2" == "pr create" ]]; then echo "Created: https://github.com/acme/x/pull/42"; exit; fi
if [[ "$1 $2" == "pr edit" ]]; then echo "Edited https://github.com/acme/x/pull/3"; exit; fi
endpoint=""; method=GET
for ((i = 1; i <= $#; i++)); do
  case "${!i}" in
    repos/*|graphql|user) endpoint=${!i} ;;
    -X) j=$((i + 1)); method=${!j} ;;
  esac
done
if [[ "$endpoint" == graphql ]]; then
  for a in "$@"; do
    case "$a" in
      query=*pushedDate*) cat "$FIX/push.json"; exit ;;
      query=*reviewThreads*) cat "$FIX/threads.json"; exit ;;
      query=*addPullRequestReviewThreadReply*) echo '{"data":{"addPullRequestReviewThreadReply":{"comment":{"databaseId":77}}}}'; exit ;;
    esac
  done
fi
if [[ "$method" == POST ]]; then echo '{"id":55}'; exit; fi
case "$endpoint" in
  "repos/acme/x") echo '{"allow_squash_merge":true,"delete_branch_on_merge":false}' ;;
  "repos/acme/x/pulls/3") cat "$FIX/pr.json" ;;
  "repos/acme/x/pulls?state=closed"*) cat "$FIX/merged.json" ;;
  "repos/acme/x/issues/3/comments"*) cat "$FIX/comments.json" ;;
  "repos/acme/x/commits/aaaa1111/check-runs"*) cat "$FIX/runs.json" ;;
  "repos/acme/x/commits/aaaa1111/statuses"*) cat "$FIX/statuses.json" ;;
  "repos/acme/x/check-runs/101") cat "$FIX/log.json" ;;
  "user") echo '{"login":"me"}' ;;
esac
STUB
chmod +x "$T/bin/gh"
export CALLS="$T/calls"

cat >"$FIX/pr.json" <<'JSON'
{"number":3,"state":"open","merged":false,"head":{"sha":"aaaa1111","ref":"feat"},
 "base":{"ref":"main"},"title":"T","html_url":"https://github.com/acme/x/pull/3",
 "draft":false,"assignees":[{"login":"me"}],"requested_reviewers":[{"login":"rev"}],
 "labels":[{"name":"bug"}],"auto_merge":null,"mergeable":true}
JSON
cat >"$FIX/merged.json" <<'JSON'
[{"number":2,"title":"Old","html_url":"u2","merged_at":"2026-01-01T00:00:00Z","body":"desc"},
 {"number":1,"title":"Open","html_url":"u1","merged_at":null}]
JSON
cat >"$FIX/threads.json" <<'JSON'
{"data":{"repository":{"pullRequest":{
 "reviewThreads":{"nodes":[{"id":"PRRT_1","isResolved":false,"comments":{"nodes":[
   {"databaseId":10,"author":{"login":"bot"},"body":"inline","updatedAt":"2026-01-01T10:05:00Z",
    "path":"a.ts","line":7,"originalLine":7}]}}]},
 "reviews":{"nodes":[{"databaseId":11,"author":{"login":"rev"},"body":"please fix","updatedAt":"2026-01-01T10:06:00Z"}]}
}}}}
JSON
echo '[{"id":12,"user":{"login":"colleague"},"body":"hello","updated_at":"2026-01-01T10:07:00Z"}]' >"$FIX/comments.json"
echo '{"data":{"repository":{"pullRequest":{"commits":{"nodes":[{"commit":{"oid":"aaaa1111","pushedDate":"2026-01-01T10:00:00Z"}}]}}}}}' >"$FIX/push.json"
cat >"$FIX/runs.json" <<'JSON'
{"total_count":2,"check_runs":[
 {"id":101,"name":"test","status":"completed","conclusion":"failure","html_url":"u101","created_at":"2026-01-01T10:01:00Z"},
 {"id":102,"name":"lint","status":"completed","conclusion":"success","html_url":"u102","created_at":"2026-01-01T10:01:00Z"}]}
JSON
echo '[{"id":200,"state":"success","context":"ci","created_at":"2026-01-01T10:01:00Z"}]' >"$FIX/statuses.json"
cat >"$FIX/log.json" <<'JSON'
{"output":{"text":"\u001b[31mERROR: test failed\u001b[0m\n"}}
JSON

pass=0 fail=0
host() { PATH="$T/bin:$PATH" bash "$ROOT/tools/host.sh" "$@"; }
check() { if eval "$2"; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

check "me returns the login" '[[ $(host me) == me ]]'
check "view normalizes the PR" '[[ $(host view 3 | jq -r "[.id,.state,.sha,.source,.target,.assignees[0],.reviewers[0],.squash,.delete_branch,.labels[0]]|join(\" \")") == "3 open aaaa1111 feat main me rev true false bug" ]]'
check "merged keeps only merged PRs" '[[ $(host merged | jq -r "map(.id)|join(\",\")") == 2 ]]'
echo "body text" >"$T/body"
out=$(host create --source feat --target main --title "T x" --body-file "$T/body" --reviewer rev --squash --delete-branch)
check "create returns id and url" '[[ $(jq -r "[.id,.url]|join(\" \")" <<<"$out") == "42 https://github.com/acme/x/pull/42" ]]'
check "create passes the flags" 'grep -qx -- --head "$CALLS" && grep -qx "feat" "$CALLS" && grep -qx -- --base "$CALLS" && grep -qx -- --reviewer "$CALLS" && grep -qx "rev" "$CALLS" && grep -qx -- --assignee "$CALLS" && grep -qx "@me" "$CALLS" && grep -qxF "$T/body" "$CALLS" && ! grep -qx -- --squash "$CALLS"'
: >"$CALLS"; host update 3 --target develop --body-file "$T/body" >/dev/null
check "update uses edit" 'grep -qx "edit" "$CALLS" && grep -qx "develop" "$CALLS" && grep -qxF "$T/body" "$CALLS"'
check "threads folds review threads, reviews and comments" '[[ $(host threads 3 | jq -r "[.[] | \"\\(.thread) \\(([.notes[].author]|join(\",\")))\"]|join(\" \")") == "prrt:PRRT_1 bot issue rev issue colleague" ]]'
check "review thread keeps file, line and resolved" '[[ $(host threads 3 | jq -r "[.[0].resolvable,.[0].resolved,.[0].notes[0].file,.[0].notes[0].line]|join(\" \")") == "true false a.ts 7" ]]'
: >"$CALLS"; out=$(host reply 3 prrt:PRRT_1 "@someone done")
check "reply into a review thread uses GraphQL" '[[ $out == *"77"* ]] && grep -qx -- -f "$CALLS" && grep -qx "body=@someone done" "$CALLS" && grep -qx "threadId=PRRT_1" "$CALLS"'
: >"$CALLS"; out=$(host reply 3 issue "@someone done")
check "reply on a plain comment posts an issue comment" '[[ $out == *"55"* ]] && grep -qx "body=@someone done" "$CALLS" && ! grep -qx -- -F "$CALLS"'
: >"$CALLS"; host comment 3 "@all check" >/dev/null
check "comment sends the text as is" 'grep -qxF "repos/acme/x/issues/3/comments" "$CALLS" && grep -qx "body=@all check" "$CALLS"'
check "push returns the head commit time" '[[ $(host push 3 | jq -r "[.sha,.at]|join(\" \")") == "aaaa1111 2026-01-01T10:00:00Z" ]]'
check "push waits for the requested sha" '[[ -z $(host push 3 deadbeef) ]]'
check "pipeline folds check runs and statuses" '[[ $(host pipeline 3 | jq -r "[.id,.status]|join(\" \")") == "aaaa1111 failed" ]]'
cp "$FIX/runs.json" "$FIX/runs.bak"
echo '{"total_count":1,"check_runs":[{"id":102,"name":"lint","status":"completed","conclusion":"success","html_url":"u102","created_at":"2026-01-01T10:01:00Z"}]}' >"$FIX/runs.json"
check "pipeline is success when checks pass" '[[ $(host pipeline 3 | jq -r .status) == success ]]'
echo '{"total_count":1,"check_runs":[{"id":102,"name":"lint","status":"in_progress","conclusion":null,"html_url":"u102","created_at":"2026-01-01T10:01:00Z"}]}' >"$FIX/runs.json"
check "pipeline is running while a check is in progress" '[[ $(host pipeline 3 | jq -r .status) == running ]]'
check "pipeline older than since is nothing" '[[ -z $(host pipeline 3 2026-01-02T00:00:00Z) ]]'
echo '{"total_count":1,"check_runs":[{"id":102,"name":"lint","status":"completed","conclusion":"success","html_url":"u102","created_at":null,"completed_at":"2026-01-01T10:01:00Z"}]}' >"$FIX/runs.json"
check "pipeline falls back to completed_at" '[[ $(host pipeline 3 2026-01-01T10:00:00Z | jq -r .status) == success ]]'
mv "$FIX/runs.bak" "$FIX/runs.json"
check "failed-jobs lists only failed checks" '[[ $(host failed-jobs aaaa1111 | jq -r "[.[] | .id, .name]|join(\" \")") == "101 test" ]]'
check "job-log strips colour codes" '[[ $(host job-log 101) == "ERROR: test failed" ]]'
check "unknown command fails" '! host nope >/dev/null 2>&1'
echo "passed $pass failed $fail"
((fail == 0))

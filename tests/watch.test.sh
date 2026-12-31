#!/usr/bin/env bash
# Scenario tests of dev-mr/watch.sh with a fake glab and made-up data. No network.
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
W="$(cd "$(dirname "$0")/.." && pwd)/tools/watch.sh"
mkdir -p "$T/bin"
cat >"$T/bin/glab" <<'STUB'
#!/usr/bin/env bash
[[ -f "$FIX/down" ]] && { echo "502 bad gateway" >&2; exit 1; }
case "$2" in
  user) echo '{"username":"me"}' ;;
  */versions) cat "$FIX/versions.json" ;;
  */discussions*) cat "$FIX/discussions.json" ;;
  */merge_requests/*/pipelines*) cat "$FIX/pipelines.json" ;;
  */pipelines/*/jobs*) cat "$FIX/jobs.json" ;;
  */trace) printf '\033[31mERROR: test failed\033[0m\n' ;;
  */merge_requests/*) cat "$FIX/mr.json" ;;
esac
STUB
chmod +x "$T/bin/glab"
pass=0 fail=0
fresh() { # an open MR with a green pipeline, a bot summary and no open comments
  export FIX="$T/$1" WATCH_STATE_DIR="$T/$1/state" WATCH_BOT=bot WATCH_PIPELINE=gitlab WATCH_PROJECT=1
  mkdir -p "$FIX"
  echo '{"state":"opened"}' >"$FIX/mr.json"
  echo '[{"created_at":"2026-01-01T10:00:00.000Z","head_commit_sha":"aaaa1111"}]' >"$FIX/versions.json"
  echo '[{"id":1,"status":"success","source":"merge_request_event","web_url":"u","created_at":"2026-01-01T10:00:02.000Z"}]' >"$FIX/pipelines.json"
  echo '[{"id":"s","notes":[{"id":100,"system":false,"author":{"username":"bot"},"resolvable":false,"body":"summary","updated_at":"2026-01-01T10:03:00.000Z","position":null}]}]' >"$FIX/discussions.json"
  echo '[]' >"$FIX/jobs.json"
}
edit() { jq "$2" "$FIX/$1.json" >"$FIX/tmp" && mv "$FIX/tmp" "$FIX/$1.json"; }
note() { # id author resolvable resolved
  edit discussions ". + [{id:\"d$1\",notes:[{id:$1,system:false,author:{username:\"$2\"},resolvable:$3,resolved:$4,body:\"text\",updated_at:\"2026-01-01T11:00:00.000Z\",position:null}]}]"
}
check() { # name, jq condition on the output, args of watch.sh
  local name=$1 cond=$2 out; shift 2
  out=$(PATH="$T/bin:$PATH" WATCH_INTERVAL=1 WATCH_TIMEOUT="${TO:-2}" bash "$W" 7 "$@")
  if jq -e "$cond" <<<"$out" >/dev/null 2>&1; then pass=$((pass + 1)); echo "ok   $name"; else fail=$((fail + 1)); echo "FAIL $name: $out"; fi
}

fresh merged; edit mr '.state="merged"';   check "merged MR" '.state=="mr_closed" and .mr_state=="merged"'
fresh green;                               check "green, bot reviewed" '.state=="green" and .bot_reviewed'
                                           check "green with matching sha" '.state=="green"' --sha aaaa
                                           check "sha not in GitLab yet" '.state=="timeout"' --sha deadbeef
fresh stale; edit versions '.+[{created_at:"2026-01-02T09:00:00.000Z",head_commit_sha:"bbbb2222"}]'
                                           check "old green after a push" '.state=="timeout"' --sha bbbb
fresh bot; note 1 bot true false;          check "bot inline comment" '.state=="new_comments" and .comments[0].bot'
                                           check "same comment not repeated" '.state=="green"'
           note 2 colleague false null;    check "plain human comment" '.state=="new_comments" and .comments[0].note==2'
fresh own; note 3 me true false;           check "own reply ignored" '.state=="green"'
fresh done; note 4 colleague true true;    check "resolved thread ignored" '.state=="green"'
fresh failed; echo '[{"id":9,"name":"test","stage":"test","web_url":"u","allow_failure":false}]' >"$FIX/jobs.json"; edit pipelines 'map(.status="running")'
                                           check "failed job while running" '.state=="job_failed" and .first_job_log=="ERROR: test failed"'
                                           check "seen job, still running" '.state=="timeout"'
        edit pipelines 'map(.status="failed")'; check "seen job, pipeline failed" '.state=="pipeline_final"'
fresh allowed; echo '[{"id":8,"name":"o","stage":"x","web_url":"u","allow_failure":true}]' >"$FIX/jobs.json"
                                           check "allowed failure ignored" '.state=="green"'
fresh cancel; edit pipelines 'map(.status="canceled")'; check "canceled pipeline" '.state=="pipeline_final"'
fresh nobot; echo '[]' >"$FIX/discussions.json"
                                           WATCH_BOT_WAIT=999999999 check "green waits for the bot" '.state=="timeout"'
                                           WATCH_BOT_WAIT=0 check "green after the bot wait" '.state=="green" and (.bot_reviewed|not)'
fresh down; touch "$FIX/down";             TO=30 check "GitLab down" '.state=="error" and (.message|test("502"))'
fresh nopipe; export WATCH_PIPELINE=none; echo '[]' >"$FIX/pipelines.json"
                                           check "no pipeline, bot reviewed" '.state=="green" and .pipeline==null'
fresh nobotnopipe; export WATCH_PIPELINE=none WATCH_BOT=none; echo '[]' >"$FIX/discussions.json"
                                           check "no pipeline, no bot: waits" '.state=="timeout"'
           note 5 colleague false null;    check "no pipeline, no bot: comment" '.state=="new_comments"'
fresh botnone; export WATCH_BOT=none; echo '[]' >"$FIX/discussions.json"
                                           check "no bot: green at once" '.state=="green" and (.bot_reviewed|not)'
fresh named; git init -q "$T/proj"; git -C "$T/proj" remote add origin https://example.com/acme/proj.git
mkdir -p "$T/conf/projects"; echo "match: example.com/acme/proj" >"$T/conf/projects/shop.yaml"
note 6 colleague false null
(cd "$T/proj" && JIG_HOME="$T/conf" PATH="$T/bin:$PATH" WATCH_INTERVAL=1 WATCH_TIMEOUT=1 bash "$W" 7 >/dev/null)
if [[ -f "$WATCH_STATE_DIR/shop-7.json" ]]; then pass=$((pass + 1)); echo "ok   seen file carries the project name"; else fail=$((fail + 1)); echo "FAIL seen file name: $(ls "$WATCH_STATE_DIR")"; fi
echo "passed $pass failed $fail"
((fail == 0))

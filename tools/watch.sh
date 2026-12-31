#!/usr/bin/env bash
# Waits until a merge request needs attention, then prints one JSON object and exits.
# Read only: it asks the code host through host.sh and writes only its own "seen" file.
#
# Usage: watch.sh <mr-iid> [--sha <pushed commit>]
#   --sha   trust pipeline results only once the MR has this commit (pass it after a push)
#
# States: new_comments, job_failed, pipeline_final, green, mr_closed, timeout, error, already_watched
# Run it inside the repo. Project id, review bot and pipeline come from the project file
# (jig-config.sh); WATCH_PROJECT, WATCH_BOT and WATCH_PIPELINE override them.
# Env: WATCH_INTERVAL (60), WATCH_TIMEOUT (3600), WATCH_BOT_WAIT (600), in seconds.
#      WATCH_STATE_DIR ($FLOW/watch).
set -uo pipefail

usage() { echo "usage: watch.sh <mr-iid> [--sha <commit>]" >&2; exit 2; }

IID="${1:-}"
[[ "$IID" =~ ^[0-9]+$ ]] || usage
shift
SHA=""
while (($#)); do
  case "$1" in
    --sha) SHA="${2:-}"; [[ -n "$SHA" ]] || usage; shift 2 ;;
    *) usage ;;
  esac
done

INTERVAL="${WATCH_INTERVAL:-60}"
TIMEOUT="${WATCH_TIMEOUT:-3600}"
BOT_WAIT="${WATCH_BOT_WAIT:-600}"
HERE="$(cd "$(dirname "$0")" && pwd -P)"
config() { bash "$HERE/jig-config.sh" "$1" 2>/dev/null; }
BOT="${WATCH_BOT:-$(config review.bot || echo none)}"
PIPELINE="${WATCH_PIPELINE:-$(config pipeline || echo gitlab)}"
[[ -z "${WATCH_PROJECT:-}" ]] || export JIG_PROJECT_ID="$WATCH_PROJECT"
STATE_DIR="${WATCH_STATE_DIR:-$FLOW/watch}"
# MR numbers repeat across projects, so the file carries the project name.
SEEN="$STATE_DIR/$(config name || echo unknown)-$IID.json"

mkdir -p "$STATE_DIR" || exit 1
[[ -s "$SEEN" ]] || echo '{"notes":[],"jobs":[]}' >"$SEEN"
ERR=$(mktemp) || exit 1
PIDFILE="${SEEN%.json}.pid"
trap 'rm -f "$ERR"' EXIT
# Two watchers on one MR would report, and answer, everything twice.
if ! (set -o noclobber; echo $$ >"$PIDFILE") 2>/dev/null; then
  other=$(cat "$PIDFILE" 2>/dev/null)
  if [[ -n "$other" ]] && ps -p "$other" -o command= 2>/dev/null | grep -q 'watch\.sh'; then
    jq -cn --argjson iid "$IID" --argjson pid "$other" '{state: "already_watched", mr: $iid, pid: $pid}'
    exit 0
  fi
  echo $$ >"$PIDFILE" # left over by a watcher that was killed
fi
trap 'rm -f "$ERR" "$PIDFILE"' EXIT

host() { bash "$HERE/host.sh" "$@" 2>"$ERR"; }

emit() { # state, extra JSON object
  jq -cn --arg state "$1" --argjson iid "$IID" --argjson extra "${2:-{\}}" \
    '{state: $state, mr: $iid} + $extra'
  exit 0
}

remember() { # key, JSON array of ids
  jq --arg k "$1" --argjson ids "$2" '.[$k] = (.[$k] + $ids | unique)' "$SEEN" >"$SEEN.tmp" &&
    mv "$SEEN.tmp" "$SEEN"
}

# Emits green once the bot has reviewed this push, or has had BOT_WAIT to do it.
bot_verdict() { # base JSON, discussions, push time
  local bot_at waited
  [[ "$BOT" == "none" ]] && emit green "$(jq -c '. + {bot_reviewed: false}' <<<"$1")"
  # The bot edits its summary note on a new review, so compare the edit time with the push.
  bot_at=$(jq -r --arg bot "$BOT" --arg since "$3" '
    def t: sub("\\.[0-9]+"; "") | fromdateiso8601;
    [ .[].notes[] | select(.author == $bot and (.updated_at | t) >= ($since | t)) ] | length' \
    <<<"$2") || return 2
  waited=$(jq -rn --arg since "$3" 'now - ($since | sub("\\.[0-9]+"; "") | fromdateiso8601) | floor')
  if ((bot_at > 0 || waited >= BOT_WAIT)); then
    emit green "$(jq -c --argjson seen "$((bot_at > 0))" '. + {bot_reviewed: ($seen == 1)}' <<<"$1")"
  fi
  return 1
}

# Prints the result and returns 0, or returns 1 to keep waiting. Returns 2 on a failed call.
poll() {
  local mr threads push pipeline jobs fresh state status pushed_at

  mr=$(host view "$IID") || return 2
  state=$(jq -er .state <<<"$mr") || return 2
  [[ "$state" == "open" ]] || emit mr_closed "$(jq -c '{mr_state: .state}' <<<"$mr")"

  threads=$(host threads "$IID") || return 2
  # New notes from others: open review threads and plain comments.
  fresh=$(jq -c --arg me "$ME" --arg bot "$BOT" --slurpfile seen "$SEEN" '
    [ .[] | .thread as $thread | .notes[]
      | select(.system | not)
      | select(.author != $me)
      | select((.resolvable and .resolved) | not)
      | select((.author == $bot and (.resolvable | not)) | not)
      | select(.id as $id | $seen[0].notes | index($id) | not)
      | {thread: $thread, note: .id, author, bot: (.author == $bot), file, line, body: .body[0:600]} ]' \
    <<<"$threads") || return 2
  if [[ "$fresh" != "[]" ]]; then
    remember notes "$(jq -c 'map(.note)' <<<"$fresh")"
    emit new_comments "$(jq -c '{comments: .}' <<<"$fresh")"
  fi

  # Until the host has the pushed commit, any pipeline result belongs to the previous push.
  push=$(host push "$IID" "$SHA") || return 2
  pushed_at=$(jq -r '.at // empty' <<<"$push")
  [[ -n "$pushed_at" ]] || return 1

  if [[ "$PIPELINE" == "none" ]]; then
    # Comments are all there is to watch. Without a bot there is nothing to call green.
    [[ "$BOT" == "none" ]] && return 1
    bot_verdict '{"pipeline":null}' "$threads" "$pushed_at"
    return $?
  fi

  pipeline=$(host pipeline "$IID" "$pushed_at") || return 2
  [[ -n "$pipeline" ]] || return 1
  status=$(jq -r .status <<<"$pipeline")
  LAST=$(jq -c '{pipeline: .}' <<<"$pipeline")

  jobs=$(host failed-jobs "$(jq -r .id <<<"$pipeline")") || return 2
  if [[ $(jq --slurpfile seen "$SEEN" '[.[] | select(.id as $id | $seen[0].jobs | index($id) | not)] | length' <<<"$jobs") -gt 0 ]]; then
    local log
    log=$(host job-log "$(jq -r '.[0].id' <<<"$jobs")" | tail -n 30)
    remember jobs "$(jq -c 'map(.id)' <<<"$jobs")"
    emit job_failed "$(jq -c --argjson jobs "$jobs" --arg log "$log" '. + {jobs: $jobs, first_job_log: $log}' <<<"$LAST")"
  fi

  case "$status" in
    failed | canceled | skipped | manual)
      emit pipeline_final "$(jq -c --argjson jobs "$jobs" '. + {jobs: $jobs}' <<<"$LAST")"
      ;;
    success)
      bot_verdict "$LAST" "$threads" "$pushed_at"
      return $?
      ;;
  esac
  return 1
}

ME=""
LAST='{}'
failures=0
deadline=$((SECONDS + TIMEOUT))
while :; do
  [[ -n "$ME" ]] || ME=$(host me)
  if [[ -n "$ME" ]]; then
    # emit exits inside this shell, so poll must not run in a subshell
    poll
    rc=$?
  else
    rc=2
  fi
  if ((rc == 2)); then
    ((failures += 1))
    ((failures < 5)) || emit error "$(jq -cn --arg m "$(tail -n 3 "$ERR")" '{message: $m}')"
  else
    failures=0
  fi
  ((SECONDS < deadline)) || emit timeout "$LAST"
  sleep "$INTERVAL"
done

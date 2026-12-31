#!/usr/bin/env bash
# One session per ticket. The lock frees itself when the owning agent process ends.
# Usage: ticket-lock.sh acquire|release|status <project> <KEY>
# Exit 1: another running session holds the ticket.
# The owner is the agent process: JIG_OWNER_PID, else CLAUDE_PID, else the closest claude or opencode parent.
set -uo pipefail
[[ $# -eq 3 ]] || { echo "usage: ticket-lock.sh acquire|release|status <project> <KEY>" >&2; exit 2; }
action=$1 project=$2 key=$3
[[ "$project$key" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "ticket-lock: plain names only" >&2; exit 2; }
DIR="${FLOW:-$HOME/flow}/locks/$project"
LOCK="$DIR/$key.lock"

owner_pid() {
  if [[ -n "${JIG_OWNER_PID:-${CLAUDE_PID:-}}" ]]; then echo "${JIG_OWNER_PID:-$CLAUDE_PID}"; return; fi
  local p=$PPID
  while [[ "$p" -gt 1 ]]; do
    case "$(basename "$(ps -o comm= -p "$p")")" in claude | opencode) echo "$p"; return ;; esac
    p=$(ps -o ppid= -p "$p" | tr -d ' ')
  done
  return 1
}
me=$(owner_pid) || { echo "ticket-lock: cannot tell which agent process this is, set JIG_OWNER_PID" >&2; exit 2; }

holder() { [[ -f "$LOCK" ]] && head -n 1 "$LOCK"; }
held_by_other() {
  local pid; pid=$(holder) || return 1
  [[ -n "$pid" && "$pid" != "$me" ]] && kill -0 "$pid" 2>/dev/null
}
describe() { echo "held by process $(holder): $(sed -n 2p "$LOCK")"; }
write() { printf '%s\n%s since %s\n' "$me" "$PWD" "$(date '+%Y-%m-%d %H:%M')"; }

case "$action" in
  status)
    if held_by_other; then describe; exit 1; fi
    if [[ "$(holder)" == "$me" ]]; then echo "held by this session"; else echo "free"; fi ;;
  acquire)
    mkdir -p "$DIR" || exit 2
    # noclobber makes the creation atomic: of two sessions, one wins
    if (set -o noclobber; write >"$LOCK") 2>/dev/null; then echo "locked"; exit 0; fi
    if held_by_other; then echo "ticket-lock: $project/$key is $(describe)" >&2; exit 1; fi
    write >"$LOCK"; echo "locked" ;;
  release)
    if held_by_other; then echo "ticket-lock: $project/$key is $(describe)" >&2; exit 1; fi
    rm -f "$LOCK"; echo "released" ;;
  *) echo "usage: ticket-lock.sh acquire|release|status <project> <KEY>" >&2; exit 2 ;;
esac

#!/usr/bin/env bash
# One interface to the code host. The skills and the watcher call this, never glab or gh.
# Usage: host.sh [-C <repo dir>] <command> [args]     commands and output shapes: docs/host-adapter.md
# The backend comes from review.type of the project file: mr = gitlab, pr = github.
# JIG_HOST overrides it.
set -uo pipefail

DIR=.
if [[ "${1:-}" == "-C" ]]; then DIR="${2:?-C needs a folder}"; shift 2; fi
HERE="$(cd "$(dirname "$0")" && pwd -P)"
config() { bash "$HERE/jig-config.sh" -C "$DIR" "$1" 2>/dev/null; }

HOST="${JIG_HOST:-}"
if [[ -z "$HOST" ]]; then
  case "$(config review.type || echo mr)" in
    mr) HOST=gitlab ;;
    pr) HOST=github ;;
    *) echo "host.sh: review.type is not mr or pr, there is no code host to talk to" >&2; exit 2 ;;
  esac
fi
[[ -f "$HERE/host/$HOST.sh" ]] || { echo "host.sh: the $HOST backend does not exist yet (docs/host-adapter.md)" >&2; exit 2; }
[[ $# -gt 0 ]] || { echo "usage: host.sh [-C <dir>] <command> [args]" >&2; exit 2; }

cd "$DIR" || exit 2
# shellcheck disable=SC1090
source "$HERE/host/$HOST.sh"
command=${1//-/_}
shift
declare -F "host_$command" >/dev/null || { echo "host.sh: unknown command for $HOST" >&2; exit 2; }
"host_$command" "$@"

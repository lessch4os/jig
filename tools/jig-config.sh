#!/usr/bin/env bash
# Finds the project file of a git repo by its origin remote, and reads single values from it.
# Usage: jig-config.sh [-C <dir>]              print the path of the project file
#        jig-config.sh [-C <dir>] <key>        print a value, for example base
#        jig-config.sh [-C <dir>] <sec>.<key>  for example review.project_id
#        jig-config.sh [-C <dir>] name         the project name: the file name without .yaml,
#                                               or the folder of the main checkout when there is none
# Exit 1: no project file (or no value). Exit 2: two files match.
set -uo pipefail

DIR=.
if [[ "${1:-}" == "-C" ]]; then DIR="$2"; shift 2; fi
PROJECTS="${JIG_HOME:-$HOME/jig/data}/projects"

normalize() { # any remote form to host/path
  sed -E 's#^[a-z+]+://##; s#^[^/@]+@##; s#^([^/:]+):[0-9]+/#\1/#; s#^([^/:]+):#\1/#; s#\.git/?$##; s#/$##'
}
clean() { sed -E 's/^[[:space:]]+//; s/[[:space:]]+#.*$//; s/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'\''(.*)'\''$/\1/'; }

value() { # file, key or section.key
  awk -v want="$2" '
    BEGIN { n = split(want, w, "."); }
    /^[^[:space:]#]/ { split($0, a, ":"); section = a[1];
      if (n == 1 && section == w[1]) { sub(/^[^:]*:/, ""); print; exit } next }
    n == 2 && section == w[1] && $0 ~ "^  " w[2] ":" { sub(/^[^:]*:/, ""); print; exit }
  ' "$1" | clean
}

remote=$(git -C "$DIR" remote get-url origin 2>/dev/null | normalize)
[[ -n "$remote" ]] || exit 1
found=""
for f in "$PROJECTS"/*.yaml; do
  [[ -f "$f" ]] || continue
  if [[ "$(value "$f" match | normalize)" == "$remote" ]]; then
    [[ -z "$found" ]] || { echo "jig-config: $found and $f both match $remote" >&2; exit 2; }
    found="$f"
  fi
done
if [[ "${1:-}" == "name" ]]; then
  if [[ -n "$found" ]]; then basename "$found" .yaml; exit 0; fi
  common=$(git -C "$DIR" rev-parse --path-format=absolute --git-common-dir) || exit 1
  basename "$(dirname "$common")"
  exit 0
fi
[[ -n "$found" ]] || exit 1
if [[ -z "${1:-}" ]]; then echo "$found"; exit 0; fi
out=$(value "$found" "$1")
[[ -n "$out" ]] || exit 1
echo "$out"

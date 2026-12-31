#!/usr/bin/env bash
# Sets up jig on this machine. Safe to run again: it never overwrites an existing file.
# Usage: init.sh [--dry-run] [--no-rc] [--rc <file>]
# A folder variable that is already set (WORKTREES, PLANS, FLOW, MEMORIES, TECHNICAL_DESIGNS,
# REPOS_DIR) is kept, and data/ gets a link to it.
set -euo pipefail

DRY=0 NO_RC=0 RC=""
while (($#)); do
  case "$1" in
    --dry-run) DRY=1 ;;
    --no-rc) NO_RC=1 ;;
    --rc) RC="${2:?--rc needs a file}"; shift ;;
    *) echo "usage: init.sh [--dry-run] [--no-rc] [--rc <file>]" >&2; exit 2 ;;
  esac
  shift
done

SRC="$(cd "$(dirname "$0")" && pwd -P)"
[[ "$SRC" -ef "$HOME/jig" ]] || { echo "init.sh: clone this repo to ~/jig, the skills use that path (found $SRC)" >&2; exit 1; }
DATA="$SRC/data"
SKILLS="$HOME/.claude/skills"
AGENTS="$HOME/.claude/agents"
MARK="# jig: variables"

say() { if ((DRY)); then echo "[dry-run] $*"; else echo "$*"; fi; }
run() { ((DRY)) || "$@"; }

for tool in git jq; do command -v "$tool" >/dev/null || { echo "init.sh: $tool is required, install it first" >&2; exit 1; }; done
command -v glab >/dev/null || say "note: glab is missing, needed only for GitLab projects"

run mkdir -p "$DATA/projects" "$SKILLS" "$AGENTS"

folder() { # variable, default
  local name=$1 default=$2 value
  value="${!name:-$default}"
  printf -v "$name" '%s' "$value"
  run mkdir -p "$value"
  # A folder that lives elsewhere is linked, so data/ shows everything. Code checkouts are not data.
  local here="$DATA/$(basename "$default")"
  if [[ "$name" != WORKTREES && "$value" != "$here" && ! -e "$here" ]]; then
    say "link $here -> $value"
    run ln -s "$value" "$here"
  fi
}
folder PLANS "$DATA/plans"
folder FLOW "$DATA/flow"
folder MEMORIES "$DATA/memories"
folder TECHNICAL_DESIGNS "$DATA/technical-designs"
folder WORKTREES "$HOME/worktrees"
# REPOS_DIR is left empty for the user to set in env.sh (or before sourcing it).
REPOS_DIR="${REPOS_DIR:-}"
run mkdir -p "$FLOW/tickets" "$FLOW/watch"

if [[ -e "$DATA/env.sh" ]]; then
  say "keep $DATA/env.sh"
else
  say "write $DATA/env.sh"
  if ((!DRY)); then
    {
      echo "# jig folders on this machine. A value set before this file is sourced wins."
      for name in PLANS FLOW MEMORIES TECHNICAL_DESIGNS WORKTREES REPOS_DIR; do
        if [[ "$name" == REPOS_DIR ]]; then
          printf 'export %s="${%s:-}"\n' "$name" "$name"
        else
          printf 'export %s="${%s:-%s}"\n' "$name" "$name" "${!name}"
        fi
      done
    } >"$DATA/env.sh"
  fi
fi

seed() { # file, content
  if [[ -e "$1" ]]; then return; fi
  say "create $1"
  if ((!DRY)); then printf '%s\n' "$2" >"$1"; fi
}
seed "$FLOW/issues.md" "# Flow issues

Frictions of the dev flow. Read and applied by the flow skill."
seed "$MEMORIES/README.md" "# Notes about projects

One file per topic, one line per file here.

## Developer setup per project"

if ((NO_RC)); then
  say "shell rc not touched (--no-rc)"
else
  if [[ -z "$RC" ]]; then
    case "$(basename "${SHELL:-}")" in
      zsh) RC="$HOME/.zshrc" ;;
      bash)
        if [[ "$(uname)" != Darwin ]]; then RC="$HOME/.bashrc"
        elif [[ ! -f "$HOME/.bash_profile" && -f "$HOME/.profile" ]]; then RC="$HOME/.profile"
        else RC="$HOME/.bash_profile"; fi ;;
      *) echo "init.sh: unknown shell '${SHELL:-}', pass --rc <file>" >&2; exit 1 ;;
    esac
  fi
  if [[ -f "$RC" ]] && grep -qF "$MARK" "$RC"; then
    say "$RC already sources env.sh"
  else
    say "add one source line to $RC"
    if ((!DRY)); then
      [[ -f "$RC" ]] && cp -p "$RC" "$RC.jig-bak"
      printf '\n%s\n[ -f "%s" ] && . "%s"\n' "$MARK" "$DATA/env.sh" "$DATA/env.sh" >>"$RC"
    fi
  fi
fi

link() { # source, destination
  if [[ -e "$2" && "$1" -ef "$2" ]]; then
    say "ok $2"
  elif [[ -e "$2" || -L "$2" ]]; then
    say "kept $2 (it already exists and is not from $SRC)"
  else
    say "link $2 -> $1"
    run ln -s "$1" "$2"
  fi
}
for s in dev-start dev-work dev-mr flow jira; do link "$SRC/skills/$s" "$SKILLS/$s"; done
link "$SRC/agents/diff-reviewer.md" "$AGENTS/diff-reviewer.md"

say "done. Project files go in $DATA/projects/, examples in $SRC/examples/"

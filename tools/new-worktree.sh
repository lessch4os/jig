#!/usr/bin/env bash
# Create a git worktree of a GitLab repo (default: the current one) in $WORKTREES/<repo>/<name>, copy every ignored .env
# file from the main checkout into it, and install dependencies. See README.md in this folder.
set -euo pipefail

usage() {
  cat <<'E'
Usage: new-worktree.sh <name> [base] [--repo <repo>] [--base-mr <iid>] [--no-install] [--dry-run]

  <name>            Branch and folder name, e.g. ABC-123-short-title. The worktree goes in
                    $WORKTREES/<repo>/<name> on a new branch with that name.
  [base]            What to branch from. Default: origin/develop (fetched first). A repo without
                    origin/develop must be given a base; the script lists the candidates.
  --repo <repo>     Repo folder under $REPOS_DIR (default ~/GitLab). Default: the repo of the current directory.
  --base-mr <iid>   Stack on the source branch of this GitLab merge request (read with glab, then fetched).
                    Cannot be combined with [base].
  --no-install      Skip the `install` command of the project file.
  --dry-run         Print what would happen (including the .env files to copy) and change nothing.

Environment: WORKTREES (required). REPOS_DIR overrides ~/GitLab. Tokens that the install command needs come
from the environment (the project's env_setup). --base-mr needs the code host CLI authenticated and reads the token from the environment.
E
}

NAME=""
BASE=""
REPO_NAME=""
BASE_MR=""
INSTALL=1
DRY=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --no-install) INSTALL=0; shift ;;
    --dry-run) DRY=1; shift ;;
    --repo) REPO_NAME="${2:?--repo needs a value}"; shift 2 ;;
    --base-mr) BASE_MR="${2:?--base-mr needs an MR number}"; shift 2 ;;
    -*) echo "unknown option: $1" >&2; usage >&2; exit 64 ;;
    *)
      if [[ -z "$NAME" ]]; then NAME="$1"
      elif [[ -z "$BASE" ]]; then BASE="$1"
      else echo "too many arguments" >&2; usage >&2; exit 64; fi
      shift
      ;;
  esac
done

fail() { echo "new-worktree: $*" >&2; exit 1; }
run() { if [[ "$DRY" == 1 ]]; then echo "[dry-run] $*"; else "$@"; fi; }

[[ -n "$NAME" ]] || { usage >&2; exit 64; }
[[ "$NAME" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || fail "name '$NAME' must be letters, digits, dot, dash or underscore (no slashes)"
if [[ -z "$REPO_NAME" ]]; then
  # The main checkout of the current repo, also when called from one of its worktrees.
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || fail "not inside a git repo; pass --repo"
  REPO_NAME="$(basename "$(dirname "$common")")"
fi
[[ "$REPO_NAME" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || fail "repo '$REPO_NAME' is not a plain folder name"
[[ -z "$BASE" || -z "$BASE_MR" ]] || fail "use either [base] or --base-mr, not both"
[[ -z "$BASE_MR" || "$BASE_MR" =~ ^[0-9]+$ ]] || fail "--base-mr needs a number, got '$BASE_MR'"
[[ -n "${WORKTREES:-}" ]] || fail "WORKTREES is not set (run init.sh, or export it)"

REPO="${REPOS_DIR:-$HOME/GitLab}/$REPO_NAME"
[[ -d "$REPO/.git" ]] || fail "repo not found at $REPO (set REPOS_DIR or pass --repo)"

TARGET="$WORKTREES/$REPO_NAME/$NAME"
EXISTING=0
if [[ -e "$TARGET" ]]; then
  if git -C "$REPO" worktree list --porcelain | grep -Fqx "worktree $TARGET"; then
    echo "new-worktree: $TARGET already exists; reusing it and refreshing .env files"
    EXISTING=1
  else
    fail "$TARGET already exists but is not a git worktree"
  fi
fi
if [[ "$EXISTING" == 0 ]] && git -C "$REPO" show-ref --verify --quiet "refs/heads/$NAME"; then
  fail "branch '$NAME' already exists; pick another name or add the worktree for it by hand"
fi

if [[ "$EXISTING" == 0 ]]; then
# A stale base is never used: stop when a fetch fails (a dry run only prints the fetch).
fetch() {
  if [[ "$DRY" == 1 ]]; then echo "[dry-run] git fetch origin $1"; return 0; fi
  echo "Fetching origin/$1"
  git -C "$REPO" fetch origin "$1" || fail "fetch failed; fix the connection or auth and retry"
}

if [[ -n "$BASE_MR" ]]; then
  # host.sh picks GitLab or GitHub from the project file; the token comes from the environment.
  mr_json="$(bash "$(dirname "$(readlink -f "$0")")/host.sh" -C "$REPO" view "$BASE_MR")" \
    || fail "could not read MR !$BASE_MR of $REPO_NAME"
  mr_state="$(jq -r .state <<<"$mr_json")"
  mr_branch="$(jq -r .source <<<"$mr_json")"
  mr_title="$(jq -r .title <<<"$mr_json")"
  [[ "$mr_state" == "open" ]] || fail "MR !$BASE_MR is $mr_state; branch from develop instead (omit --base-mr)"
  echo "Base: MR !$BASE_MR '$mr_title' (branch $mr_branch)"
  fetch "$mr_branch"
  BASE="origin/$mr_branch"
elif [[ -z "$BASE" ]]; then
  # The default base is always origin/develop. A repo without it must be told its base explicitly.
  if ! git -C "$REPO" show-ref --verify --quiet refs/remotes/origin/develop; then
    echo "new-worktree: $REPO_NAME has no origin/develop. Pass the base branch as the second argument." >&2
    echo "Candidates (remote branches as of the last fetch, newest first; * = the repo's default branch):" >&2
    default_branch="$(git -C "$REPO" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)"
    git -C "$REPO" for-each-ref --sort=-committerdate --count=20 \
      --format='%(refname:short)|%(committerdate:short)' refs/remotes/origin \
      | grep -v -e '^origin|' -e '^origin/HEAD|' \
      | while IFS='|' read -r ref date; do
          mark=" "; [[ "$ref" == "$default_branch" ]] && mark="*"
          printf '  %s %-40s %s\n' "$mark" "$ref" "$date" >&2
        done
    echo "Example: new-worktree.sh $NAME ${default_branch:-origin/<branch>} --repo $REPO_NAME" >&2
    exit 64
  fi
  BASE="origin/develop"
  fetch develop
fi
git -C "$REPO" rev-parse --verify --quiet "$BASE^{commit}" >/dev/null || fail "base '$BASE' not found"

echo "Creating worktree $TARGET on new branch $NAME from $BASE ($(git -C "$REPO" rev-parse --short "$BASE"))"
run mkdir -p "$WORKTREES/$REPO_NAME"
# --no-track: the new branch must not get an upstream, or a plain `git push` would target the base (develop).
run git -C "$REPO" worktree add --no-track -b "$NAME" "$TARGET" "$BASE"
fi

# Ignored (untracked) .env files only: tracked templates such as .env.default come with the checkout.
# Contents are never read, only copied.
COPIED=0
while IFS= read -r rel; do
  rel="${rel#./}"
  if git -C "$REPO" check-ignore -q -- "$rel"; then
    echo "  env: $rel"
    if [[ "$DRY" == 0 ]]; then
      mkdir -p "$TARGET/$(dirname "$rel")"
      cp -p "$REPO/$rel" "$TARGET/$rel"
    fi
    COPIED=$((COPIED + 1))
  fi
done < <(cd "$REPO" && find . \
  \( -name node_modules -o -name .git -o -name .nx -o -name dist -o -path ./.claude/worktrees -o -path ./tmp -o -path ./.tmp \) -prune \
  -o -type f \( -name '.env' -o -name '.env.*' \) -print | sort)
echo "Env files copied: $COPIED"

if [[ "$INSTALL" == 1 && "$EXISTING" == 1 ]]; then
  echo "Skipping dependency install for an existing worktree"
fi
if [[ "$INSTALL" == 1 && "$EXISTING" == 0 ]]; then
  # The install command belongs to the project file (key `install`), never guessed here.
  INSTALL_CMD="$(bash "$(dirname "$(readlink -f "$0")")/jig-config.sh" -C "$REPO" install 2>/dev/null || true)"
  if [[ -z "$INSTALL_CMD" || "$INSTALL_CMD" == "none" ]]; then
    echo "No install command in the project file; dependencies not installed"
  elif [[ "$DRY" == 1 ]]; then
    echo "[dry-run] (cd $TARGET && $INSTALL_CMD)"
  else
    echo "Installing dependencies ($INSTALL_CMD)"
    (cd "$TARGET" && bash -c "$INSTALL_CMD") || fail "install failed in $TARGET; the worktree exists, run it there again"
  fi
fi

echo
echo "Ready: $TARGET"
echo "  cd \"$TARGET\""
echo "  push with: git push -u origin $NAME"

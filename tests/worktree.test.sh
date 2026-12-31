#!/usr/bin/env bash
# Tests of tools/new-worktree.sh and tools/jig-config.sh in throwaway repos. No network.
T=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$T"' EXIT
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export JIG_HOME="$T/data" REPOS_DIR="$T/repos" WORKTREES="$T/wt"
mkdir -p "$JIG_HOME/projects" "$REPOS_DIR"
pass=0 fail=0
check() { if eval "$2"; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
repo() { # name
  git init -q -b develop "$REPOS_DIR/$1"
  git -C "$REPOS_DIR/$1" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
  git -C "$REPOS_DIR/$1" remote add origin "https://example.com/acme/$1.git"
}
make() { bash "$ROOT/tools/new-worktree.sh" "$2" develop --repo "$1" 2>&1; }

repo alpha; repo beta; repo gamma
printf 'match: example.com/acme/alpha\ninstall: touch installed.txt\n' >"$JIG_HOME/projects/first.yaml"
printf 'match: example.com/acme/beta\ninstall: none\n' >"$JIG_HOME/projects/beta.yaml"

make alpha a-1 >/dev/null; check "install command of the project runs" '[[ -f "$WORKTREES/alpha/a-1/installed.txt" ]]'
bash "$ROOT/tools/new-worktree.sh" a-2 develop --repo alpha --no-install >/dev/null 2>&1
check "--no-install skips it" '[[ -d "$WORKTREES/alpha/a-2" && ! -f "$WORKTREES/alpha/a-2/installed.txt" ]]'
out=$(make beta b-1); check "install: none" '[[ "$out" == *"No install command"* ]]'
touch "$REPOS_DIR/gamma/pnpm-lock.yaml"
out=$(make gamma g-1); check "no project file: nothing guessed from the lockfile" '[[ "$out" == *"No install command"* ]]'
sed -i.bak 's/touch installed.txt/false/' "$JIG_HOME/projects/first.yaml"; rm "$JIG_HOME/projects/first.yaml.bak"
make alpha a-3 >/dev/null; check "a failing install fails the script" '[[ $? -ne 0 && -d "$WORKTREES/alpha/a-3" ]]'
C="$ROOT/tools/jig-config.sh"
check "name comes from the project file" '[[ "$(bash "$C" -C "$REPOS_DIR/alpha" name)" == first ]]'
check "name from a linked worktree" '[[ "$(bash "$C" -C "$WORKTREES/alpha/a-1" name)" == first ]]'
check "name without a project file" '[[ "$(bash "$C" -C "$WORKTREES/gamma/g-1" name)" == gamma ]]'
echo "passed $pass failed $fail"
((fail == 0))

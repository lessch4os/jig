#!/usr/bin/env bash
# Tests of tools/ticket-lock.sh and of the one-watcher rule of tools/watch.sh. No network.
T=$(mktemp -d); trap 'kill $A $B 2>/dev/null; rm -rf "$T"' EXIT
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export FLOW="$T/flow"
sleep 60 & A=$!
sleep 60 & B=$!
pass=0 fail=0
check() { if [[ "$2" == "$3" ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1: got $2, want $3"; fi; }
lock() { JIG_OWNER_PID=$1 bash "$ROOT/tools/ticket-lock.sh" "$2" shop "${3:-T-1}" >/dev/null 2>&1; echo $?; }

check "first session takes it" "$(lock $A acquire)" 0
check "same session again" "$(lock $A acquire)" 0
check "second session is refused" "$(lock $B acquire)" 1
check "second session cannot release it" "$(lock $B release)" 1
check "another ticket is free" "$(lock $B acquire T-2)" 0
kill $A; wait $A 2>/dev/null
check "free once the owner has ended" "$(lock $B acquire)" 0
check "owner releases" "$(lock $B release)" 0
for i in 1 2 3 4 5 6; do (sleep 5 & echo "$(JIG_OWNER_PID=$! bash "$ROOT/tools/ticket-lock.sh" acquire shop R-1 >/dev/null 2>&1; echo $?)" >"$T/race.$i") & done; wait $(jobs -p | grep -v -x "$B") 2>/dev/null
check "of six at once, one wins" "$(cat "$T"/race.* | grep -c '^0$')" 1

mkdir -p "$T/bin" "$T/state"; printf '#!/usr/bin/env bash\ncase "$2" in user) echo "{\\"username\\":\\"me\\"}";; *) sleep 4; exit 1;; esac\n' >"$T/bin/glab"; chmod +x "$T/bin/glab"
watch() { PATH="$T/bin:$PATH" WATCH_STATE_DIR="$T/state" WATCH_PROJECT=1 WATCH_BOT=none WATCH_INTERVAL=1 WATCH_TIMEOUT=3 bash "$ROOT/tools/watch.sh" 7; }
watch >"$T/one" & W=$!; sleep 1
check "second watcher of an MR stands down" "$(watch | jq -r .state)" already_watched
wait $W
check "watcher removes its pid file" "$(ls "$T/state" | grep -c '\.pid$')" 0
echo 999999 >"$T/state/$(ls "$T/state" | head -1 | sed 's/\.json$//').pid"
check "a dead watcher does not block" "$(watch | jq -r .state)" timeout
echo "passed $pass failed $fail"
((fail == 0))

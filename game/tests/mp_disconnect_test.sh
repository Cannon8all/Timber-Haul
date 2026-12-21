#!/usr/bin/env bash
# M3.4 two-process headless test: session robustness (no softlock). A client
# joins, hauls wood into the shared pool, then drops. The server must remove
# the player cleanly, keep the shared goal, and stay alive for the whole
# window. Set GODOT to your Godot 4.8 binary; prints PASS/FAIL.
set -u
GODOT="${GODOT:-godot}"
DIR="$(cd "$(dirname "$0")/.." && pwd)"          # .../game
SRV_LOG="$(mktemp)"
CLI_LOG="$(mktemp)"

"$GODOT" --headless --path "$DIR" res://scenes/mp_server.tscn >"$SRV_LOG" 2>&1 &
SRV=$!
sleep 2
"$GODOT" --headless --path "$DIR" res://scenes/mp_client.tscn >"$CLI_LOG" 2>&1
CLI_EXIT=$?
wait $SRV
SRV_EXIT=$?

OK=1
grep -q "SERVER player left"            "$SRV_LOG" || OK=0   # drop handled cleanly
grep -q "shared_wood_persists=10"       "$SRV_LOG" || OK=0   # goal survived the drop
grep -q "SERVER final roster=0 shared_wood=10" "$SRV_LOG" || OK=0  # session alive, goal kept
[ "$SRV_EXIT" = "0" ] || OK=0                                # server never crashed
[ "$CLI_EXIT" = "0" ] || OK=0

rm -f "$SRV_LOG" "$CLI_LOG"
if [ "$OK" = "1" ]; then
    echo "[mp] === M3.4 disconnect verdict: PASS ==="
    exit 0
else
    echo "[mp] === M3.4 disconnect verdict: FAIL ==="
    exit 2
fi
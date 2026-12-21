#!/usr/bin/env bash
# M3.3 two-process headless test: a client joins the co-op session and hauls
# wood into the shared pool over real ENet; the server is authoritative, sums
# it, and broadcasts the new total back to the client. Set GODOT to your Godot
# 4.8 binary; prints PASS/FAIL.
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
grep -q "SERVER haul:"              "$SRV_LOG" || OK=0   # server accepted the haul
grep -q "total=10"                 "$SRV_LOG" || OK=0   # shared pool summed to 10
grep -q "CLIENT wood_sync total=10" "$CLI_LOG" || OK=0   # broadcast returned
[ "$SRV_EXIT" = "0" ] || OK=0
[ "$CLI_EXIT" = "0" ] || OK=0

rm -f "$SRV_LOG" "$CLI_LOG"
if [ "$OK" = "1" ]; then
    echo "[mp] === M3.3 economy verdict: PASS ==="
    exit 0
else
    echo "[mp] === M3.3 economy verdict: FAIL ==="
    exit 2
fi
#!/usr/bin/env bash
# M3.2 two-process headless test. An ENet server holds the authoritative co-op
# session (coop_session.gd); a separate client process connects over real
# localhost networking and joins via RPC. This is real multiplayer plumbing,
# not a simulation. Set GODOT to your Godot 4.8 binary; prints PASS/FAIL.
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
grep -q "SERVER final roster=1" "$SRV_LOG" || OK=0     # client joined the session
grep -q "CLIENT join rpc sent"  "$CLI_LOG" || OK=0     # client reached the server
[ "$SRV_EXIT" = "0" ] || OK=0
[ "$CLI_EXIT" = "0" ] || OK=0

rm -f "$SRV_LOG" "$CLI_LOG"
if [ "$OK" = "1" ]; then
    echo "[mp] === M3.2 two-process verdict: PASS ==="
    exit 0
else
    echo "[mp] === M3.2 two-process verdict: FAIL ==="
    exit 2
fi
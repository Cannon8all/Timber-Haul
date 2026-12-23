#!/usr/bin/env bash
# Phase 8.1/8.4 — the real thing over the network: a host process and a
# client process, each a full game scene, talking ENet over localhost.
# Joins, hauls into the shared pool, and the client drops cleanly.
set -u
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.."
TIMBER_COOP=host timeout -s KILL 90 "$GODOT" --headless --path . res://scenes/game.tscn \
    > /tmp/coop_host.log 2>&1 &
HOST_PID=$!
for i in $(seq 1 60); do
    grep -q "HOST_LISTENING" /tmp/coop_host.log && break
    sleep 0.5
done
if ! grep -q "HOST_LISTENING" /tmp/coop_host.log; then
    echo "FAIL: host never listened"; kill -9 $HOST_PID 2>/dev/null; exit 1
fi
TIMBER_COOP=join:127.0.0.1 TIMBER_COOP_HAUL=3 \
    timeout -s KILL 60 "$GODOT" --headless --path . res://scenes/game.tscn \
    > /tmp/coop_client.log 2>&1 &
CLIENT_PID=$!
for i in $(seq 1 40); do
    grep -q "CLIENT joined" /tmp/coop_client.log && break
    sleep 0.5
done
if ! grep -q "CLIENT joined" /tmp/coop_client.log; then
    echo "FAIL: client never joined"; kill -9 $HOST_PID $CLIENT_PID 2>/dev/null; exit 1
fi
for i in $(seq 1 20); do
    grep -q "HOST haul" /tmp/coop_host.log && break
    sleep 0.5
done
for i in $(seq 1 20); do
    grep -q "mark for pid" /tmp/coop_host.log && grep -q "mark for pid" /tmp/coop_client.log && break
    sleep 0.5
done
kill -9 $CLIENT_PID 2>/dev/null
for i in $(seq 1 20); do
    grep -q "HOST left" /tmp/coop_host.log && break
    sleep 0.5
done
kill -9 $HOST_PID 2>/dev/null
ok=1
grep -q "HOST join" /tmp/coop_host.log || { echo "FAIL: join not on host"; ok=0; }
grep -q "HOST haul sender=.* total=3" /tmp/coop_host.log || { echo "FAIL: shared total never applied"; ok=0; }
grep -q "WOOD total=3" /tmp/coop_client.log || { echo "FAIL: total never broadcast to client"; ok=0; }
grep -q "HOST left roster=1" /tmp/coop_host.log || { echo "FAIL: drop not cleaned"; ok=0; }
grep -q "mark for pid" /tmp/coop_host.log || { echo "FAIL: host never saw the partner"; ok=0; }
grep -q "mark for pid" /tmp/coop_client.log || { echo "FAIL: client never saw the host"; ok=0; }
[ "$ok" = "1" ] && echo "mp_coop_game_test: PASS" || exit 1

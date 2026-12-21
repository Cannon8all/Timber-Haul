# Timber Haul — M3 Plan (Multiplayer co-op)

M3 turns the solo loop into 1–6 player co-op. Godot 4.8 ENet over localhost is
the transport; a headless two-process probe confirmed a server and client can
connect, so real networking is buildable and testable here. Design rule from
M1/M2 still holds: **no softlocks** — a dropped player never bricks the session
and the shared goal survives.

## Increments

### M3.1 — Co-op session model
Authoritative shared state for 1–6 players: a player roster and a **shared wood
pool** every player contributes to. Transport-agnostic (the server holds the
authoritative instance; single-player is just one player). Caps at 6, rejects
overflow, and a player leaving shrinks the roster without losing the shared
goal. Headless single-process test.
- Check: 6 join, 7th rejected; shared wood accrues from all and broadcasts;
  leaving keeps the pool; hauling as a non-player is ignored.

### M3.2 — ENet network foundation
Host/join over ENet: a server holds the `coop_session`, clients connect and join
the roster; a client can leave. Verified with a **headless two-process test**
(server process + client process) proving real networking, not a simulation.
- Check: client connects, joins, server roster shows the player; disconnect
  removes them; session stays alive.

### M3.3 — Networked co-op economy
Clients haul wood via RPC → server adds to the shared pool → broadcasts to all
clients. The co-op goal is genuinely shared across the network.
- Check: two clients haul, server pool sums both, all clients see the total.

### M3.4 — Session management
Lobby / host-join ergonomics: 1–6 players, reconnect after a drop, session
persists. (Biggest increment; may land as design + partial implementation.)

## Definition of done (M3)
M3.1–M3.3 pass their headless checks with no regressions in the M1/M2 suite; a
server and clients connect over real ENet and share a wood pool. M4 (content &
polish) follows.
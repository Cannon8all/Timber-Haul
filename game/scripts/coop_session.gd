extends Node
## M3.1 — the co-op session: authoritative shared state for 1-6 players.
## Holds the player roster and the shared wood pool every player contributes
## to. Transport-agnostic: the server holds the authoritative instance and
## signals broadcast changes; single-player is just one player. A dropped
## player shrinks the roster but never loses the shared goal (no softlock).

signal player_joined(id: int, player_name: String)
signal player_left(id: int)
signal wood_changed(shared: int)

const MAX_PLAYERS := 6

var players: Dictionary = {}      # id -> { "name": String }
var shared_wood := 0
var next_id := 1


## Add a player. Returns their id, or -1 if the session is full.
func join(player_name: String) -> int:
    if players.size() >= MAX_PLAYERS:
        return -1
    var id := next_id
    next_id += 1
    players[id] = {"name": player_name}
    player_joined.emit(id, player_name)
    return id


func leave(id: int) -> void:
    if players.has(id):
        players.erase(id)
        player_left.emit(id)


## A player delivers wood to the shared co-op pool.
func haul_wood(id: int, amount: int) -> void:
    if amount <= 0 or not players.has(id):
        return
    shared_wood += amount
    wood_changed.emit(shared_wood)


func player_count() -> int:
    return players.size()


func is_full() -> bool:
    return players.size() >= MAX_PLAYERS
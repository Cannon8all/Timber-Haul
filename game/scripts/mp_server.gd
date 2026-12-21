extends Node
## M3.2 — ENet host: holds the authoritative co-op session and accepts players
## over the network via an RPC. Verified headless with a two-process test
## (this server process + a client process talking over localhost).

const PORT := 7778

var session: Node
var peer := ENetMultiplayerPeer.new()
var peer_to_coop := {}      # network peer id -> coop_session player id
var t := 0.0


func _ready() -> void:
    session = Node.new()
    session.set_script(load("res://scripts/coop_session.gd"))
    add_child(session)
    var err := peer.create_server(PORT)
    print("[mp] SERVER create_server err=", err, " (0=ok)")
    multiplayer.multiplayer_peer = peer
    multiplayer.peer_connected.connect(_on_peer_connected)
    multiplayer.peer_disconnected.connect(_on_peer_disconnected)
    print("[mp] SERVER_LISTENING")


func _on_peer_connected(id: int) -> void:
    print("[mp] SERVER peer_connected id=", id)


func _on_peer_disconnected(id: int) -> void:
    print("[mp] SERVER peer_disconnected id=", id)
    # A dropped player leaves the roster cleanly; the session and the shared
    # goal survive (no softlock). Remaining players keep playing.
    if peer_to_coop.has(id):
        var coop_id := int(peer_to_coop[id])
        peer_to_coop.erase(id)
        session.leave(coop_id)
        print("[mp] SERVER player left: roster=", int(session.player_count()), \
            " shared_wood_persists=", int(session.shared_wood))


## Any peer may ask to join; the server is authoritative for the roster.
@rpc("any_peer")
func request_join(player_name: String) -> void:
    var sender := multiplayer.get_remote_sender_id()
    var pid := int(session.join(player_name))
    peer_to_coop[sender] = pid
    print("[mp] SERVER join: sender=", sender, " name=", player_name, \
        " assigned=", pid, " roster=", int(session.player_count()))


## A joined peer hauls wood into the shared co-op pool; the server is
## authoritative, then broadcasts the new total to every client.
@rpc("any_peer")
func request_haul(amount: int) -> void:
    var sender := multiplayer.get_remote_sender_id()
    if not peer_to_coop.has(sender):
        print("[mp] SERVER haul rejected (peer not joined): sender=", sender)
        return
    var coop_id := int(peer_to_coop[sender])
    session.haul_wood(coop_id, amount)
    var total := int(session.shared_wood)
    print("[mp] SERVER haul: sender=", sender, " amount=", amount, " total=", total)
    wood_sync.rpc(total)


## Broadcast anchor for the shared total. The server calls wood_sync.rpc() to
## push it to clients; this body never runs on the server itself.
@rpc("any_peer")
func wood_sync(_total: int) -> void:
    pass


func _physics_process(delta: float) -> void:
    t += delta
    if t > 12.0:
        # Survived the whole window (including any player drop). Tests verify
        # the session state from the log lines above.
        print("[mp] SERVER final roster=", int(session.player_count()), \
            " shared_wood=", int(session.shared_wood))
        get_tree().quit(0)
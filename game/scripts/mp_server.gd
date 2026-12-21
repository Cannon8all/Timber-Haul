extends Node
## M3.2 — ENet host: holds the authoritative co-op session and accepts players
## over the network via an RPC. Verified headless with a two-process test
## (this server process + a client process talking over localhost).

const PORT := 7778

var session: Node
var peer := ENetMultiplayerPeer.new()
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


## Any peer may ask to join; the server is authoritative for the roster.
@rpc("any_peer")
func request_join(player_name: String) -> void:
    print("[mp] SERVER request_join ENTER name=", player_name)
    var sender := multiplayer.get_remote_sender_id()
    var pid := int(session.join(player_name))
    print("[mp] SERVER join: sender=", sender, " name=", player_name, \
        " assigned=", pid, " roster=", int(session.player_count()))


func _physics_process(delta: float) -> void:
    t += delta
    if t > 7.0:
        var roster := int(session.player_count())
        print("[mp] SERVER final roster=", roster, " shared_wood=", int(session.shared_wood))
        get_tree().quit(0 if roster >= 1 else 1)
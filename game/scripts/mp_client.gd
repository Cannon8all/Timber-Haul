extends Node
## M3.2 — ENet client: connects to the host and sends a join request. The RPC
## must also be declared here (Godot resolves `.rpc()` by name against the
## calling script); the server holds the real handler.

const PORT := 7778

var peer := ENetMultiplayerPeer.new()
var t := 0.0


func _ready() -> void:
    var err := peer.create_client("127.0.0.1", PORT)
    print("[mp] CLIENT create_client err=", err, " (0=ok)")
    multiplayer.multiplayer_peer = peer
    multiplayer.connected_to_server.connect(_on_connected)
    multiplayer.connection_failed.connect(_on_failed)


func _on_connected() -> void:
    print("[mp] CLIENT connected_to_server, sending join")
    await get_tree().create_timer(0.5).timeout   # let the connection settle
    request_join.rpc_id(1, "Bob")               # 1 = the server / authority
    print("[mp] CLIENT join rpc sent")
    await get_tree().create_timer(1.0).timeout
    request_haul.rpc_id(1, 10)                  # haul 10 wood into the pool
    print("[mp] CLIENT haul rpc sent (10)")
    await get_tree().create_timer(2.0).timeout   # wait for the broadcast back
    print("[mp] CLIENT done")
    get_tree().quit(0)


## Client-side stubs so the .rpc_id() calls resolve; the server runs the logic.
@rpc("any_peer")
func request_join(_player_name: String) -> void:
    pass


@rpc("any_peer")
func request_haul(_amount: int) -> void:
    pass


## Pushed by the server (authority) whenever the shared pool changes.
@rpc("any_peer")
func wood_sync(total: int) -> void:
    print("[mp] CLIENT wood_sync total=", total)


func _on_failed() -> void:
    print("[mp] CLIENT connection failed")
    get_tree().quit(1)


func _physics_process(delta: float) -> void:
    t += delta
    if t > 10.0:
        print("[mp] CLIENT timeout")
        get_tree().quit(1)
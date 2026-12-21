extends Node
## M3 feasibility probe: can two headless Godot processes talk over ENet on
## localhost? MODE=server or MODE=client (env var). Exits 0 on success, 1 on
## failure/timeout. This decides whether real networking is viable headless.

var mode := "server"
var peer := ENetMultiplayerPeer.new()
var t := 0.0
var done := false


func _ready() -> void:
    mode = OS.get_environment("NET_MODE")
    if mode == "server":
        var err := peer.create_server(7777)
        print("[net] SERVER create_server err=", err, " (0=ok) listening on 7777")
        multiplayer.multiplayer_peer = peer
        multiplayer.peer_connected.connect(_on_server_peer_connected)
    else:
        multiplayer.connected_to_server.connect(_on_client_connected)
        multiplayer.connection_failed.connect(_on_client_failed)
        multiplayer.server_disconnected.connect(_on_client_failed)
        var err := peer.create_client("127.0.0.1", 7777)
        print("[net] CLIENT create_client err=", err, " (0=ok)")
        multiplayer.multiplayer_peer = peer


func _on_server_peer_connected(id: int) -> void:
    print("[net] SERVER peer_connected id=", id)
    _finish(0)


func _on_client_connected() -> void:
    print("[net] CLIENT connected_to_server OK - holding connection 4s so the server can register it")
    await get_tree().create_timer(4.0).timeout
    _finish(0)


func _on_client_failed() -> void:
    print("[net] CLIENT connection failed/disconnected")
    _finish(1)


func _finish(code: int) -> void:
    if done:
        return
    done = true
    get_tree().quit(code)


func _physics_process(delta: float) -> void:
    t += delta
    if t > 12.0:
        print("[net] TIMEOUT mode=", mode)
        _finish(1)
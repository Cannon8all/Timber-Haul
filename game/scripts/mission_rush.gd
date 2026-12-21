class_name MissionRush
extends Node3D
## M1.5(c) — deliver a special marked load to the mill before the rain window
## (~90 s) closes. Pickup -> haul -> deliver in time for the big payout.
##
## Failure is recoverable (GDD rule): if the window closes the load stays put,
## a new window opens, and the reward drops — you can always try again, so
## there is never a softlock.

signal completed(reward: int)
signal window_closed()

const REWARD := 250
const RETRY_REWARD := 150
const WINDOW_SECONDS := 90.0

var terrain: VoxelTerrain
var cargo: LogProp                 ## the special load (value 0 — the payout
                                   ## comes from `completed`, not the log sale)
var pickup_pos := Vector3.ZERO
var timer := WINDOW_SECONDS
var started := false               ## window opens when the load is picked up
var done := false
var attempts := 0
var reward_now := REWARD


func _ready() -> void:
    pickup_pos = Vector3(20, 0, 18)
    pickup_pos.y = terrain.height_at(pickup_pos.x, pickup_pos.z) + 0.35
    cargo = LogProp.new()
    cargo.value = 0
    add_child(cargo)
    cargo.global_position = pickup_pos   # after add_child so it is in the tree
    # a glowing marker so the special load reads at a glance
    var marker := MeshInstance3D.new()
    var sphere := SphereMesh.new()
    sphere.radius = 0.18
    sphere.height = 0.36
    marker.mesh = sphere
    var mmat := StandardMaterial3D.new()
    mmat.albedo_color = Color(1.0, 0.75, 0.1)
    mmat.emission_enabled = true
    mmat.emission = Color(1.0, 0.75, 0.1)
    marker.material_override = mmat
    marker.position = Vector3(0, 0.7, 0)
    cargo.add_child(marker)


func _physics_process(delta: float) -> void:
    if done:
        return
    # the rain window opens when the load is picked up
    if not started:
        if cargo != null and is_instance_valid(cargo) and cargo.carrier != null:
            started = true
            timer = WINDOW_SECONDS
        else:
            return
    timer -= delta
    if timer <= 0.0:
        _window_closed()


## Called by game.gd while the player stands in the mill zone. Delivers the
## special load if the player is carrying it.
func try_deliver(player: Player) -> void:
    if done or not started:
        return
    if cargo == null or not is_instance_valid(cargo):
        return
    if not player.carried_logs.has(cargo):
        return
    done = true
    var idx := player.carried_logs.find(cargo)
    if idx >= 0:
        player.carried_logs.remove_at(idx)
    player.logs_changed.emit(player.carried_logs.size())
    if cargo.get_parent() != null:
        cargo.get_parent().remove_child(cargo)
    cargo.queue_free()
    print("[rush] special load delivered — reward $%d" % reward_now)
    completed.emit(reward_now)


func _window_closed() -> void:
    attempts += 1
    reward_now = RETRY_REWARD      # failure costs money...
    timer = WINDOW_SECONDS          # ...but a new window opens (always recoverable)
    print("[rush] rain window closed — new window opened, reward now $%d (attempt %d)" \
        % [reward_now, attempts])
    window_closed.emit()
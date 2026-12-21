class_name MissionWinch
extends Node3D
## M1.5(a) — winch a stranded truck off a steep down-slope into the recovery
## zone at the top. The hand-me-down tractor winch does the hauling.
##
## No death, no softlock (GDD rule): if the truck slides away or falls off the
## world it is winched back to the start and re-hooked — each recovery costs
## a small fee, so failure costs money/time but is always recoverable.

signal completed(reward: int)
signal setback(reason: String)

const REWARD := 150
const RECOVERY_FEE := 20
const WINCH_SPEED := 3.0         # m/s the winch reels the truck in
const TRUCK_MASS := 800.0
const RECOVERY_RADIUS := 1.7

var terrain: VoxelTerrain       ## set by game.gd before add_child()
var truck: RigidBody3D
var anchor := Vector3(16, 0, 13)    ## recovery zone, top of the slope
var start_pos := Vector3.ZERO
var winching := false
var done := false
var fees_paid := 0


func _ready() -> void:
    start_pos = Vector3(16, 0, 6.5)
    start_pos.y = terrain.height_at(start_pos.x, start_pos.z) + 0.05
    anchor.y = terrain.height_at(anchor.x, anchor.z) + 0.5
    # the stranded truck: a heavy box that slides (angular locked so it can't
    # tip while being dragged — sled behaviour keeps the haul deterministic)
    truck = RigidBody3D.new()
    truck.mass = TRUCK_MASS
    truck.linear_damp = 1.2
    truck.axis_lock_angular_x = true
    truck.axis_lock_angular_y = true
    truck.axis_lock_angular_z = true
    truck.collision_layer = 1
    truck.collision_mask = 1
    var col := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(2.0, 1.1, 3.8)
    col.shape = box
    col.position = Vector3(0, 0.55, 0)
    truck.add_child(col)
    var mesh := MeshInstance3D.new()
    var mbox := BoxMesh.new()
    mbox.size = Vector3(2.0, 1.1, 3.8)
    mesh.mesh = mbox
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.55, 0.2, 0.18)   # rusty-red stranded truck
    mesh.material_override = mat
    mesh.position = Vector3(0, 0.55, 0)
    truck.add_child(mesh)
    add_child(truck)
    truck.global_position = start_pos
    # stranded = stuck in place until the winch hooks it (a frozen body can
    # still be teleported and position-checked, so the recovery path works)
    truck.freeze = true
    # a visible marker at the recovery zone so the target reads in-world
    var marker := MeshInstance3D.new()
    var post := BoxMesh.new()
    post.size = Vector3(0.2, 1.4, 0.2)
    marker.mesh = post
    var mmat := StandardMaterial3D.new()
    mmat.albedo_color = Color(0.9, 0.85, 0.3)
    marker.material_override = mmat
    marker.position = anchor + Vector3(0, 0.7, 0)
    add_child(marker)


## Hook the winch and start hauling (game.gd gates this on player proximity
## in-game; the headless test calls it directly). The truck stays a frozen
## body — the winch reels it in by moving it along the ground, which is
## deterministic and never stalls on the 0.25 m voxel steps.
func try_winch() -> void:
    if done:
        return
    winching = true


func _physics_process(delta: float) -> void:
    if done or truck == null or not is_instance_valid(truck):
        return
    if winching:
        _reel_in(delta)
        return
    # failure + recovery: fell off the world, or slid far below the start
    var ground := terrain.height_at(truck.global_position.x, truck.global_position.z)
    if truck.global_position.y < ground - 4.0 or truck.global_position.z < start_pos.z - 6.0:
        _recover()


## Reel the truck toward the anchor at a constant speed, kept on the ground.
func _reel_in(delta: float) -> void:
    var to_anchor := anchor - truck.global_position
    to_anchor.y = 0.0   # haul along the ground; the terrain height does the rest
    var dist := to_anchor.length()
    if dist <= RECOVERY_RADIUS:
        _complete()
        return
    var step := minf(WINCH_SPEED * delta, dist)
    var np := truck.global_position + to_anchor.normalized() * step
    np.y = terrain.height_at(np.x, np.z) + 0.05
    truck.global_position = np
    truck.linear_velocity = Vector3.ZERO


func _complete() -> void:
    done = true
    winching = false
    print("[winch] truck recovered — reward $%d" % REWARD)
    completed.emit(REWARD)


func _recover() -> void:
    fees_paid += 1
    truck.global_position = start_pos
    truck.linear_velocity = Vector3.ZERO
    truck.angular_velocity = Vector3.ZERO
    winching = false
    print("[winch] truck slid away — winched back to start (fee $%d, recovery #%d)" \
        % [RECOVERY_FEE, fees_paid])
    setback.emit("slid_away")
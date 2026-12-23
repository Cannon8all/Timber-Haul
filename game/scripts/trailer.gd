class_name Trailer

extends VehicleBody3D

signal log_loaded(log: Node3D)
const Tex := preload("res://scripts/textures.gd")
## Log trailer towed behind the tractor. Carries up to MAX_LOGS bucked logs.
##
## Phase 3.2: the trailer is now a PHYSICS body (VehicleBody3D on four
## wheels) hung off the tractor by a HingeJoint3D hitch — the scripted
## follower is gone. Probe-verified under Jolt: hitch band held 2.6-3.7 m
## through a straight run plus a turn, rig stayed upright. The old
## Generic6DOF attempt (M1.3) free-fell; a hinge locks distance and roll
## while allowing the yaw a trailer needs, which is exactly the constraint
## this rig wants.

var max_logs := 2   ## base bed lanes; the trailer upgrade widens it to 4
@export var rest_height := 0.0  ## kept for save compatibility; unused now

var loaded_logs: Array = []        ## LogProp nodes riding the trailer
var log_slots: Array[Node3D] = []  ## attachment points on the bed
var wheels: Array[VehicleWheel3D] = []
const BASE_WHEEL_FRICTION := 0.9
## Phase 3.6 — same grip curve as the tractor (M1.6): mud robs the trailer's
## wheels as well, so a muddy field slows the whole rig, not just the puller.
const TRACTION_LOSS := 0.45


func _ready() -> void:
    # Phase 3.2: physics rig — light bed on soft wheels, low centre of mass
    # so a yank at the hitch pitches instead of rolling.
    mass = 500.0
    collision_layer = 8            # logs rest on it, tractor never shoves it
    collision_mask = 1 | 2 | 4  # terrain + trunks + logs (phase 3.4)
    center_of_mass_mode = VehicleBody3D.CENTER_OF_MASS_MODE_CUSTOM
    center_of_mass = Vector3(0, 0.1, 0)
    for i in 4:
        var w := VehicleWheel3D.new()
        w.wheel_radius = 0.3
        w.suspension_travel = 0.18
        w.suspension_stiffness = 60.0
        w.wheel_friction_slip = BASE_WHEEL_FRICTION
        w.position = Vector3(-0.6 if i % 2 == 0 else 0.6, 0.0, -0.9 if i < 2 else 0.9)
        add_child(w)
        wheels.append(w)
    # bed (weathered timber)
    var mesh := MeshInstance3D.new()
    var mbox := BoxMesh.new()
    mbox.size = Vector3(1.5, 0.4, 2.6)
    mesh.mesh = mbox
    mesh.position = Vector3(0, 0.6, 0)
    var bed_mat := StandardMaterial3D.new()
    bed_mat.albedo_color = Color.WHITE   # plank texture carries the colour
    bed_mat.roughness = 1.0
    bed_mat.albedo_texture = Tex.planks()
    mesh.material_override = bed_mat
    add_child(mesh)
    # decorative wheels (the trailer is towed, not powered — no physics wheels)
    var wheel_mat := StandardMaterial3D.new()
    wheel_mat.albedo_color = Color(0.13, 0.12, 0.12)
    wheel_mat.roughness = 1.0
    for i in 4:
        var wm := MeshInstance3D.new()
        var cyl := CylinderMesh.new()
        cyl.top_radius = 0.3
        cyl.bottom_radius = 0.3
        cyl.height = 0.22
        wm.mesh = cyl
        wm.material_override = wheel_mat
        wm.rotation_degrees = Vector3(0, 0, 90)  # axle along X
        var wx := -0.75 if i % 2 == 0 else 0.75
        var wz := -0.9 if i < 2 else 0.9
        wm.position = Vector3(wx, 0.3, wz)
        add_child(wm)
    # log slots: three logs lying lengthwise, side by side on the bed
    for i in max_logs:
        var slot := Node3D.new()
        slot.position = Vector3(_lane_x(i, max_logs), 1.02, 0.0)
        add_child(slot)
        log_slots.append(slot)
    # Phase 3.3 — stakes: side and end rails the loaded logs rest against.
    # Logs ride the bed under gravity; careless driving can launch them over.
    var stake_mat := StandardMaterial3D.new()
    stake_mat.albedo_color = Color(0.38, 0.26, 0.15)
    stake_mat.roughness = 0.95
    for side_x in [-0.78, 0.78]:
        _stake(Vector3(0.08, 0.3, 2.6), Vector3(side_x, 0.95, 0), stake_mat)
    for end_z in [-1.34, 1.34]:
        _stake(Vector3(1.56, 0.3, 0.08), Vector3(0, 0.95, end_z), stake_mat)
    # the bed deck itself needs a collider too, or gravity logs fall through
    var bed_col := CollisionShape3D.new()
    var bed_box := BoxShape3D.new()
    bed_box.size = Vector3(1.5, 0.4, 2.6)
    bed_col.shape = bed_box
    bed_col.position = Vector3(0, 0.6, 0)
    add_child(bed_col)


## Stake rail: visual box + matching collision box on the trailer body.
func _stake(size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
    var mi := MeshInstance3D.new()
    var bm := BoxMesh.new()
    bm.size = size
    mi.mesh = bm
    mi.position = pos
    mi.material_override = mat
    add_child(mi)
    var col := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = size
    col.shape = box
    col.position = pos
    add_child(col)


## Load a player-carried log into the next free lane. Phase 3.3: the log
## rides the bed under gravity between the stakes — no more freezing.
func try_load(log: LogProp) -> bool:
    if loaded_logs.size() >= max_logs:
        return false
    if log == null or not is_instance_valid(log) or log.carrier == null:
        return false
    log.get_parent().remove_child(log)
    add_child(log)
    log.freeze = false
    log.linear_velocity = Vector3.ZERO
    log.angular_velocity = Vector3.ZERO
    log.global_position = log_slots[loaded_logs.size()].global_position \
        + Vector3(0, 0.25, 0)
    log.carrier = null
    loaded_logs.append(log)
    log_loaded.emit(log)   # Phase 7.3: the thud when a log lands on the bed
    return true


## Remove the most recently loaded log into the world at `drop_pos`.
## Returns the log, or null when the trailer is empty.
func try_unload(world_parent: Node, drop_pos: Vector3) -> LogProp:
    if loaded_logs.is_empty():
        return null
    var log: LogProp = loaded_logs.pop_back()
    if not is_instance_valid(log):
        return null
    var gp := get_parent()
    remove_child(log)
    gp.add_child(log)
    log.global_position = drop_pos
    log.freeze = false
    return log


## Phase 4.3 — the trailer upgrade adds bed lanes; rebuild the slot nodes
## in place so try_load keeps finding free spots.
func resize_slots() -> void:
    while log_slots.size() < max_logs:
        var slot := Node3D.new()
        add_child(slot)
        log_slots.append(slot)
    # re-lane every slot across the bed width: four lanes at the old
    # half-metre spacing would hang off the stake
    for i in log_slots.size():
        log_slots[i].position = Vector3(_lane_x(i, log_slots.size()), 1.02, 0.0)


## Lane centre for slot i of n across the 1.5 m bed.
func _lane_x(i: int, n: int) -> float:
    return -0.75 + (float(i) + 0.5) * (1.5 / float(n))


## Phase 3.3 — loaded logs rest on the bed under gravity; if careless
## driving launches one over a stake it counts as spilled and leaves the
## loaded list (the player can pick it up again).
func _physics_process(_delta: float) -> void:
    # Phase 3.6 — mud bites the trailer's wheels too
    var g := get_parent() as TimberGame
    var grip := 1.0
    if g != null and g.terrain != null:
        # Phase 6.2 — same road proof as the tractor's wheels
        var rw := g.terrain.road_at(global_position.x, global_position.z)
        grip = 1.0 - g.terrain.wetness * TRACTION_LOSS * (1.0 - 0.9 * rw)
    for w in wheels:
        w.wheel_friction_slip = BASE_WHEEL_FRICTION * grip
    var i := 0
    while i < loaded_logs.size():
        var log: LogProp = loaded_logs[i]
        if not is_instance_valid(log):
            loaded_logs.remove_at(i)
            continue
        var d := log.global_position.distance_to(global_position)
        if d > 2.6 or log.global_position.y < global_position.y - 0.5:
            print("[trailer] log spilled (dist=%.2f)" % d)
            loaded_logs.remove_at(i)
            continue
        i += 1
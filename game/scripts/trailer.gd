class_name Trailer
extends VehicleBody3D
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

const MAX_LOGS := 3
@export var rest_height := 0.0  ## kept for save compatibility; unused now

var loaded_logs: Array = []        ## LogProp nodes riding the trailer
var log_slots: Array[Node3D] = []  ## attachment points on the bed


func _ready() -> void:
    # Phase 3.2: physics rig — light bed on soft wheels, low centre of mass
    # so a yank at the hitch pitches instead of rolling.
    mass = 500.0
    collision_layer = 8            # logs rest on it, tractor never shoves it
    collision_mask = 1             # terrain only
    center_of_mass_mode = VehicleBody3D.CENTER_OF_MASS_MODE_CUSTOM
    center_of_mass = Vector3(0, 0.1, 0)
    for i in 4:
        var w := VehicleWheel3D.new()
        w.wheel_radius = 0.3
        w.suspension_travel = 0.18
        w.suspension_stiffness = 60.0
        w.wheel_friction_slip = 0.9
        w.position = Vector3(-0.6 if i % 2 == 0 else 0.6, 0.0, -0.9 if i < 2 else 0.9)
        add_child(w)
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
    for i in MAX_LOGS:
        var slot := Node3D.new()
        slot.position = Vector3(-0.5 + float(i) * 0.5, 1.02, 0.0)
        add_child(slot)
        log_slots.append(slot)


## Load a player-carried log into the next free slot.
func try_load(log: LogProp) -> bool:
    if loaded_logs.size() >= MAX_LOGS:
        return false
    if log == null or not is_instance_valid(log) or log.carrier == null:
        return false
    log.get_parent().remove_child(log)
    add_child(log)
    log.freeze = true
    log.carrier = null
    loaded_logs.append(log)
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


## Carried-style pinning: loaded logs ride their slots exactly.
## (Frozen bodies don't reliably follow a moved parent — pin every tick.)
func _physics_process(_delta: float) -> void:
    for i in loaded_logs.size():
        var log: LogProp = loaded_logs[i]
        if is_instance_valid(log):
            log.global_position = log_slots[i].global_position
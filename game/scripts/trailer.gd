class_name Trailer
extends Node3D
const Tex := preload("res://scripts/textures.gd")
## Log trailer towed behind the tractor. Carries up to MAX_LOGS bucked logs.
##
## M1.3 note: originally towed by a Generic6DOFJoint3D hitch, but that joint
## proved unreliable under load — the trailer free-fell in a spawn-height
## probe and drifted 16 m away in the drive test. It is now a SCRIPTED
## FOLLOWER: game.gd lerps it toward a point behind the tractor every tick.
## This is the same explicit-pinning approach the carried logs use (which is
## rock-solid), so the trailer can never detach or lag pathologically.

const MAX_LOGS := 3
@export var rest_height := 0.0  ## trailer origin offset above terrain while towed

var loaded_logs: Array = []        ## LogProp nodes riding the trailer
var log_slots: Array[Node3D] = []  ## attachment points on the bed


func _ready() -> void:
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
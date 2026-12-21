class_name Tractor
extends VehicleBody3D
## Drivable tractor — port of the M0 spike vehicle with real steering.
##
## M0 note (lesson): the benchmark's steering values were +/-0.5 and
## VehicleBody3D.steering is in DEGREES, so the tractor effectively drove
## straight. Here steering is +/-25 degrees and the waypoint controller sign
## is corrected (positive steering = left turn in Godot).

## Engine power must out-muscle any slope on the map: 900 N froze the probe
## on a 17° rise (static equilibrium vs gravity + trailer in the dip).
@export var engine_power: float = 4000.0
@export var max_speed: float = 6.0
@export var max_steer_deg: float = 25.0

const BASE_WHEEL_FRICTION := 0.9
const TRACTION_LOSS := 0.45   # fully-mud ground = 45% less grip (M1.6)

## Terrain the wheels sit on (set by game.gd): its wetness cuts traction.
var terrain: VoxelTerrain = null

## Scripted hooks (headless tests / AI): -1..1
var throttle := 0.0
var steer_input := 0.0
var driver: Player = null  ## when set, keyboard input drives instead

var wheels: Array[VehicleWheel3D] = []
var speed_mps := 0.0  ## cached |velocity| for the drive controller


func _ready() -> void:
    mass = 1800.0
    collision_layer = 1
    collision_mask = 1
    var chassis := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(1.6, 0.7, 2.6)
    chassis.shape = box
    chassis.position = Vector3(0, 0.55, 0)
    add_child(chassis)
    var mesh := MeshInstance3D.new()  # body visual — weathered farm red
    var mbox := BoxMesh.new()
    mbox.size = Vector3(1.6, 0.7, 2.6)
    mesh.mesh = mbox
    mesh.position = Vector3(0, 0.55, 0)
    var body_mat := StandardMaterial3D.new()
    body_mat.albedo_color = Color(0.52, 0.14, 0.11)
    body_mat.roughness = 0.9
    mesh.material_override = body_mat
    add_child(mesh)
    for i in 4:
        var w := VehicleWheel3D.new()
        # 0.45 m measured BEST on the 0.5 m voxel terrain (21 m covered vs
        # 5.4 m for 0.6 m wheels — the taller rig tips/loses contact on steps).
        w.wheel_radius = 0.45
        w.use_as_traction = i >= 2          # rear wheels drive
        w.use_as_steering = i < 2           # front wheels steer
        w.suspension_travel = 0.35
        w.suspension_stiffness = 40.0
        w.wheel_friction_slip = BASE_WHEEL_FRICTION
        var wx := -0.85 if i % 2 == 0 else 0.85
        var wz := -1.0 if i < 2 else 1.0
        w.position = Vector3(wx, 0.0, wz)
        add_child(w)
        wheels.append(w)


func _physics_process(_delta: float) -> void:
    # mud cuts grip (M1.6): scale every wheel's friction by how wet the ground is
    var grip := 1.0
    if terrain != null:
        grip = 1.0 - terrain.wetness * TRACTION_LOSS
    for w in wheels:
        w.wheel_friction_slip = BASE_WHEEL_FRICTION * grip
    var th := throttle
    var st := steer_input
    if driver != null:
        th = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
        st = Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
    steering = clampf(st * max_steer_deg, -max_steer_deg, max_steer_deg)
    speed_mps = linear_velocity.length()
    # SIGN NOTE (probe-verified): positive engine_force drives this VehicleBody
    # toward local +Z, i.e. BACKWARD vs the -Z forward convention — so forward
    # throttle needs a NEGATIVE force. Without this the tractor drove in
    # reverse and the waypoint controller (which assumes -Z forward) spiraled.
    if th > 0.0:
        if speed_mps < max_speed:
            # mud robs traction: less of the engine's force reaches the ground
            engine_force = -(engine_power * grip) * th
            brake = 0.0
        else:
            # speed limiter: cut power AND apply real brake (the old -300 N
            # "engine brake" was no match for gravity — probe hit 45 m/s)
            engine_force = 0.0
            brake = 6.0
    elif th < 0.0:
        engine_force = 400.0 * -th  # reverse: +Z, away from facing
        brake = 0.0
    else:
        engine_force = 0.0
        brake = 3.0  # coast to a stop when idle
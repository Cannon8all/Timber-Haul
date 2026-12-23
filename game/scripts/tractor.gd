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
const BASE_ENGINE_POWER := 7000.0   # 4000 N was ~equal to gravity on a 13° slope → stuck spinning
@export var engine_power: float = BASE_ENGINE_POWER
@export var max_speed: float = 6.0
@export var max_steer_deg: float = 25.0
## Phase 3.1 tuning: reverse is its own gear — capped speed, and moving
## forward while holding reverse BRAKES first instead of jerking into reverse.
@export var reverse_max_speed: float = 3.0
## Phase 3.1 tuning: brake is wheel torque — probe-measured, 3 was a whisper
## (1.3 m/s²) and 40 stops from 5 m/s in ~2.5 s.
@export var brake_force: float = 60.0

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
var _rollover_time := 0.0  ## how long the rig has been lying over (safety net)


func _ready() -> void:
    mass = 1800.0
    collision_layer = 1
    collision_mask = 1 | 2 | 4  # terrain + trunks + loose logs (phase 3.4)
    # LOW centre of mass: the rig kept rolling onto its side on the bumpy
    # 0.25 m voxel terrain. Pinning the CoM near axle height makes it hard to
    # tip — the single biggest anti-rollover lever.
    center_of_mass_mode = VehicleBody3D.CENTER_OF_MASS_MODE_CUSTOM
    center_of_mass = Vector3(0, 0.25, 0)
    var chassis := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(1.6, 0.7, 2.6)
    chassis.shape = box
    chassis.position = Vector3(0, 0.55, 0)
    add_child(chassis)
    _build_model()
    for i in 4:
        var w := VehicleWheel3D.new()
        # Phase 3.1: 0.5 m wheels + softer, longer travel absorb the 0.5 m
        # voxel steps — at 0.45 m the wheels dropped into the gaps and the
        # chassis rode the ground (the playtest's "sinks and won't drive").
        w.wheel_radius = 0.5
        w.use_as_traction = i >= 2          # rear wheels drive
        w.use_as_steering = i < 2           # front wheels steer
        w.suspension_travel = 0.3
        w.suspension_stiffness = 55.0
        w.wheel_friction_slip = BASE_WHEEL_FRICTION
        # wider track (was ±0.85) — a broader stance resists rolling over
        var wx := -0.95 if i % 2 == 0 else 0.95
        var wz := -1.0 if i < 2 else 1.0
        w.position = Vector3(wx, 0.0, wz)
        add_child(w)
        _add_wheel_visual(w, i >= 2)        # tyres ride the suspension
        wheels.append(w)


## Chunky stylised tractor (reference-art look): saturated yellow bodywork,
## dark cab frame, exhaust stack, and real tyre meshes on every wheel so it
## stops reading as a floating box. Physics is unchanged (same chassis box).
func _build_model() -> void:
    var paint := StandardMaterial3D.new()
    paint.albedo_color = Color(0.87, 0.62, 0.09)   # harvest yellow
    paint.roughness = 0.55
    var dark := StandardMaterial3D.new()
    dark.albedo_color = Color(0.16, 0.15, 0.15)
    dark.roughness = 0.9
    var steel := StandardMaterial3D.new()
    steel.albedo_color = Color(0.42, 0.42, 0.44)
    steel.roughness = 0.5

    # main body + hood
    _box(Vector3(1.45, 0.52, 2.30), Vector3(0, 0.80, 0.10), paint)
    _box(Vector3(1.05, 0.44, 1.05), Vector3(0, 1.00, -0.72), paint)
    # grille + bumper
    _box(Vector3(0.92, 0.30, 0.10), Vector3(0, 0.92, -1.28), dark)
    _box(Vector3(1.30, 0.16, 0.14), Vector3(0, 0.52, -1.30), steel)
    # open cab: four posts + roof + seat
    for sx in [-0.62, 0.62]:
        for sz in [-0.05, 0.80]:
            _box(Vector3(0.07, 0.88, 0.07), Vector3(sx, 1.48, sz), dark)
    _box(Vector3(1.42, 0.07, 1.05), Vector3(0, 1.94, 0.37), dark)
    _box(Vector3(0.52, 0.30, 0.42), Vector3(0, 1.20, 0.48), dark)
    # exhaust stack with a small cap
    var ex := MeshInstance3D.new()
    var ecyl := CylinderMesh.new()
    ecyl.top_radius = 0.055
    ecyl.bottom_radius = 0.07
    ecyl.height = 0.78
    ex.mesh = ecyl
    ex.position = Vector3(0.40, 1.42, -0.55)
    ex.material_override = dark
    add_child(ex)
    # rear fenders over the drive wheels
    for sx in [-0.85, 0.85]:
        _box(Vector3(0.36, 0.10, 0.95), Vector3(sx, 1.06, 1.0), paint)


func _box(size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
    var mi := MeshInstance3D.new()
    var bm := BoxMesh.new()
    bm.size = size
    mi.mesh = bm
    mi.position = pos
    mi.material_override = mat
    add_child(mi)


## Tyre + hub cylinder parented to the VehicleWheel3D so it follows the
## suspension travel like a real wheel.
func _add_wheel_visual(w: VehicleWheel3D, rear: bool) -> void:
    var width := 0.42 if rear else 0.30
    var tyre := MeshInstance3D.new()
    var tc := CylinderMesh.new()
    tc.top_radius = 0.45
    tc.bottom_radius = 0.45
    tc.height = width
    tc.radial_segments = 12
    tyre.mesh = tc
    tyre.rotation_degrees = Vector3(0, 0, 90)   # axle along X
    var tyre_mat := StandardMaterial3D.new()
    tyre_mat.albedo_color = Color(0.11, 0.10, 0.10)
    tyre_mat.roughness = 1.0
    tyre.material_override = tyre_mat
    w.add_child(tyre)
    var hub := MeshInstance3D.new()
    var hc := CylinderMesh.new()
    hc.top_radius = 0.20
    hc.bottom_radius = 0.20
    hc.height = width + 0.03
    hc.radial_segments = 10
    hub.mesh = hc
    hub.rotation_degrees = Vector3(0, 0, 90)
    var hub_mat := StandardMaterial3D.new()
    hub_mat.albedo_color = Color(0.80, 0.58, 0.12)
    hub_mat.roughness = 0.6
    hub.material_override = hub_mat
    w.add_child(hub)


func _physics_process(delta: float) -> void:
    # Phase 6.1 — same fall-through rescue as the player: a teleport onto
    # chunks that are not loaded yet must not sink the rig into the void
    if terrain != null:
        var gy := terrain.height_at(global_position.x, global_position.z)
        if global_position.y < gy - 1.0:
            global_position = Vector3(global_position.x, gy + 0.7, global_position.z)
            linear_velocity = Vector3.ZERO
    # Anti-rollover safety net: if the rig lands on its side/roof and sits
    # still, right it automatically after a moment — the tractor can never
    # become an unrecoverable softlock (GDD: no softlocks).
    if global_transform.basis.y.y < 0.35 and linear_velocity.length() < 0.6:
        _rollover_time += delta
        if _rollover_time > 1.5:
            _right_itself()
    else:
        _rollover_time = 0.0
    # mud cuts grip (M1.6): scale every wheel's friction by how wet the ground is
    var grip := 1.0
    if terrain != null:
        # Phase 6.2 — the firm gravel road sheds water: on a corridor the
        # wetness penalty largely disappears, off-road it lands in full
        var rw := terrain.road_at(global_position.x, global_position.z)
        grip = 1.0 - terrain.wetness * TRACTION_LOSS * (1.0 - 0.9 * rw)
    for w in wheels:
        w.wheel_friction_slip = BASE_WHEEL_FRICTION * grip
    var th := throttle
    var st := steer_input
    if driver != null:
        th = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
        st = Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
    var cap := _steer_cap()
    steering = clampf(st * cap, -cap, cap)
    speed_mps = linear_velocity.length()
    # SIGN NOTE (probe-verified): positive engine_force drives this VehicleBody
    # toward local +Z, i.e. BACKWARD vs the -Z forward convention — so forward
    # throttle needs a NEGATIVE force. Without this the tractor drove in
    # reverse and the waypoint controller (which assumes -Z forward) spiraled.
    var fwd := -global_transform.basis.z
    var along := linear_velocity.dot(fwd)   # + = moving forward, - = reversing
    if th > 0.0:
        if speed_mps < max_speed:
            # mud robs traction: less of the engine's force reaches the ground
            engine_force = -(engine_power * grip) * th
            brake = 0.0
        else:
            # speed limiter: cut power AND apply real brake (the old -300 N
            # "engine brake" was no match for gravity — probe hit 45 m/s)
            engine_force = 0.0
            brake = brake_force * 0.8
    elif th < 0.0:
        # Phase 3.1: reverse is a gear, not a button mash. Moving forward and
        # holding reverse brakes first; past the reverse cap the engine cuts.
        if along > 0.4:
            engine_force = 0.0
            brake = brake_force
        elif along < -reverse_max_speed:
            engine_force = 0.0
            brake = brake_force * 0.5
        else:
            engine_force = engine_power * 0.35 * -th
            brake = 0.0
    else:
        engine_force = 0.0
        brake = brake_force * 0.4  # coast to a stop when idle


## Phase 3.1 — steering tapers with speed: full lock at walking pace, just
## over half at top speed, so high-speed steering doesn't flip the rig.
func _steer_cap() -> float:
    var speed_t := clampf(speed_mps / (max_speed * 1.2), 0.0, 1.0)
    return max_steer_deg * lerpf(1.0, 0.55, speed_t)


## Stand the tractor back up (keeping its heading) and settle it on the
## ground. Safety net if it ever ends up on its roof.
func _right_itself() -> void:
    _rollover_time = 0.0
    var fwd := -global_transform.basis.z
    fwd.y = 0.0
    if fwd.length_squared() < 0.001:
        fwd = Vector3.FORWARD
    fwd = fwd.normalized()
    var right := fwd.cross(Vector3.UP).normalized()
    global_transform.basis = Basis(right, Vector3.UP, -fwd)
    linear_velocity = Vector3.ZERO
    angular_velocity = Vector3.ZERO
    engine_force = 0.0
    brake = 3.0
    if terrain != null:
        var gp := global_position
        global_position = Vector3(gp.x, terrain.height_at(gp.x, gp.z) + 0.7, gp.z)
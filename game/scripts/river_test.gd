extends Node3D
## M2.2 headless verification: a log dropped in the river floats on the surface
## and is carried downstream by the current; the drift is driven by the current.

const WATER_Y := 1.0

var terrain: VoxelTerrain
var float_log: RigidBody3D
var checks := {}
var start_x := 0.0
var frames := 0
var in_water_frames := 0
var min_y := 1e9
var max_y := -1e9


func _ready() -> void:
    terrain = VoxelTerrain.new()
    terrain.grid_size = 96
    terrain.terrain_shape = "valley"
    add_child(terrain)
    _add_water()
    # floating log: above the river at world x=10 (centreline z ~ 27.9 there)
    float_log = _make_log(Vector3(10.0, WATER_Y + 1.5, 27.9))
    start_x = float_log.global_position.x


func _add_water() -> void:
    var water := MeshInstance3D.new()
    var plane := PlaneMesh.new()
    plane.size = Vector2(48, 48)          # covers the 48 m x 48 m valley
    water.mesh = plane
    var mat := StandardMaterial3D.new()
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.albedo_color = Color(0.15, 0.45, 0.75, 0.55)
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    water.material_override = mat
    water.position = Vector3(24.0, WATER_Y, 24.0)
    add_child(water)


func _make_log(pos: Vector3) -> RigidBody3D:
    var log := RigidBody3D.new()
    var col := CollisionShape3D.new()
    var shape := CylinderShape3D.new()
    shape.radius = 0.25
    shape.height = 1.2
    col.shape = shape
    log.add_child(col)
    var mesh := MeshInstance3D.new()
    var cm := CylinderMesh.new()
    cm.top_radius = 0.25
    cm.bottom_radius = 0.25
    cm.height = 1.2
    mesh.mesh = cm
    var lmat := StandardMaterial3D.new()
    lmat.albedo_color = Color(0.45, 0.3, 0.15)
    mesh.material_override = lmat
    log.add_child(mesh)
    log.mass = 5.0
    log.set_script(load("res://scripts/float_log.gd"))
    add_child(log)
    log.global_position = pos
    return log


func _physics_process(_delta: float) -> void:
    frames += 1
    var pos := float_log.global_position
    if float_log.in_water:
        in_water_frames += 1
        min_y = minf(min_y, pos.y)
        max_y = maxf(max_y, pos.y)
    if frames >= 150:
        _finish()


func _finish() -> void:
    var drift := float_log.global_position.x - start_x
    checks["log_floated_in_water"] = in_water_frames > 60
    checks["log_drifted_downstream"] = drift > 1.0
    checks["log_rode_surface"] = min_y > WATER_Y - 0.7 and max_y < WATER_Y + 1.3
    # the downstream drift is driven by the current (matches the afloat integral)
    checks["current_drives_drift"] = absf(drift - float_log.drifted) < 0.6
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[river] y=[%.2f,%.2f] drift=%.2fm current_integral=%.2fm in_water_frames=%d" \
        % [min_y, max_y, drift, float_log.drifted, in_water_frames])
    print("[river] === M2.2 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)
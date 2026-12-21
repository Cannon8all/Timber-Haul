extends Node3D
## M2.3 headless verification: a river jam holds a drifting log; clearing the
## jam lets the log through. The jam is always clearable (no softlock).

const WATER_Y := 1.0
const JAM_X := 12.5

var terrain: VoxelTerrain
var float_log: RigidBody3D
var jam: Node3D
var checks := {}
var phase := 1
var frames := 0
var max_x_phase1 := -1e9
var passed_jam := false


func _ready() -> void:
    terrain = VoxelTerrain.new()
    terrain.grid_size = 96
    terrain.terrain_shape = "valley"
    add_child(terrain)
    _add_water()
    float_log = _make_log(Vector3(10.0, WATER_Y + 1.5, 27.88))
    jam = Node3D.new()
    jam.set_script(load("res://scripts/river_jam.gd"))
    add_child(jam)
    jam.global_position = Vector3(JAM_X, WATER_Y, 24.8)


func _add_water() -> void:
    var water := MeshInstance3D.new()
    var plane := PlaneMesh.new()
    plane.size = Vector2(48, 48)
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
    var lx := float_log.global_position.x
    if phase == 1:
        max_x_phase1 = maxf(max_x_phase1, lx)
        if frames >= 120:
            jam.clear()          # cut the jam apart
            phase = 2
            frames = 0
    elif phase == 2:
        if lx > JAM_X:
            passed_jam = true
        if frames >= 90:
            _finish()


func _finish() -> void:
    checks["jam_held_log_short_of_it"] = max_x_phase1 < JAM_X
    checks["log_did_drift_to_jam"] = max_x_phase1 > 10.5
    checks["jam_cleared"] = jam.cleared
    checks["log_passed_after_clear"] = passed_jam
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[jam] phase1_max_x=%.2f jam_x=%.1f cleared=%s passed=%s" \
        % [max_x_phase1, JAM_X, str(jam.cleared), str(passed_jam)])
    print("[jam] === M2.3 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)
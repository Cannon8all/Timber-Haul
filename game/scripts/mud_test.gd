extends Node3D
## M1.6 headless verification — rain softens the terrain:
##   (a) rut depth under an identical wheel pass: wet ground sinks >= 1.5x dry
##   (b) traction loss: the same throttle accelerates the tractor slower in mud

var game: Node3D
var terrain: VoxelTerrain
var tractor: Tractor

var frames := 0
var phase := 0
var checks := {}

# carried between phases
var drop_dry := 0.0
var drop_wet := 0.0
var speed_dry := 0.0
var speed_wet := 0.0
var rig_speed_dry := 0.0
var rig_speed_wet := 0.0
var rig_pos := Vector3.ZERO

const TRACTION_POS := Vector2(190, 170)  # off-road meadow: Phase 6.2 needs mud here


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
    if game.weather != null:
        game.weather.owned = false   # this test owns the wetness
    terrain = game.terrain
    tractor = game.tractor


func _physics_process(_delta: float) -> void:
    frames += 1
    match phase:
        0:
            _phase_settle()
        1:
            _phase_rut_depth()
        2:
            _phase_traction_dry()
        3:
            _phase_traction_wet()
        4:
            _phase_rig_dry()
        5:
            _phase_rig_wet()
        _:
            _finish()


func _phase_settle() -> void:
    if frames < 30:
        return
    _goto(1)


func _phase_rut_depth() -> void:
    if frames == 2:
        terrain.set_wetness(0.0)
        drop_dry = _rut_max_drop(Vector2(176, 176), 0.6, 0.15)   # off-road
    elif frames == 4:
        terrain.set_wetness(1.0)
        drop_wet = _rut_max_drop(Vector2(186, 172), 0.6, 0.15)   # off-road
    elif frames >= 8:
        var ratio := drop_wet / maxf(drop_dry, 1e-6)
        checks["rut_wet_deeper"] = drop_wet >= 1.5 * drop_dry
        print("[m1.6] rut depth  dry=%.4f  wet=%.4f  ratio=%.2f (need >= 1.5)" \
            % [drop_dry, drop_wet, ratio])
        _goto(2)


func _phase_traction_dry() -> void:
    if frames == 2:
        terrain.set_wetness(0.0)
        _reset_tractor()
        tractor.throttle = 1.0
    elif frames >= 62:
        speed_dry = tractor.speed_mps
        tractor.throttle = 0.0
        print("[m1.6] dry accel: %.2f m/s after 60 frames (ground h=%.2f)" \
            % [speed_dry, terrain.height_at(TRACTION_POS.x, TRACTION_POS.y)])
        _goto(3)


func _phase_traction_wet() -> void:
    if frames == 2:
        terrain.set_wetness(1.0)
        _reset_tractor()
        tractor.throttle = 1.0
    elif frames >= 62:
        speed_wet = tractor.speed_mps
        tractor.throttle = 0.0
        print("[m1.6] wet accel: %.2f m/s after 60 frames" % speed_wet)
        _goto(4)


func _phase_rig_dry() -> void:
    if frames == 2:
        # Phase 3.6 — the trailer's wheels must scale with wetness too
        var f: float = game.trailer.wheels[0].wheel_friction_slip
        checks["trailer_grip_scales_with_mud"] = absf(f - 0.9 * 0.55) < 0.05
        print("[m1.6] trailer wheel friction in mud: %.3f (want ~0.495)" % f)
        terrain.set_wetness(0.0)
        _reset_rig()
        tractor.throttle = 1.0
    elif frames >= 62:
        rig_speed_dry = tractor.speed_mps
        tractor.throttle = 0.0
        _goto(5)


func _phase_rig_wet() -> void:
    if frames == 2:
        terrain.set_wetness(1.0)
        _reset_rig()
        tractor.throttle = 1.0
    elif frames >= 62:
        rig_speed_wet = tractor.speed_mps
        tractor.throttle = 0.0
        _finish()


## Put the whole rig (tractor + trailer + a fresh hinge) on a flat patch:
## the hinge anchor is world-space at creation, so it must be rebuilt after
## every teleport, and an uphill would swamp the dry-vs-wet comparison.
func _reset_rig() -> void:
    tractor.throttle = 0.0
    tractor.steer_input = 0.0
    tractor.linear_velocity = Vector3.ZERO
    tractor.angular_velocity = Vector3.ZERO
    game.trailer.linear_velocity = Vector3.ZERO
    game.trailer.angular_velocity = Vector3.ZERO
    var spot := TRACTION_POS
    for cand in [Vector2(190, 170), Vector2(196, 166), Vector2(186, 168),
            Vector2(178, 170), Vector2(194, 174)]:
        var a: float = terrain.height_at(cand.x, cand.y)
        var b: float = terrain.height_at(cand.x, cand.y - 8.0)
        # a gentle UPHILL: on a downhill the wet wheels slide and the wet
        # run wins for the wrong reason
        if b - a >= 0.0 and b - a < 0.6:
            spot = cand
            break
    var h := terrain.height_at(spot.x, spot.y)
    tractor.global_position = Vector3(spot.x, h + 0.7, spot.y)
    tractor.rotation = Vector3.ZERO
    game.trailer.global_position = tractor.global_position + Vector3(0, 0, 3.15)
    game.trailer.rotation = Vector3.ZERO
    rig_pos = tractor.global_position
    if game.hitch != null and is_instance_valid(game.hitch):
        game.remove_child(game.hitch)
        game.hitch.free()
        game.hitch = null
    game.make_hitch()


func _reset_tractor() -> void:
    tractor.throttle = 0.0
    tractor.steer_input = 0.0
    tractor.linear_velocity = Vector3.ZERO
    tractor.angular_velocity = Vector3.ZERO
    var h := terrain.height_at(TRACTION_POS.x, TRACTION_POS.y)
    tractor.global_position = Vector3(TRACTION_POS.x, h + 0.7, TRACTION_POS.y)
    tractor.rotation = Vector3.ZERO


## Rut one fixed segment on undisturbed ground and return the deepest drop.
func _rut_max_drop(center: Vector2, radius: float, depth: float) -> float:
    var from := Vector3(center.x - 1.5, 0, center.y)
    var to := Vector3(center.x + 1.5, 0, center.y)
    var cs := terrain.cell_size
    var r_cells := int(ceil((radius + 0.5) / cs))
    var half_len := int(ceil(1.5 / cs))
    var cx := int(center.x / cs)
    var cz := int(center.y / cs)
    var before := {}
    for dz in range(-r_cells, r_cells + 1):
        for dx in range(-(half_len + r_cells), half_len + r_cells + 1):
            var x := cx + dx
            var z := cz + dz
            if x < 0 or x >= terrain.grid_size or z < 0 or z >= terrain.grid_size:
                continue
            var idx := z * terrain.grid_size + x
            before[idx] = terrain.raw_heights[idx]
    terrain.rut(from, to, radius, depth)
    var max_drop := 0.0
    for idx in before:
        var drop: float = before[idx] - terrain.raw_heights[idx]
        if drop > max_drop:
            max_drop = drop
    return max_drop


func _finish() -> void:
    checks["traction_loss"] = speed_wet < speed_dry * 0.9
    print("[m1.6] traction: dry=%.2f  wet=%.2f  (wet must be lower)" \
        % [speed_dry, speed_wet])
    checks["rig_traction_loss"] = rig_speed_wet < rig_speed_dry * 0.9
    print("[m1.6] rig traction: dry=%.2f  wet=%.2f  (wet must be lower)" \
        % [rig_speed_dry, rig_speed_wet])
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[m1.6] === M1.6 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _goto(p: int) -> void:
    phase = p
    frames = 0
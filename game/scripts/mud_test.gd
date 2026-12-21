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

const TRACTION_POS := Vector2(16, 22)   # open, gentle rise — clear of all trees


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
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
        _:
            _finish()


func _phase_settle() -> void:
    if frames < 30:
        return
    _goto(1)


func _phase_rut_depth() -> void:
    if frames == 2:
        terrain.set_wetness(0.0)
        drop_dry = _rut_max_drop(Vector2(10, 10), 0.6, 0.15)
    elif frames == 4:
        terrain.set_wetness(1.0)
        drop_wet = _rut_max_drop(Vector2(22, 10), 0.6, 0.15)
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
        _finish()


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
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[m1.6] === M1.6 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _goto(p: int) -> void:
    phase = p
    frames = 0
extends Node
## Phase 6.2 headless test: the roads are firm and the countryside is not.
##   (a) full mud: the same throttle accelerates the rig faster ON a road
##       corridor than OFF it in the meadow
##   (b) trample: driving on a corridor leaves no ruts; driving in the
##       meadow wears the grass to dirt
##   (c) the ground tint reads the corridor as gravel road

const ON_ROAD := Vector2(200, 181)    # on the farm->ridge corridor
const OFF_ROAD := Vector2(190, 170)   # meadow a few metres off it
const ROAD_COLOR := Color(0.66, 0.63, 0.58)

var game: Node3D
var tractor
var terrain
var checks := {}


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
    if game.weather != null:
        game.weather.owned = false   # this test owns the wetness
    terrain = game.terrain
    tractor = game.tractor
    for i in 30:
        await game.get_tree().physics_frame
    checks["on_road_spot_is_road"] = terrain.road_at(ON_ROAD.x, ON_ROAD.y) > 0.9
    checks["off_road_spot_is_field"] = terrain.road_at(OFF_ROAD.x, OFF_ROAD.y) < 0.05
    terrain.set_wetness(1.0)
    game.driving = true   # the trample hook only runs while actually driving
    var on_speed: float = await _run_at(ON_ROAD)
    var off_speed: float = await _run_at(OFF_ROAD)
    checks["road_firm_in_mud"] = on_speed > off_speed + 0.5
    print("[road] wet accel on=%.2f off=%.2f" % [on_speed, off_speed])
    # trample: corridor first, then meadow. The wear is read at the cell
    # the run STARTED on: the rig drives out of the corridor along -Z, so
    # reading where it ended would measure grass it left behind
    var worn_on_road: float = await _drive_at(ON_ROAD, 90)
    var worn_off_road: float = await _drive_at(OFF_ROAD, 90)
    checks["road_takes_no_ruts"] = worn_on_road < 0.01
    checks["meadow_wears_under_wheels"] = worn_off_road > 0.05
    print("[road] trample on=%.2f off=%.2f" % [worn_on_road, worn_off_road])
    # tint: the corridor reads as gravel, the meadow does not
    var c_on: Color = terrain.tint_at(ON_ROAD.x, ON_ROAD.y, 5.0)
    var c_off: Color = terrain.tint_at(OFF_ROAD.x, OFF_ROAD.y, 5.0)
    checks["road_reads_as_road"] = \
            _cdist(c_on, ROAD_COLOR) < _cdist(c_off, ROAD_COLOR) - 0.15
    var passed := true
    for k in checks:
        if not checks[k]:
            passed = false
            print("[road] FAIL: ", k)
    print("[road] === verdict: ", "PASS" if passed else "FAIL", " ===")
    get_tree().quit(0 if passed else 1)


## Teleport the rig to a spot and drive it one flat metre-per-metre direction
## for 60 frames; return the speed reached. The direction is chosen to be
## the flattest one available so slope never decides the comparison.
func _run_at(spot: Vector2) -> float:
    _place_at(spot)
    var dir := Vector3(1, 0, 0)
    if absf(terrain.height_at(spot.x + 8, spot.y)
            - terrain.height_at(spot.x, spot.y)) > 0.4:
        dir = Vector3(-1, 0, 0)
    tractor.look_at(tractor.global_position + dir, Vector3.UP)
    tractor.throttle = 1.0
    for i in 60:
        await game.get_tree().physics_frame
    tractor.throttle = 0.0
    var v: Vector3 = tractor.linear_velocity
    return Vector2(v.x, v.z).length()


## Drive the rig from `spot` and return the trample wear at the cell the
## run started on: a road corridor stays pristine, meadow wears.
func _drive_at(spot: Vector2, frames_n: int) -> float:
    _place_at(spot)
    var start_pos: Vector3 = tractor.wheels[2].global_position
    tractor.throttle = 1.0
    for i in frames_n:
        await game.get_tree().physics_frame
    tractor.throttle = 0.0
    for i in 5:
        await game.get_tree().physics_frame
    return terrain.trample_at_world(start_pos.x, start_pos.z)


func _place_at(spot: Vector2) -> void:
    tractor.throttle = 0.0
    tractor.linear_velocity = Vector3.ZERO
    tractor.angular_velocity = Vector3.ZERO
    game.trailer.linear_velocity = Vector3.ZERO
    game.trailer.angular_velocity = Vector3.ZERO
    var h: float = terrain.height_at(spot.x, spot.y)
    tractor.global_position = Vector3(spot.x, h + 0.7, spot.y)


func _cdist(a: Color, b: Color) -> float:
    var dr: float = a.r - b.r
    var dg: float = a.g - b.g
    var db: float = a.b - b.b
    return sqrt(dr * dr + dg * dg + db * db)

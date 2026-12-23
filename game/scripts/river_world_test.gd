extends Node
## Phase 6.3 headless test: the live map carries the river — water ribbon
## over the channel, a floating log riding the current, and the jam at Jam
## Bend holding it until cleared.

var checks := {}


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    var g: Node3D = packed.instantiate()
    add_child(g)
    var world = g.world
    for i in 30:
        await g.get_tree().physics_frame
    checks["water_ribbon_built"] = world.river_water != null \
            and world.river_water.get_child_count() == MapData.RIVER.size() - 1
    checks["log_has_river_path"] = world.float_log != null \
            and world.float_log.path.size() == MapData.RIVER.size()
    checks["jam_at_jam_bend"] = world.river_jam != null \
            and not world.river_jam.cleared \
            and world.river_jam.global_position.distance_to(
                MapData.water_point(3)) < 0.01
    # let the current run: the log must stay on the water and drift
    var drifted0: float = world.float_log.drifted
    for i in 240:
        await g.get_tree().physics_frame
    var log_pos: Vector3 = world.float_log.global_position
    var on_channel := false
    for i in MapData.RIVER.size() - 1:
        var a: Vector3 = MapData.water_point(i)
        var b: Vector3 = MapData.water_point(i + 1)
        var ab := b - a
        var ab_flat := Vector2(ab.x, ab.z)
        var t := clampf(Vector2(log_pos.x - a.x, log_pos.z - a.z).dot(ab_flat)
                / ab_flat.length_squared(), 0.0, 1.0)
        var near := a + ab * t
        near.y = log_pos.y
        if near.distance_to(log_pos) < MapData.RIVER_HALF + 2.0:
            on_channel = true
    checks["log_rides_the_current"] = world.float_log.in_water \
            and world.float_log.drifted > drifted0 + 1.0
    checks["log_stays_in_channel"] = on_channel
    print("[rworld] drifted=%.1f in_water=%s" %
            [world.float_log.drifted, world.float_log.in_water])
    # clearing the jam must open the channel again
    world.river_jam.cut_log()
    world.river_jam.cut_log()
    world.river_jam.cut_log()
    checks["jam_clears"] = world.river_jam.cleared
    var passed := true
    for k in checks:
        if not checks[k]:
            passed = false
            print("[rworld] FAIL: ", k)
    print("[rworld] === verdict: ", "PASS" if passed else "FAIL", " ===")
    get_tree().quit(0 if passed else 1)

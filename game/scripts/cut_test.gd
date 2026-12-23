extends Node
## Phase 2.5 — two-stage felling: the notch cut locks the fall direction,
## the back cut releases the tree in that locked direction even if the
## player looks somewhere else in between.

var all_ok := true


func _check(cond: bool, what: String) -> void:
    if not cond:
        all_ok = false
        print("[cut] FAIL: ", what)


func _frames(n: int) -> void:
    for i in n:
        await get_tree().process_frame


func _ready():
    var game = load("res://scenes/game.tscn").instantiate()
    add_child(game)
    await _frames(5)
    var origin := Vector3(60, game.terrain.height_at(60, 60), 60)
    var t := FellingTree.new()
    game.add_child(t)
    t.build(origin, Vector3.RIGHT)
    await _frames(5)

    var player = game.player
    # stand 2.2 m west of the trunk, facing +X (the intended notch aim)
    player.global_position = Vector3(origin.x - 2.2, origin.y + 0.2, origin.z)
    player.look_yaw = atan2(-1.0, 0.0)      # facing = -basis.z = +X
    player.rotation.y = player.look_yaw
    player.cutting = true

    for i in 400:
        await _frames(1)
        if t.has_notch:
            break
    _check(t.has_notch, "first hold makes the notch cut")
    _check(t.notch_dir.distance_to(Vector3(1, 0, 0)) < 0.2, "notch aims +X")
    _check(not t.cut, "tree still standing after the notch")

    # now walk around to the BACK side (east, facing west — exactly opposite
    # the notch) and keep sawing: the back cut must still fall +X
    var back := origin + Vector3(2.2, 0.2, 0)
    player.global_position = Vector3(back.x, origin.y + 0.2, back.z)
    player.look_yaw = atan2(1.0, 0.0)       # facing = -basis.z = -X
    player.rotation.y = player.look_yaw
    for i in 700:
        await _frames(1)
        if t.fell:
            break
    _check(t.fell, "back cut fells the tree")
    var disp: Vector3 = t.bodies[0].global_position - origin
    var hd := Vector2(disp.x, disp.z).normalized()
    _check(hd.dot(Vector2(1, 0)) > 0.7, "falls along the notch (+X), not the last look")
    _check(hd.dot(Vector2(0, 1)) < 0.3, "does not fall toward the final facing")

    # Phase 2.6 — bucking at chosen points, no random scatter
    var logs_before: int = game.logs.size()
    _check(t.buck_cut(t.buck_point(3.0)) != null, "first buck makes a log")
    _check(t.buck_cut(t.buck_point(2.5)) == null, "too-short remaining segment is refused")
    _check(t.buck_cut(t.buck_point(1.0)) != null, "second buck makes a log")
    _check(game.logs.size() == logs_before + 2, "bucked logs joined the economy list")
    _check(t.buck_points.size() == 2, "buck points recorded on the tree")
    var last_log: LogProp = game.logs[game.logs.size() - 1]
    _check(last_log.value == WoodSpecies.log_value(t.species),
            "bucked log is priced by its species")

    print("[cut] === Phase 2.5 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 1)
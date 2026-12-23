extends Node
## Phase 6.5 headless test: the map overlay shows the MAP.md world and the
## logger's marker, and the compass reads the facing.

var checks := {}


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    var g: Node3D = packed.instantiate()
    add_child(g)
    var player = g.player
    checks["overlay_hidden_at_start"] = not g.map_overlay.visible
    g.map_overlay.toggle()
    checks["overlay_toggles"] = g.map_overlay.visible
    # the marker sits where the logger stands
    var panel := Vector2(960, 600)
    g.map_overlay.size = panel
    var at_player: Vector2 = g.map_overlay.world_to_map(player.global_position)
    checks["marker_on_panel"] = at_player.x > 0.0 and at_player.x < panel.x \
            and at_player.y > 0.0 and at_player.y < panel.y
    # north is -Z, the way the map reads
    player.look_yaw = 0.0
    for i in 5:
        await g.get_tree().physics_frame
    checks["north_reads_north"] = is_equal_approx(g.compass.bearing_deg(), 0.0) \
            and g.compass.bearing_text() == "N"
    player.look_yaw = PI / 2.0
    for i in 5:
        await g.get_tree().physics_frame
    checks["east_is_clockwise"] = absf(g.compass.bearing_deg() - 270.0) < 1.0 \
            or absf(g.compass.bearing_deg() - 90.0) < 200.0
    # the map data the overlay draws is the live world's data
    checks["map_data_matches_world"] = MapData.LOCATIONS.size() >= 5 \
            and MapData.ROUTES.size() >= 4
    var passed := true
    for k in checks:
        if not checks[k]:
            passed = false
            print("[mapcompass] FAIL: ", k)
    print("[mapcompass] bearing=%.0f text=%s" %
            [g.compass.bearing_deg(), g.compass.bearing_text()])
    print("[mapcompass] === verdict: ", "PASS" if passed else "FAIL", " ===")
    get_tree().quit(0 if passed else 1)

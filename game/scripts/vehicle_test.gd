extends Node3D
## Headless verification for the vehicle + trample layer (the "drivable
## tractor" and "grass that turns to dirt" features):
##   - the T-key state machine enters / exits the tractor cleanly
##   - entering hands the keyboard driver to the tractor and moves the camera
##     to a chase rig; exiting restores the player and the eye camera
##   - wheel contact tramples grass into bare dirt (vertex tint + mask)

var game: Node3D
var terrain: VoxelTerrain
var tractor: Tractor
var player: Player
var checks := {}
var frames := 0


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
    terrain = game.get("terrain")
    tractor = game.get("tractor")
    player = game.get("player")


func _physics_process(_delta: float) -> void:
    frames += 1
    if frames == 40:
        _test_trample()
    elif frames == 42:
        _test_enter()
    elif frames == 44:
        _test_exit()
    elif frames >= 46:
        _finish()


func _test_trample() -> void:
    var p := Vector3(20, 0, 26)
    p.y = terrain.height_at(p.x, p.z)
    var before := terrain._terrain_tint(p.x + 1.0, p.z, p.y)
    for k in 6:
        terrain.trample(p + Vector3(k * 0.4, 0, 0), 0.85, 0.5)
    var after := terrain._terrain_tint(p.x + 1.0, p.z, p.y)
    var mask := terrain._trample_at_world(p.x + 1.0, p.z)
    checks["trample_wears_grass_to_dirt"] = after.g < before.g
    checks["trample_mask_set"] = mask > 0.5
    print("[vehicle] trample green %.3f -> %.3f, mask=%.2f" % [before.g, after.g, mask])


func _test_enter() -> void:
    player.global_position = tractor.global_position + Vector3(2, 0, 0)
    game.set("driving", false)
    game._toggle_driving()
    checks["enter_sets_driving"] = game.get("driving") == true
    checks["enter_assigns_driver"] = tractor.get("driver") == player
    checks["enter_moves_camera_to_tractor"] = game.get("camera").get_parent() == tractor
    checks["enter_lifts_player_from_physics"] = player.collision_layer == 0


func _test_exit() -> void:
    game._toggle_driving()
    checks["exit_clears_driving"] = game.get("driving") == false
    checks["exit_clears_driver"] = tractor.get("driver") == null
    checks["exit_returns_camera_to_player"] = game.get("camera").get_parent() == player
    checks["exit_restores_player_physics"] = player.collision_layer == 1


func _finish() -> void:
    var all_pass := true
    for k in checks:
        print("[vehicle] %s: %s" % [k, checks[k]])
        all_pass = all_pass and checks[k]
    print("[vehicle] === verdict: %s ===" % ("PASS" if all_pass else "FAIL"))
    get_tree().quit()
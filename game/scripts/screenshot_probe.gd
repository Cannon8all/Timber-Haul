extends Node
## Dev probe (not gameplay): instantiates the real game scene, waits for the
## renderer to settle, then saves PNG screenshots of three vantage points and
## quits. Run with a display:
##   godot --path game res://scenes/screenshot_probe.tscn --resolution 1280x720

var game: Node


func _ready() -> void:
    # DisplayServer.window_set_size(Vector2i(1280, 720))  # A-B test
    var scene := load("res://scenes/game.tscn") as PackedScene
    game = scene.instantiate()
    add_child(game)
    _run_shots()


func _run_shots() -> void:
    for i in 12:
        await get_tree().process_frame
    var p: Vector3 = game.player.global_position
    await _shoot("overview", Vector3(16, 16, 42), Vector3(16, 2, 14))
    await _shoot("eye", p + Vector3(0, 1.6, 0), p + Vector3(0, 0.8, -6))
    await _shoot("edge", Vector3(-9, 4, -9), Vector3(16, 2, 16))
    await _shoot("closeup", Vector3(17, 5, 27), Vector3(17, 1, 19))
    get_tree().quit()


func _shoot(shot_name: String, from: Vector3, to: Vector3) -> void:
    # the game's own player camera yields to the probe camera
    var game_cam: Variant = game.get("camera")
    if game_cam is Camera3D:
        (game_cam as Camera3D).current = false
    var cam := Camera3D.new()
    add_child(cam)
    cam.current = true
    cam.position = from
    cam.look_at_from_position(from, to, Vector3.UP)
    await get_tree().process_frame
    await get_tree().process_frame
    var img := get_viewport().get_texture().get_image()
    if img == null:
        push_error("viewport texture unavailable for " + shot_name)
    else:
        img.save_png("/tmp/shot_%s.png" % shot_name)
        print("saved /tmp/shot_%s.png" % shot_name)
    cam.queue_free()
    await get_tree().process_frame
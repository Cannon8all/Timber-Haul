extends Node
## Phase 7.3 headless test: the synthesised sound bed exists, the engine
## note pitches with speed and load, the saw runs while cutting, and the
## crash/thud/creak players fire on their events.

var checks := {}


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    var g: Node3D = packed.instantiate()
    add_child(g)
    var sounds = g.sounds
    checks["sound_bed_built"] = sounds != null and sounds.engine_player != null \
            and sounds.saw_player != null and sounds.rain_player != null
    checks["streams_synthesised"] = sounds.engine_player.stream != null \
            and sounds.saw_player.stream != null \
            and sounds.rain_player.stream != null \
            and sounds.engine_player.stream.data.size() > 100
    # engine pitch lifts with speed and load
    var tr = g.tractor
    # the tractor recomputes speed_mps from its own physics every tick, so
    # drive it for real: velocity first, pitch read after the tick
    tr.linear_velocity = Vector3.ZERO
    await g.get_tree().physics_frame
    var idle: float = sounds.engine_player.pitch_scale
    tr.linear_velocity = Vector3(0, 0, -5.0)
    await g.get_tree().physics_frame
    await g.get_tree().physics_frame
    var fast: float = sounds.engine_player.pitch_scale
    checks["engine_pitches_with_speed"] = fast > idle + 0.2
    var fake_log := LogProp.new()
    g.trailer.add_child(fake_log)   # in-tree or its position is a no-op
    g.trailer.loaded_logs.append(fake_log)
    # on the bed or the spill watch eats it before the pitch reads it
    fake_log.global_position = g.trailer.global_position + Vector3(0, 0.9, 0)
    await g.get_tree().physics_frame
    var loaded: float = sounds.engine_player.pitch_scale
    checks["engine_pitches_with_load"] = loaded > fast + 0.05
    # the saw runs exactly while a cut is running
    checks["saw_idle"] = not sounds.saw_player.playing
    # stand at the tree so the cut target survives a tick
    var t = g.trees[0]
    var tree_xz := Vector2(t.position.x, t.position.z)
    var dir: Vector2 = (tree_xz - Vector2(g.player.global_position.x,
            g.player.global_position.z)).normalized()
    var stand := tree_xz - dir * 2.2
    g.player.global_position = Vector3(stand.x,
            g.terrain.height_at(stand.x, stand.y) + 0.1, stand.y)
    g.player.look_yaw = atan2(-dir.x, -dir.y)
    await g.get_tree().physics_frame
    g.player.cutting = true
    await g.get_tree().physics_frame
    checks["saw_runs_while_cutting"] = sounds.saw_player.playing
    g.player.cutting = false
    for i in 3:
        await g.get_tree().physics_frame
    checks["saw_stops_with_cut"] = not sounds.saw_player.playing
    # events fire their players
    sounds.crash_play()
    checks["crash_fires"] = sounds.crash_player.playing
    sounds.thud_play()
    checks["thud_fires"] = sounds.thud_player.playing
    # rain loops while it rains
    g.weather.set_raining(true)
    await g.get_tree().physics_frame
    checks["rain_loops_in_rain"] = sounds.rain_player.playing
    g.weather.set_raining(false)
    await g.get_tree().physics_frame
    checks["rain_stops_when_clear"] = not sounds.rain_player.playing
    var passed := true
    for k in checks:
        if not checks[k]:
            passed = false
            print("[sound] FAIL: ", k)
    print("[sound] idle=%.2f fast=%.2f loaded=%.2f" % [idle, fast, loaded])
    print("[sound] === verdict: ", "PASS" if passed else "FAIL", " ===")
    get_tree().quit(0 if passed else 1)

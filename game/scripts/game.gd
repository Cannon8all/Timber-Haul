extends Node3D
const Tex := preload("res://scripts/textures.gd")
## M1 vertical-slice orchestrator: one hill, a stand of trees, the player,
## and the mill sell loop. (Tractor, missions and weather layer on later.)

@export var tree_count := 6

var terrain: VoxelTerrain
var trees: Array[FellingTree] = []
var player: Player
var camera: Camera3D
var tractor: Tractor
var trailer: Trailer

## Driving (T key): the player hops into the tractor, tows the trailer and
## wrecks the grass into a dirt trail wherever the wheels go.
var driving := false

## M1.5 side missions
var mission_winch: MissionWinch
var mission_clear: MissionClear
var mission_rush: MissionRush

## Economy
const LOG_VALUE := 25                   ## $ per log delivered to the mill
var money := 0
var logs: Array[LogProp] = []           ## world logs (carried ones stay here too)
var mill_zone: Area3D
var mill_pos := Vector2(27, 27)         ## valley corner, lowest ground
var hud_label: Label
var _debug_label: Label                    ## F3 overlay (phase 0.4)
var _debug_overlay := false
var _debug_tick := 0.0
signal money_changed(amount: int)

@export var forest_tree_count := 520    ## (legacy) kept for save-compat; scatter is density-driven now

const MOUSE_SENS := 0.0025              ## radians per pixel of mouse motion
var _camera_pitch := 0.0

## Deterministic stand positions (world meters, 32x32 hill) — same ground the
## M0 benchmark proved out, plus one more so the slice has a few extra trees.
const TREE_SPOTS := [
    Vector2(8, 6), Vector2(23, 4), Vector2(4, 22),
    Vector2(16, 25), Vector2(26, 14), Vector2(12, 17),
]
const TREE_SEGS := [7, 8, 6, 7, 6, 7]
const TREE_MASS := [60.0, 75.0, 45.0, 60.0, 45.0, 60.0]


func _ready() -> void:
    terrain = VoxelTerrain.new()
    # The big map: 512 cells @ 0.5 m = 256 m x 256 m (~64x the M1 area). The
    # home 32 m box stays bit-identical to the M1 hill (tests/landmarks), the
    # rest rolls into hills. Chunks grow to 16 so node count stays sane.
    terrain.terrain_shape = "bigmap"
    terrain.grid_size = 512
    terrain.chunk_size = 16
    terrain.ground_texture = Tex.ground()   # fine world-space ground detail
    add_child(terrain)
    _build_environment()
    _build_walls()
    _spawn_trees()
    _spawn_player()
    _spawn_camera()
    _spawn_tractor_and_trailer()
    _build_mill()
    _build_shack()
    _spawn_forest()
    _build_backdrop()
    _build_hud()
    _spawn_missions()
    for t in trees:
        t.felled.connect(_on_tree_felled)
    # Phase 0.4 — opt-in stdout stats for perf baselines: TIMBER_DEBUG_STATS=1
    # prints the overlay figures every 2 s during a normal run.
    if OS.get_environment("TIMBER_DEBUG_STATS") == "1":
        var stats_timer := Timer.new()
        stats_timer.wait_time = 2.0
        stats_timer.timeout.connect(_print_debug_stats)
        add_child(stats_timer)
        stats_timer.start()


## M1.5: the three side missions. Each is self-contained; they report back
## through `completed(reward)` and the game pays out + refreshes the HUD.
func _spawn_missions() -> void:
    mission_winch = MissionWinch.new()
    mission_winch.terrain = terrain
    add_child(mission_winch)
    mission_clear = MissionClear.new()
    mission_clear.terrain = terrain
    add_child(mission_clear)
    mission_rush = MissionRush.new()
    mission_rush.terrain = terrain
    add_child(mission_rush)
    for m in [mission_winch, mission_clear, mission_rush]:
        m.completed.connect(_on_mission_completed)
    mission_winch.setback.connect(_on_mission_setback)


func _on_mission_completed(reward: int) -> void:
    money += reward
    money_changed.emit(money)
    _update_hud()


## A winch failure (truck slid away) costs a recovery fee — failure always
## has a price, but the mission stays recoverable (GDD: no softlocks).
func _on_mission_setback(_reason: String) -> void:
    money -= MissionWinch.RECOVERY_FEE
    money_changed.emit(money)
    _update_hud()


func _spawn_tractor_and_trailer() -> void:
    tractor = Tractor.new()
    add_child(tractor)
    tractor.terrain = terrain   # so wheel grip tracks the weather (M1.6)
    # Parked EAST of the player spawn (16,29). The first attempt (16,28) sat
    # directly on the player's northward walking path toward the trees and
    # 1 m from the spawn, blocking movement (broke the M1.1 walk check).
    var h1 := terrain.height_at(22, 29)
    tractor.global_position = Vector3(22, h1 + 0.7, 29)
    trailer = Trailer.new()
    add_child(trailer)
    # parked behind the tractor; game.gd script-follows it from here on
    # (the old Generic6DOF hitch joint was unreliable under load)
    trailer.global_position = Vector3(22, h1 + 0.7, 32.15)


## Scripted trailer follow: lerp the trailer toward a point behind the
## tractor and yaw it to face the tractor. Reliable (no joint to blow up).
const TRAILER_HITCH_DIST := 3.15
const TRAILER_FOLLOW_SPEED := 8.0  # lerp rate per second


func _update_trailer_follow(delta: float) -> void:
    if tractor == null or trailer == null:
        return
    var fwd := -tractor.global_transform.basis.z
    fwd.y = 0.0
    if fwd.length() < 0.1:
        return
    fwd = fwd.normalized()
    var target := tractor.global_position - fwd * TRAILER_HITCH_DIST
    target.y = terrain.height_at(target.x, target.z) + trailer.rest_height
    var alpha := clampf(TRAILER_FOLLOW_SPEED * delta, 0.0, 1.0)
    trailer.global_position = trailer.global_position.lerp(target, alpha)
    var to_tractor := tractor.global_position - trailer.global_position
    to_tractor.y = 0.0
    if to_tractor.length() > 0.2:
        var target_yaw := atan2(-to_tractor.x, -to_tractor.z)
        trailer.rotation.y = lerp_angle(trailer.rotation.y, target_yaw, alpha)


## Position-based mill check (the trailer is a Node3D now, not a physics body).
func _trailer_at_mill() -> bool:
    if trailer == null or mill_zone == null:
        return false
    var tp := trailer.global_position
    var mp := mill_zone.global_position
    return abs(tp.x - mp.x) < 3.5 and abs(tp.z - mp.z) < 3.5


## T — hop in / out of the tractor. While driving, WASD steers (the tractor
## reads the input itself via `driver`), the player is lifted out of physics
## so the rig never shoves them, and the camera becomes a chase cam.
func _toggle_driving() -> void:
    if tractor == null or player == null:
        return
    if not driving:
        if player.global_position.distance_to(tractor.global_position) > 4.0:
            return   # must be standing beside it
        driving = true
        tractor.driver = player
        player.collision_layer = 0          # the rig must not shove the player
        player.set_physics_process(false)
        camera.get_parent().remove_child(camera)   # add_child won't reparent
        tractor.add_child(camera)
        camera.position = Vector3(0, 3.1, 6.4)
        camera.rotation = Vector3(-0.18, 0, 0)
        print("[game] got in the tractor — WASD to drive, T to step out")
    else:
        driving = false
        tractor.driver = null
        tractor.throttle = 0.0
        tractor.steer_input = 0.0
        tractor.engine_force = 0.0
        tractor.brake = 3.0
        var side := tractor.global_transform.basis.x * 2.7
        player.global_position = tractor.global_position + side
        player.global_position.y = terrain.height_at(player.global_position.x, player.global_position.z) + 0.2
        player.collision_layer = 1
        player.set_physics_process(true)
        camera.get_parent().remove_child(camera)
        player.add_child(camera)
        camera.position = Vector3(0, 1.6, 0)
        camera.rotation = Vector3(_camera_pitch, 0, 0)
        print("[game] stepped out of the tractor")
    _update_hud()


## Rear-wheel ground contact: wear a dirt trail wherever the tractor drives.
func _wheel_trample() -> void:
    if terrain == null:
        return
    for i in [2, 3]:   # rear drive wheels
        var w: VehicleWheel3D = tractor.wheels[i]
        terrain.trample(w.global_position, 0.85, 0.5)


func _physics_process(_delta: float) -> void:
    _update_trailer_follow(_delta)
    # Context actions live here (game knows about the trailer; the player
    # only knows about logs).
    if InputMap.has_action("pickup_log") and Input.is_action_just_pressed("pickup_log"):
        if not _try_load_trailer():
            player.try_pickup_log()
    if InputMap.has_action("drop_log") and Input.is_action_just_pressed("drop_log"):
        if not player.carried_logs.is_empty():
            player.drop_log()
        else:
            _try_unload_trailer()
    # T — hop in / out of the tractor (only when standing beside it)
    if InputMap.has_action("toggle_vehicle") and Input.is_action_just_pressed("toggle_vehicle") \
            and player != null:
        _toggle_driving()
    # While driving, the rear wheels chew the ground into dirt ruts + trample.
    if driving and tractor != null and tractor.speed_mps > 0.4:
        _wheel_trample()
    # M1.5 mission interactions (winch hook + saw the blocked trunk)
    _update_mission_interactions()
    # Mill delivery: walk into the zone while carrying and the logs sell.
    if player != null and mill_zone != null and mill_zone.overlaps_body(player):
        # the rush load delivers first (pulled from the carry so it isn't
        # also sold as a $0 log)
        if mission_rush != null:
            mission_rush.try_deliver(player)
        if not player.carried_logs.is_empty():
            _deliver_carried()
    # Trailer delivery: position-based (the trailer is a Node3D now).
    if trailer != null and not trailer.loaded_logs.is_empty() and _trailer_at_mill():
        _sell_trailer_logs()
    # Phase 0.4 — refresh the F3 overlay a few times a second while visible
    if _debug_overlay:
        _debug_tick += _delta
        if _debug_tick >= 0.25:
            _debug_tick = 0.0
            _debug_label.text = _debug_stats_text()


func _update_mission_interactions() -> void:
    if player == null:
        return
    # (a) Winch: beside the stranded truck, hook it with the winch key.
    if mission_winch != null and not mission_winch.done \
            and mission_winch.truck != null and is_instance_valid(mission_winch.truck) \
            and InputMap.has_action("winch") \
            and Input.is_action_just_pressed("winch") \
            and player.global_position.distance_to(mission_winch.truck.global_position) < 4.5:
        mission_winch.try_winch()
    # (b) Clear: beside the fallen trunk, one saw stroke per cut press.
    if mission_clear != null and not mission_clear.done \
            and player.global_position.distance_to(mission_clear.road_pos) < 3.5 \
            and InputMap.has_action("cut") \
            and Input.is_action_just_pressed("cut"):
        mission_clear.cut_section()


## Load one carried log onto the trailer (player must be near it).
func _try_load_trailer() -> bool:
    if trailer == null or player.carried_logs.is_empty():
        return false
    if player.global_position.distance_to(trailer.global_position) > 4.0:
        return false
    var log: LogProp = player.carried_logs.back()
    if trailer.try_load(log):
        player.carried_logs.pop_back()
        player.logs_changed.emit(player.carried_logs.size())
        _update_hud()
        return true
    return false


## Unload one log from the trailer into the world (player must be near it).
func _try_unload_trailer() -> bool:
    if trailer == null or trailer.loaded_logs.is_empty():
        return false
    if player.global_position.distance_to(trailer.global_position) > 4.0:
        return false
    var drop := player.global_position + player.facing() * 2.0
    drop.y = terrain.height_at(drop.x, drop.z) + 0.35
    var log := trailer.try_unload(self, drop)
    if log != null:
        _update_hud()
        return true
    return false


## Sell everything on the trailer when it rolls into the mill zone.
func _sell_trailer_logs() -> void:
    var count := trailer.loaded_logs.size()
    var total := 0
    for log in trailer.loaded_logs:
        if is_instance_valid(log):
            total += log.value
            log.queue_free()
    trailer.loaded_logs.clear()
    money += total
    money_changed.emit(money)
    print("[game] trailer delivered %d log(s) for $%d — balance $%d" % [count, total, money])
    _update_hud()


## A felled tree yields 2-3 logs scattered along its fall direction.
func _on_tree_felled(tree: FellingTree) -> void:
    var dir := Vector3.ZERO
    if tree.bodies.size() > 0:
        dir = tree.bodies[tree.bodies.size() - 1].global_position - tree.global_position
        dir.y = 0.0
    if dir.length_squared() < 0.01:
        dir = Vector3.FORWARD
    dir = dir.normalized()
    var n := 2 + randi() % 2
    for i in n:
        var log := LogProp.new()
        log.value = LOG_VALUE
        add_child(log)
        var along := 1.5 + float(i) * 1.3
        var lateral := randf_range(-0.7, 0.7)
        var p := tree.global_position + dir * along + Vector3(-dir.z, 0, dir.x) * lateral
        p.y = terrain.height_at(p.x, p.z) + 0.35
        log.global_position = p
        logs.append(log)


func _build_mill() -> void:
    var h := terrain.height_at(mill_pos.x, mill_pos.y)
    mill_zone = Area3D.new()
    mill_zone.collision_mask = 1  # spots the player (layer 1)
    mill_zone.position = Vector3(mill_pos.x, h + 1.5, mill_pos.y)
    var col := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(7, 4, 7)
    col.shape = box
    mill_zone.add_child(col)
    add_child(mill_zone)
    var mill := MeshInstance3D.new()  # sawmill shed beside the zone
    var mbox := BoxMesh.new()
    mbox.size = Vector3(4, 3, 4)
    mill.mesh = mbox
    mill.position = Vector3(mill_pos.x, h + 1.5, mill_pos.y + 5.0)
    var mill_mat := StandardMaterial3D.new()
    mill_mat.albedo_color = Color.WHITE   # sawn timber — plank texture carries colour
    mill_mat.roughness = 1.0
    mill_mat.albedo_texture = Tex.planks()
    mill.material_override = mill_mat
    add_child(mill)
    var mill_roof := MeshInstance3D.new()
    var prism := PrismMesh.new()
    prism.size = Vector3(4.5, 1.2, 4.5)
    mill_roof.mesh = prism
    mill_roof.position = Vector3(mill_pos.x, h + 3.0 + 0.6, mill_pos.y + 5.0)
    var roof_mat := StandardMaterial3D.new()
    roof_mat.albedo_color = Color(0.32, 0.24, 0.17)
    roof_mat.roughness = 1.0
    mill_roof.material_override = roof_mat
    add_child(mill_roof)


func _deliver_carried() -> void:
    var delivered := player.carried_logs.size()
    if delivered == 0:
        return
    var total := 0
    for log in player.carried_logs:
        if is_instance_valid(log):
            total += log.value
            log.queue_free()  # removes it from the carry point too
    player.carried_logs.clear()
    player.logs_changed.emit(0)
    money += total
    money_changed.emit(money)
    print("[game] delivered %d log(s) for $%d — balance $%d" % [delivered, total, money])


func _build_hud() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)
    hud_label = Label.new()
    hud_label.position = Vector2(12, 10)
    _style_hud_text(hud_label)
    layer.add_child(hud_label)
    # controls panel, bottom-left: the slice used to assume players knew this
    var help := Label.new()
    help.text = ("WASD — walk / drive      Mouse — look  (click to capture, ESC or right-click to free)\n" \
        + "Hold E at a tree — cut it      F — pick up / load a log      Q — drop / unload\n" \
        + "T — get in / out of the tractor      G — winch      F5 — save      F9 — load\n" \
        + "Goal: cut timber, load the trailer, drive it to the mill ($25/log). Missions pay extra.")
    help.anchor_left = 0.0
    help.anchor_top = 1.0
    help.anchor_right = 0.0
    help.anchor_bottom = 1.0
    help.offset_left = 12.0
    help.offset_top = -110.0
    help.offset_right = 760.0
    help.offset_bottom = -12.0
    _style_hud_text(help)
    layer.add_child(help)
    # crosshair so aiming at a trunk to cut it is obvious
    var dot := ColorRect.new()
    dot.color = Color(1, 1, 1, 0.85)
    dot.size = Vector2(4, 4)
    var vs := get_viewport().get_visible_rect().size
    dot.position = vs / 2.0 - Vector2(2, 2)
    layer.add_child(dot)
    # Phase 0.4 — F3 debug overlay: FPS, loaded chunks, rigid bodies, position
    _debug_label = Label.new()
    _debug_label.anchor_left = 1.0
    _debug_label.anchor_right = 1.0
    _debug_label.offset_left = -380.0
    _debug_label.offset_right = -12.0
    _debug_label.offset_top = 12.0
    _debug_label.offset_bottom = 150.0
    _debug_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    _debug_label.visible = false
    _style_hud_text(_debug_label)
    layer.add_child(_debug_label)
    money_changed.connect(func(_a: int) -> void: _update_hud())
    player.logs_changed.connect(func(_c: int) -> void: _update_hud())
    _update_hud()


func _style_hud_text(label: Label) -> void:
    label.add_theme_color_override("font_color", Color(1, 1, 1, 0.96))
    label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
    label.add_theme_constant_override("outline_size", 3)
    label.add_theme_font_size_override("font_size", 16)


func _update_hud() -> void:
    if hud_label == null:
        return
    var trailer_n := trailer.loaded_logs.size() if trailer != null else 0
    var drive_tag := "   [DRIVING — T to exit]" if driving else ""
    hud_label.text = "Money: $%d   Carried: %d/%d   Trailer: %d/%d — deliver to the mill%s" % [
        money, player.carried_logs.size(), Player.MAX_CARRY, trailer_n, Trailer.MAX_LOGS, drive_tag]


## Phase 0.4 — figures for the F3 overlay and the optional stdout stats.
func _debug_stats_text() -> String:
    var chunks := terrain.loaded_chunks() if terrain != null else 0
    var total := terrain.chunks_x * terrain.chunks_z if terrain != null else 0
    var pos := player.global_position if player != null else Vector3.ZERO
    var bodies := 0
    if get_tree() != null:
        bodies = _count_rigid_bodies(get_tree().get_root())
    return "FPS: %d\nChunks loaded: %d / %d\nRigid bodies: %d\nPlayer: %.1f, %.1f, %.1f" % [
        roundi(Engine.get_frames_per_second()), chunks, total, bodies, pos.x, pos.y, pos.z]


func _count_rigid_bodies(node: Node) -> int:
    var n := 1 if node is RigidBody3D else 0
    for child in node.get_children():
        n += _count_rigid_bodies(child)
    return n


func _print_debug_stats() -> void:
    print("[stats] ", _debug_stats_text().replace("\n", "  "))


## Invisible boundary walls (port of the M0 benchmark): walking off the world
## would be a softlock, and the GDD forbids those.
func _build_walls() -> void:
    var span := terrain.world_size()
    var h := 8.0
    var t := 0.5
    var walls := [
        {"pos": Vector3(span / 2.0, h / 2.0, -t), "size": Vector3(span + 2, h, t)},
        {"pos": Vector3(span / 2.0, h / 2.0, span + t), "size": Vector3(span + 2, h, t)},
        {"pos": Vector3(-t, h / 2.0, span / 2.0), "size": Vector3(t, h, span + 2)},
        {"pos": Vector3(span + t, h / 2.0, span / 2.0), "size": Vector3(t, h, span + 2)},
    ]
    for w in walls:
        var body := StaticBody3D.new()
        body.collision_layer = 1
        body.collision_mask = 1
        var cs := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = w.size
        cs.shape = box
        body.add_child(cs)
        body.position = w.pos
        add_child(body)


func _spawn_trees() -> void:
    for i in tree_count:
        var t := FellingTree.new()
        t.segment_count = TREE_SEGS[i % TREE_SEGS.size()]
        t.trunk_mass = TREE_MASS[i % TREE_MASS.size()]
        add_child(t)  # in-tree BEFORE build() so joint paths resolve
        var pos := Vector3(TREE_SPOTS[i % TREE_SPOTS.size()].x, 0, TREE_SPOTS[i % TREE_SPOTS.size()].y)
        pos.y = terrain.height_at(pos.x, pos.z)
        t.build(pos)
        trees.append(t)


func _spawn_player() -> void:
    player = Player.new()
    add_child(player)
    var spawn := Vector2(16, 29)
    player.global_position = Vector3(spawn.x, terrain.height_at(spawn.x, spawn.y) + 0.2, spawn.y)


func _spawn_camera() -> void:
    camera = Camera3D.new()
    camera.position = Vector3(0, 1.6, 0)  # eye height, looks -Z (player facing)
    camera.far = 4000.0                   # the 256 m map + 1 km backdrop rings
    player.add_child(camera)


## M1.4 farm shack: the home base / spawn landmark, just behind the player
## start (they face north toward the trees; the shack is "home" to the south).
## Placeholder cabin — wooden box + prism roof — with solid collision.
func _build_shack() -> void:
    var sx := 16.0
    var sz := 32.0
    var h := terrain.height_at(sx, sz)
    var wood := StandardMaterial3D.new()
    wood.albedo_color = Color.WHITE
    wood.roughness = 1.0
    wood.albedo_texture = Tex.planks()
    var body := MeshInstance3D.new()
    var bmesh := BoxMesh.new()
    bmesh.size = Vector3(3.0, 2.2, 3.0)
    body.mesh = bmesh
    body.material_override = wood
    body.position = Vector3(sx, h + 1.1, sz)
    add_child(body)
    var roof := MeshInstance3D.new()
    var rmesh := PrismMesh.new()
    rmesh.size = Vector3(3.4, 1.1, 3.4)
    roof.mesh = rmesh
    var roof_mat := StandardMaterial3D.new()
    roof_mat.albedo_color = Color(0.30, 0.22, 0.16)
    roof_mat.roughness = 1.0
    roof.material_override = roof_mat
    roof.position = Vector3(sx, h + 2.2 + 0.55, sz)
    add_child(roof)
    var col_body := StaticBody3D.new()
    col_body.collision_layer = 1
    col_body.collision_mask = 1
    var cs := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(3.0, 2.2, 3.0)
    cs.shape = box
    col_body.add_child(cs)
    col_body.position = Vector3(sx, h + 1.1, sz)
    add_child(col_body)


# =====================================================================
# M1.4 — Save / load: the entire game state to a JSON file.
# =====================================================================

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 1


func _v3_arr(v: Vector3) -> Array:
    return [v.x, v.y, v.z]


## Gather the whole game state into a JSON-serialisable dictionary.
func collect_state() -> Dictionary:
    var heights_arr := []
    heights_arr.resize(terrain.heights.size())
    for i in terrain.heights.size():
        heights_arr[i] = terrain.heights[i]
    var raw_arr := []
    raw_arr.resize(terrain.raw_heights.size())
    for i in terrain.raw_heights.size():
        raw_arr[i] = terrain.raw_heights[i]

    var trees_arr: Array = []
    for t in trees:
        trees_arr.append({
            "segs": t.segment_count,
            "mass": t.trunk_mass,
            "origin": _v3_arr(t.global_position),
            "fall_dir": _v3_arr(t._fall_dir),
            "cut": t.cut,
            "fell": t.fell,
        })

    var logs_arr: Array = []
    for n in get_tree().get_nodes_in_group("logs"):
        var log := n as LogProp
        if log == null or not is_instance_valid(log):
            continue
        var where := "world"
        if log.carrier != null:
            where = "carried"
        elif trailer != null and log.get_parent() == trailer:
            where = "trailer"
        logs_arr.append({
            "pos": _v3_arr(log.global_position),
            "value": log.value,
            "where": where,
        })

    var player_d := {}
    if player != null:
        player_d = {"pos": _v3_arr(player.global_position), "yaw": player.rotation.y}
    var tractor_d := {}
    if tractor != null:
        tractor_d = {
            "pos": _v3_arr(tractor.global_position),
            "euler": [tractor.rotation.x, tractor.rotation.y, tractor.rotation.z],
        }
    var trailer_d := {}
    if trailer != null:
        trailer_d = {"pos": _v3_arr(trailer.global_position), "yaw": trailer.rotation.y}

    return {
        "version": SAVE_VERSION,
        "money": money,
        "terrain_heights": heights_arr,
        "terrain_raw": raw_arr,
        "trees": trees_arr,
        "player": player_d,
        "tractor": tractor_d,
        "trailer": trailer_d,
        "logs": logs_arr,
    }


## Write the full state to `path` (JSON, full float precision). True on success.
func save_game(path: String = SAVE_PATH) -> bool:
    var txt := JSON.stringify(collect_state(), "", false, true)
    var f := FileAccess.open(path, FileAccess.WRITE)
    if f == null:
        push_error("[save] cannot write %s (err %d)" % [path, FileAccess.get_open_error()])
        return false
    f.store_string(txt)
    f.close()
    print("[save] wrote %d bytes -> %s" % [txt.length(), path])
    return true


## Restore the full state from `path`. True on success.
func load_game(path: String = SAVE_PATH) -> bool:
    var f := FileAccess.open(path, FileAccess.READ)
    if f == null:
        push_error("[load] cannot read %s (err %d)" % [path, FileAccess.get_open_error()])
        return false
    var txt := f.get_as_text()
    f.close()
    var data: Variant = JSON.parse_string(txt)
    if data == null or not (data is Dictionary):
        push_error("[load] %s is not a valid save" % path)
        return false
    var d: Dictionary = data
    _restore_terrain(d)
    money = int(d.get("money", 0))
    money_changed.emit(money)
    _restore_trees(d)
    _restore_player(d)
    _restore_vehicles(d)
    _restore_logs(d)
    _update_hud()
    print("[load] restored state <- %s" % path)
    return true


func _restore_terrain(d: Dictionary) -> void:
    var ha: Array = d.get("terrain_heights", [])
    var ra: Array = d.get("terrain_raw", [])
    if ha.size() != terrain.heights.size() or ra.size() != terrain.raw_heights.size():
        push_warning("[load] terrain size mismatch — keeping current terrain")
        return
    var h := PackedFloat32Array()
    h.resize(ha.size())
    for i in ha.size():
        h[i] = float(ha[i])
    var raw := PackedFloat32Array()
    raw.resize(ra.size())
    for i in ra.size():
        raw[i] = float(ra[i])
    terrain.restore_saved_heights(h, raw)


func _restore_trees(d: Dictionary) -> void:
    for t in trees:
        if is_instance_valid(t):
            t.queue_free()
    trees.clear()
    var saved: Array = d.get("trees", [])
    for i in saved.size():
        var sd: Dictionary = saved[i]
        var t := FellingTree.new()
        t.segment_count = int(sd.get("segs", TREE_SEGS[i % TREE_SEGS.size()]))
        t.trunk_mass = float(sd.get("mass", TREE_MASS[i % TREE_MASS.size()]))
        add_child(t)  # in-tree BEFORE build() so joint paths resolve
        var o: Array = sd.get("origin", [0, 0, 0])
        t.build(Vector3(float(o[0]), float(o[1]), float(o[2])))
        t.felled.connect(_on_tree_felled)
        trees.append(t)
        if bool(sd.get("cut", false)):
            var fd: Array = sd.get("fall_dir", [1, 0, 0])
            t.cut_fell(Vector3(float(fd[0]), 0.0, float(fd[2])))


func _restore_player(d: Dictionary) -> void:
    if player == null:
        return
    var pd: Dictionary = d.get("player", {})
    if pd.is_empty():
        return
    var p: Array = pd.get("pos", [0, 0, 0])
    player.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
    var yaw := float(pd.get("yaw", 0.0))
    player.rotation.y = yaw
    player.look_yaw = yaw


func _restore_vehicles(d: Dictionary) -> void:
    if tractor != null:
        var td: Dictionary = d.get("tractor", {})
        if not td.is_empty():
            var p: Array = td.get("pos", [0, 0, 0])
            tractor.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
            var e: Array = td.get("euler", [0, 0, 0])
            tractor.rotation = Vector3(float(e[0]), float(e[1]), float(e[2]))
    if trailer != null:
        var td: Dictionary = d.get("trailer", {})
        if not td.is_empty():
            var p: Array = td.get("pos", [0, 0, 0])
            trailer.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
            trailer.rotation.y = float(td.get("yaw", 0.0))


func _restore_logs(d: Dictionary) -> void:
    for n in get_tree().get_nodes_in_group("logs"):
        var log := n as LogProp
        if is_instance_valid(log):
            log.queue_free()
    if player != null:
        player.carried_logs.clear()
    if trailer != null:
        trailer.loaded_logs.clear()
    logs.clear()
    var saved: Array = d.get("logs", [])
    for sd in saved:
        var sdd: Dictionary = sd
        var log := LogProp.new()
        log.value = int(sdd.get("value", LOG_VALUE))
        var p: Array = sdd.get("pos", [0, 0, 0])
        var pos := Vector3(float(p[0]), float(p[1]), float(p[2]))
        var where := str(sdd.get("where", "world"))
        if where == "carried" and player != null:
            player.carry_point.add_child(log)
            log.global_position = player.carry_point.global_position
            log.freeze = true
            log.carrier = player
            player.carried_logs.append(log)
        elif where == "trailer" and trailer != null:
            trailer.add_child(log)
            log.freeze = true
            log.carrier = null
            trailer.loaded_logs.append(log)
        else:
            add_child(log)
            log.global_position = pos
            log.freeze = false
            log.carrier = null
        logs.append(log)


## Mouse look + save/load hotkeys. The player has no yaw control of its own
## (tests and save data set look_yaw directly), so the game owns mouse input:
## click captures the pointer, mouse motion turns the player (yaw) and pitches
## the camera, ESC/right-click frees it.
func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion:
        if driving:
            return   # chase cam is fixed while driving; no free-look
        if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and player != null:
            player.look_yaw -= event.relative.x * MOUSE_SENS
            _camera_pitch = clampf(_camera_pitch - event.relative.y * MOUSE_SENS, -1.15, 1.15)
            if camera != null:
                camera.rotation.x = _camera_pitch
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_LEFT:
            Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
        elif event.button_index == MOUSE_BUTTON_RIGHT:
            Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    if event.is_action_pressed("save_game"):
        save_game()
    elif event.is_action_pressed("load_game"):
        load_game()
    elif event is InputEventKey and event.pressed and event.keycode == KEY_F3:
        _debug_overlay = not _debug_overlay
        if _debug_label != null:
            _debug_label.visible = _debug_overlay
            if _debug_overlay:
                _debug_label.text = _debug_stats_text()


## Sky, sun and atmosphere — bright, warm, saturated (reference-art look):
## golden-hour sun, sky ambient, clear sky gradient, no fog on the 32 m map.
func _build_environment() -> void:
    var we := WorldEnvironment.new()
    var env := Environment.new()
    var sm := ProceduralSkyMaterial.new()
    sm.sky_top_color = Color(0.20, 0.44, 0.80)
    sm.sky_horizon_color = Color(0.72, 0.82, 0.90)
    sm.ground_bottom_color = Color(0.45, 0.55, 0.56)
    sm.ground_horizon_color = Color(0.72, 0.82, 0.90)
    var sky := Sky.new()
    sky.sky_material = sm
    env.sky = sky
    env.background_mode = Environment.BG_SKY
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_energy = 0.75
    # no fog: the map is only 32 m across and fog just washed it to haze
    env.fog_enabled = false
    env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
    we.environment = env
    add_child(we)
    var sun := DirectionalLight3D.new()
    # warm golden sun from behind-right of the default view: lights the ground
    # the player looks across and casts long readable tree shadows
    sun.rotation_degrees = Vector3(-58.0, 25.0, 0.0)
    sun.light_color = Color(1.0, 0.93, 0.80)
    sun.shadow_enabled = true
    sun.light_energy = 1.2
    add_child(sun)


## The visual forest: a deterministic MultiMesh scatter filling the whole
## 256 m map (thousands of trees, three draw nodes total). Placement is
## grid-jittered (O(n), no pairwise spacing check) with a noise-driven density
## so there are natural clearings and thickets. The home landmarks stay clear.
func _spawn_forest() -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 20261221        # deterministic — headless tests stay reproducible
    var keeps := [
        {"p": Vector2(16, 29), "r": 11.5},  # player spawn + path north (sunlit yard)
        {"p": Vector2(16, 32), "r": 5.0},   # shack
        {"p": Vector2(22, 29), "r": 4.0},   # tractor
        {"p": mill_pos, "r": 7.0},          # mill yard
        {"p": Vector2(21, 22), "r": 5.0},   # clear-the-track mission
    ]
    for s in TREE_SPOTS:
        keeps.append({"p": s, "r": 4.5})    # the interactive stand
    var span := terrain.world_size()
    var density := FastNoiseLite.new()
    density.seed = 99
    density.fractal_type = FastNoiseLite.FRACTAL_FBM
    density.fractal_octaves = 2
    density.frequency = 0.02          # patchy clearings / thickets across the map
    var cell := 2.6                   # metres between candidate slots
    var spots: Array[Vector2] = []
    for gz in int(span / cell):
        for gx in int(span / cell):
            var px := float(gx) * cell + rng.randf_range(0.15, 0.85) * cell
            var pz := float(gz) * cell + rng.randf_range(0.15, 0.85) * cell
            if px < 1.5 or pz < 1.5 or px > span - 1.5 or pz > span - 1.5:
                continue
            var blocked := false
            for k in keeps:
                if Vector2(px, pz).distance_to(k["p"]) < float(k["r"]):
                    blocked = true
                    break
            if blocked:
                continue
            if density.get_noise_2d(px, pz) < -0.22:
                continue              # natural clearing
            spots.append(Vector2(px, pz))
    # tall slim pines with a two-tier cone canopy (reference-art silhouette)
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.13
    trunk_mesh.bottom_radius = 0.24
    trunk_mesh.height = 5.0
    var trunk_mat := StandardMaterial3D.new()
    trunk_mat.albedo_color = Color.WHITE
    trunk_mat.roughness = 1.0
    trunk_mat.albedo_texture = Tex.bark()
    var lower_mesh := CylinderMesh.new()
    lower_mesh.top_radius = 0.12
    lower_mesh.bottom_radius = 1.30
    lower_mesh.height = 3.4
    var upper_mesh := CylinderMesh.new()
    upper_mesh.top_radius = 0.02
    upper_mesh.bottom_radius = 0.95
    upper_mesh.height = 3.8
    var leaf_mat := StandardMaterial3D.new()
    leaf_mat.albedo_color = Color(0.11, 0.31, 0.13)
    leaf_mat.roughness = 1.0
    leaf_mat.albedo_texture = Tex.leaves()
    var tm := MultiMesh.new()
    tm.mesh = trunk_mesh
    tm.transform_format = MultiMesh.TRANSFORM_3D
    tm.instance_count = spots.size()
    var trunk_mm := MultiMeshInstance3D.new()
    trunk_mm.multimesh = tm
    trunk_mm.material_override = trunk_mat
    trunk_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(trunk_mm)
    var lmm := MultiMesh.new()
    lmm.mesh = lower_mesh
    lmm.transform_format = MultiMesh.TRANSFORM_3D
    lmm.use_colors = true
    lmm.instance_count = spots.size()
    var lower_mm := MultiMeshInstance3D.new()
    lower_mm.multimesh = lmm
    lower_mm.material_override = leaf_mat
    lower_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(lower_mm)
    var umm := MultiMesh.new()
    umm.mesh = upper_mesh
    umm.transform_format = MultiMesh.TRANSFORM_3D
    umm.use_colors = true
    umm.instance_count = spots.size()
    var upper_mm := MultiMeshInstance3D.new()
    upper_mm.multimesh = umm
    upper_mm.material_override = leaf_mat
    upper_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(upper_mm)
    for i in spots.size():
        var p: Vector2 = spots[i]
        var s := 0.75 + float(i * 37 % 100) / 100.0 * 0.95   # per-tree scale 0.75..1.7
        var b := Basis(Vector3.UP, float(i * 53 % 360) * TAU / 360.0)
        var y := terrain.height_at(p.x, p.y)
        tm.set_instance_transform(i, Transform3D(b, Vector3(p.x, y + 2.5 * s, p.y)))
        lmm.set_instance_transform(i, Transform3D(b, Vector3(p.x, y + 4.4 * s, p.y)))
        umm.set_instance_transform(i, Transform3D(b, Vector3(p.x, y + 6.4 * s, p.y)))
        # per-tree green variation: deep pine base, slight hue/brightness drift
        var v := 0.82 + float(i * 61 % 100) / 100.0 * 0.45    # 0.82..1.27
        var warm := float(i * 17 % 100) / 100.0               # 0..1 hue drift
        var col := Color(0.11 * v * (0.85 + warm * 0.35), 0.31 * v,
                0.13 * v * (1.05 - warm * 0.3))
        lmm.set_instance_color(i, col)
        umm.set_instance_color(i, col)


## Distant backdrop: an endless surrounding plain (radial grass→haze gradient
## disc) plus three rings of forested mountains on it — near = dark pine,
## far = blue-grey atmospheric perspective. The island sits on the plain like
## a plateau with dirt cliffs, so the horizon reads vast like the reference
## art. Pure decoration — no collision, far outside the boundary walls.
func _build_backdrop() -> void:
    _build_plain()
    var rng := RandomNumberGenerator.new()
    rng.seed = 777
    var center := Vector2(128, 128)   # map centre — mountains ring the whole 256 m island
    var rings := [
        {"r0": 215.0, "r1": 295.0, "n": 30, "h0": 14.0, "h1": 34.0, "col": Color(0.16, 0.30, 0.19)},
        {"r0": 315.0, "r1": 425.0, "n": 34, "h0": 26.0, "h1": 60.0, "col": Color(0.26, 0.42, 0.44)},
        {"r0": 445.0, "r1": 600.0, "n": 38, "h0": 40.0, "h1": 90.0, "col": Color(0.44, 0.56, 0.62)},
    ]
    for ring in rings:
        var mat := StandardMaterial3D.new()
        mat.albedo_color = ring["col"]
        mat.roughness = 1.0
        var mm := MultiMesh.new()
        var cone := CylinderMesh.new()
        cone.top_radius = 0.03
        cone.bottom_radius = 1.0
        cone.height = 1.0
        mm.mesh = cone
        mm.transform_format = MultiMesh.TRANSFORM_3D
        mm.instance_count = int(ring["n"])
        var mi := MultiMeshInstance3D.new()
        mi.multimesh = mm
        mi.material_override = mat
        mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(mi)
        for i in int(ring["n"]):
            var ang := rng.randf_range(0.0, TAU)
            var rad := rng.randf_range(float(ring["r0"]), float(ring["r1"]))
            var h := rng.randf_range(float(ring["h0"]), float(ring["h1"]))
            var rw := h * rng.randf_range(0.6, 0.95)
            var pos := center + Vector2(cos(ang), sin(ang)) * rad
            # NOTE: scale the BASIS only — Transform3D.scaled() would scale the
            # origin too, launching mountains kilometres away and into the sky
            var b := Basis().scaled(Vector3(rw, h, rw))
            mm.set_instance_transform(i,
                    Transform3D(b, Vector3(pos.x, PLAIN_Y - 0.4 + h * 0.5, pos.y)))


const PLAIN_Y := -2.4          ## the surrounding plain's height (under island rim)


## The endless plain: concentric vertex-coloured rings, grass green at the
## island fading to haze blue at the horizon. One static mesh, ~800 verts.
func _build_plain() -> void:
    var segs := 112
    # full disc under the whole island: the plain passes UNDER the 256 m map,
    # which reads as a plateau with dirt cliffs; no moat gap at the rim
    var radii: Array[float] = [0.5, 30.0, 80.0, 140.0, 200.0, 280.0, 380.0, 500.0, 640.0]
    var near_col := Color(0.26, 0.44, 0.14)
    var far_col := Color(0.24, 0.38, 0.42)   # clearly land against the sky
    var center := Vector2(128, 128)
    var verts := PackedVector3Array()
    var norms := PackedVector3Array()
    var cols := PackedColorArray()
    var idx := PackedInt32Array()
    for r in radii.size():
        var rad := radii[r]
        var t := smoothstep(30.0, 420.0, rad)
        var c := near_col.lerp(far_col, t)
        for s in segs:
            var ang := TAU * float(s) / float(segs)
            verts.append(Vector3(center.x + cos(ang) * rad, PLAIN_Y, center.y + sin(ang) * rad))
            norms.append(Vector3.UP)
            cols.append(c)
    for r in radii.size() - 1:
        for s in segs:
            var a := r * segs + s
            var b := r * segs + (s + 1) % segs
            var c2 := (r + 1) * segs + s
            var d := (r + 1) * segs + (s + 1) % segs
            idx.append_array(PackedInt32Array([a, c2, b, b, c2, d]))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = verts
    arrays[Mesh.ARRAY_NORMAL] = norms
    arrays[Mesh.ARRAY_COLOR] = cols
    arrays[Mesh.ARRAY_INDEX] = idx
    var am := ArrayMesh.new()
    am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color.WHITE
    mat.roughness = 1.0
    mat.vertex_color_use_as_albedo = true
    # render double-sided: the ring winding alone can face away from the view
    # and pure backface culling made the whole plain invisible from above
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    var mi := MeshInstance3D.new()
    mi.mesh = am
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)
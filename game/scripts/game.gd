extends Node3D
## M1 vertical-slice orchestrator: one hill, a stand of trees, the player,
## and the mill sell loop. (Tractor, missions and weather layer on later.)

@export var tree_count := 6

var terrain: VoxelTerrain
var trees: Array[FellingTree] = []
var player: Player
var camera: Camera3D
var tractor: Tractor
var trailer: Trailer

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
signal money_changed(amount: int)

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
    add_child(terrain)
    _build_walls()
    _spawn_trees()
    _spawn_player()
    _spawn_camera()
    _spawn_tractor_and_trailer()
    _build_mill()
    _build_shack()
    _build_hud()
    _spawn_missions()
    for t in trees:
        t.felled.connect(_on_tree_felled)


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
    var mill := MeshInstance3D.new()  # placeholder building beside the zone
    var mbox := BoxMesh.new()
    mbox.size = Vector3(4, 3, 4)
    mill.mesh = mbox
    mill.position = Vector3(mill_pos.x, h + 1.5, mill_pos.y + 5.0)
    add_child(mill)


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
    layer.add_child(hud_label)
    money_changed.connect(func(_a: int) -> void: _update_hud())
    player.logs_changed.connect(func(_c: int) -> void: _update_hud())
    _update_hud()


func _update_hud() -> void:
    if hud_label == null:
        return
    var trailer_n := trailer.loaded_logs.size() if trailer != null else 0
    hud_label.text = "Money: $%d   Carried: %d/%d   Trailer: %d/%d   [E] cut  [F] pick up/load  [Q] drop/unload   Mill: drive/walk in to sell" % [
        money, player.carried_logs.size(), Player.MAX_CARRY, trailer_n, Trailer.MAX_LOGS]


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
    player.add_child(camera)


## M1.4 farm shack: the home base / spawn landmark, just behind the player
## start (they face north toward the trees; the shack is "home" to the south).
## Placeholder cabin — wooden box + prism roof — with solid collision.
func _build_shack() -> void:
    var sx := 16.0
    var sz := 32.0
    var h := terrain.height_at(sx, sz)
    var wood := StandardMaterial3D.new()
    wood.albedo_color = Color(0.45, 0.33, 0.21)
    wood.roughness = 1.0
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


## Save/load hotkeys (F5 / F9). The game owns persistent state, so these
## live here rather than on the player.
func _unhandled_input(event: InputEvent) -> void:
    if event.is_action_pressed("save_game"):
        save_game()
    elif event.is_action_pressed("load_game"):
        load_game()
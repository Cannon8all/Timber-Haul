class_name TimberSaveSystem
extends Node
## Phase 1.1 — save / load of the entire game state to a JSON file, split out
## of game.gd (no behavior change).

const SAVE_PATH := "user://save.json"
## Phase 1.8 — v2 stores only player-modified terrain chunks instead of the
## whole heightfield. v1 saves (full arrays) still load via the fallback.
const SAVE_VERSION := 2

var game: TimberGame


func v3_arr(v: Vector3) -> Array:
    return [v.x, v.y, v.z]


## Gather the whole game state into a JSON-serialisable dictionary.
func collect_state() -> Dictionary:
    # Phase 1.8 — terrain: only chunks the player deformed/trampled are saved.
    var terrain_chunks: Dictionary = game.terrain.changed_chunks()

    var trees_arr: Array = []
    for t in game.trees:
        trees_arr.append({
            "segs": t.segment_count,
            "mass": t.trunk_mass,
            "origin": v3_arr(t.global_position),
            "fall_dir": v3_arr(t._fall_dir),
            "cut": t.cut,
            "fell": t.fell,
            "species": t.species,   # Phase 2.7
            "id": str(t.tree_id),   # Phase 2.8: string — JSON floats mangle int64
            "bucks": t.buck_points,  # Phase 2.8: how far the stump has been bucked
        })

    var logs_arr: Array = []
    for n in get_tree().get_nodes_in_group("logs"):
        var log := n as LogProp
        if log == null or not is_instance_valid(log):
            continue
        var where := "world"
        if log.carrier != null:
            where = "carried"
        elif game.trailer != null and log.get_parent() == game.trailer:
            where = "trailer"
        logs_arr.append({
            "pos": v3_arr(log.global_position),
            "value": log.value,
            "where": where,
        })

    var player_d := {}
    if game.player != null:
        player_d = {"pos": v3_arr(game.player.global_position), "yaw": game.player.rotation.y}
    var tractor_d := {}
    if game.tractor != null:
        tractor_d = {
            "pos": v3_arr(game.tractor.global_position),
            "euler": [game.tractor.rotation.x, game.tractor.rotation.y, game.tractor.rotation.z],
        }
    var trailer_d := {}
    if game.trailer != null:
        trailer_d = {"pos": v3_arr(game.trailer.global_position), "yaw": game.trailer.rotation.y}

    return {
        "version": SAVE_VERSION,
        "money": game.economy.money,
        "terrain_chunks": terrain_chunks,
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
    restore_terrain(d)
    game.economy.money = int(d.get("money", 0))
    game.economy.money_changed.emit(game.economy.money)
    restore_trees(d)
    restore_player(d)
    restore_vehicles(d)
    restore_logs(d)
    game.hud.update()
    print("[load] restored state <- %s" % path)
    return true


func restore_terrain(d: Dictionary) -> void:
    var chunks: Variant = d.get("terrain_chunks", null)
    if chunks is Dictionary:
        # Phase 1.8 — v2 save: changed chunks only, on top of generated terrain.
        game.terrain.restore_chunks(chunks)
        return
    # v1 fallback: whole-heightfield arrays.
    var ha: Array = d.get("terrain_heights", [])
    var ra: Array = d.get("terrain_raw", [])
    if ha.size() != game.terrain.heights.size() or ra.size() != game.terrain.raw_heights.size():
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
    game.terrain.restore_saved_heights(h, raw)


func restore_trees(d: Dictionary) -> void:
    for t in game.trees:
        if is_instance_valid(t):
            t.queue_free()
    game.trees.clear()
    var saved: Array = d.get("trees", [])
    for i in saved.size():
        var sd: Dictionary = saved[i]
        var t := FellingTree.new()
        t.segment_count = int(sd.get("segs", TimberWorld.TREE_SEGS[i % TimberWorld.TREE_SEGS.size()]))
        t.trunk_mass = float(sd.get("mass", TimberWorld.TREE_MASS[i % TimberWorld.TREE_MASS.size()]))
        game.add_child(t)  # in-tree BEFORE build() so joint paths resolve
        var o: Array = sd.get("origin", [0, 0, 0])
        t.species = String(sd.get("species", "pine"))   # Phase 2.7
        t.build(Vector3(float(o[0]), float(o[1]), float(o[2])), Vector3.RIGHT, t.species)
        t.tree_id = int(sd.get("id", "0"))           # Phase 2.8
        var bucks: Array = sd.get("bucks", [])
        var bp := PackedFloat32Array()
        for b in bucks:
            bp.append(float(b))
        t.buck_points = bp
        t.felled.connect(game._on_tree_felled)
        game.trees.append(t)
        if bool(sd.get("cut", false)):
            var fd: Array = sd.get("fall_dir", [1, 0, 0])
            t.cut_fell(Vector3(float(fd[0]), 0.0, float(fd[2])))


func restore_player(d: Dictionary) -> void:
    if game.player == null:
        return
    var pd: Dictionary = d.get("player", {})
    if pd.is_empty():
        return
    var p: Array = pd.get("pos", [0, 0, 0])
    game.player.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
    var yaw := float(pd.get("yaw", 0.0))
    game.player.rotation.y = yaw
    game.player.look_yaw = yaw


func restore_vehicles(d: Dictionary) -> void:
    if game.tractor != null:
        var td: Dictionary = d.get("tractor", {})
        if not td.is_empty():
            var p: Array = td.get("pos", [0, 0, 0])
            game.tractor.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
            var e: Array = td.get("euler", [0, 0, 0])
            game.tractor.rotation = Vector3(float(e[0]), float(e[1]), float(e[2]))
    if game.trailer != null:
        var td: Dictionary = d.get("trailer", {})
        if not td.is_empty():
            var p: Array = td.get("pos", [0, 0, 0])
            game.trailer.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
            game.trailer.rotation.y = float(td.get("yaw", 0.0))


func restore_logs(d: Dictionary) -> void:
    for n in get_tree().get_nodes_in_group("logs"):
        var log := n as LogProp
        if is_instance_valid(log):
            log.queue_free()
    if game.player != null:
        game.player.carried_logs.clear()
    if game.trailer != null:
        game.trailer.loaded_logs.clear()
    game.economy.logs.clear()
    var saved: Array = d.get("logs", [])
    for sd in saved:
        var sdd: Dictionary = sd
        var log := LogProp.new()
        log.value = int(sdd.get("value", TimberEconomy.LOG_VALUE))
        var p: Array = sdd.get("pos", [0, 0, 0])
        var pos := Vector3(float(p[0]), float(p[1]), float(p[2]))
        var where := str(sdd.get("where", "world"))
        if where == "carried" and game.player != null:
            game.player.carry_point.add_child(log)
            log.global_position = game.player.carry_point.global_position
            log.freeze = true
            log.carrier = game.player
            game.player.carried_logs.append(log)
        elif where == "trailer" and game.trailer != null:
            game.trailer.add_child(log)
            log.freeze = true
            log.carrier = null
            game.trailer.loaded_logs.append(log)
        else:
            game.add_child(log)
            log.global_position = pos
            log.freeze = false
            log.carrier = null
        game.economy.logs.append(log)
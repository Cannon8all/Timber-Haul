extends Node3D
## M1.4 headless verification (see M1_PLAN.md):
##   save -> mutate (fell a tree, "spend" money, move player/logs) -> load ->
##   the full state matches the save: terrain height hash, money, tree
##   standing/felled states, player position, and world-log positions.

var game: Node3D
var player: Player
var terrain: VoxelTerrain

var frames := 0
var phase := 0
var checks := {}

var save_path := "user://m14_save_test.json"

## Pre-mutation snapshot
var snap_money := 0
var snap_hash := 0
var snap_player := Vector3.ZERO
var snap_trees: Array = []   ## [{cut, fell}, ...]
var snap_logs: Array = []    ## [[x,y,z], ...]


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
    player = game.player
    terrain = game.terrain


func _physics_process(_delta: float) -> void:
    frames += 1
    match phase:
        0:
            _phase_settle()
        1:
            _phase_snapshot_and_save()
        2:
            _phase_mutate()
        3:
            _phase_load()
        4:
            _phase_verify()
        _:
            _finish()


func _phase_settle() -> void:
    if frames < 60:
        return
    _goto(1)


func _phase_snapshot_and_save() -> void:
    if frames == 2:
        # two world logs so the save has logs of its own to restore
        for i in 2:
            var log := LogProp.new()
            log.value = game.LOG_VALUE
            game.add_child(log)
            var lp := player.global_position + Vector3(2.0 + float(i), 0.0, 1.0)
            lp.y = terrain.height_at(lp.x, lp.z) + 0.25
            log.global_position = lp
            game.logs.append(log)
        # Phase 2.8: a buck point must survive the save round-trip too
        if game.trees.size() > 0:
            game.trees[0].buck_points.append(2.5)
        return
    if frames < 45:  # let the logs settle before snapshotting
        return
    snap_money = game.money
    snap_hash = _terrain_hash()
    snap_player = player.global_position
    snap_trees.clear()
    for t in game.trees:
        snap_trees.append({"cut": t.cut, "fell": t.fell,
                "id": t.tree_id, "bucks": t.buck_points})
    snap_logs.clear()
    for n in get_tree().get_nodes_in_group("logs"):
        var log := n as LogProp
        if log != null and is_instance_valid(log):
            snap_logs.append([log.global_position.x, log.global_position.y,
                    log.global_position.z])
    checks["save_succeeded"] = game.save_game(save_path)
    print("[save] snapshot: money=$%d hash=%d trees=%d logs=%d" \
        % [snap_money, snap_hash, snap_trees.size(), snap_logs.size()])
    _goto(2)


func _phase_mutate() -> void:
    if frames < 2:
        return
    if game.trees.size() > 0:
        game.trees[0].cut_fell(Vector3(1, 0, 0))  # fell it (must be restored standing)
    game.money += 777                              # "spent" money (must revert)
    game.money_changed.emit(game.money)
    player.global_position += Vector3(5.0, 0.0, 0.0)
    for n in get_tree().get_nodes_in_group("logs"):
        var log := n as LogProp
        if log != null and is_instance_valid(log):
            log.global_position += Vector3(3.0, 0.0, 0.0)
    print("[save] mutated: tree0.cut=%s money=$%d" \
        % [game.trees[0].cut if game.trees.size() > 0 else false, game.money])
    _goto(3)


func _phase_load() -> void:
    if frames < 2:
        return
    checks["load_succeeded"] = game.load_game(save_path)
    _goto(4)


func _phase_verify() -> void:
    if frames < 5:
        return
    checks["terrain_restored"] = _terrain_hash() == snap_hash
    checks["money_restored"] = game.money == snap_money

    var trees_ok: bool = game.trees.size() == snap_trees.size()
    if trees_ok:
        for i in game.trees.size():
            var t := game.trees[i] as FellingTree
            var s: Dictionary = snap_trees[i]
            if bool(t.cut) != bool(s.cut) or bool(t.fell) != bool(s.fell):
                trees_ok = false
            if int(t.tree_id) != int(s.id):          # Phase 2.8
                trees_ok = false
                print("[save] tree %d id mismatch: got %d want %d" \
                    % [i, int(t.tree_id), int(s.id)])
            if t.buck_points.size() != int(s.bucks.size()):
                trees_ok = false
                print("[save] tree %d bucks mismatch: got %d want %d" \
                    % [i, t.buck_points.size(), int(s.bucks.size())])
    checks["tree_states_restored"] = trees_ok

    checks["player_restored"] = player.global_position.distance_to(snap_player) < 0.25

    var restored: Array = []
    for n in get_tree().get_nodes_in_group("logs"):
        var log := n as LogProp
        if log != null and is_instance_valid(log):
            restored.append(log.global_position)
    var logs_ok := restored.size() == snap_logs.size()
    if logs_ok:
        for sp in snap_logs:
            var target := Vector3(float(sp[0]), float(sp[1]), float(sp[2]))
            var found := false
            for rp in restored:
                if rp.distance_to(target) < 1.0:
                    found = true
                    break
            if not found:
                logs_ok = false
                break
    checks["logs_restored"] = logs_ok

    print("[save] terrain(%d): %s  money($%d): %s  trees: %s  player: %s  logs(%d): %s" \
        % [_terrain_hash(), checks["terrain_restored"], game.money,
           checks["money_restored"], checks["tree_states_restored"],
           checks["player_restored"], restored.size(), checks["logs_restored"]])
    _finish()


func _terrain_hash() -> int:
    # Phase 1.9: the bigmap generates lazily; hash the DEFINED terrain (force
    # generation once, then cached) so the hash measures the terrain, not the
    # frame counter. First call pays the generation cost, later calls don't.
    terrain.data.generate_all()
    var h := 5381
    for v in terrain.heights:
        h = ((h << 5) + h + int(round(v * 4.0))) & 0x7FFFFFFF
    return h


func _goto(p: int) -> void:
    phase = p
    frames = 0


func _finish() -> void:
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[save] === M1.4 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)
extends Node3D
## M1 capstone — one continuous scripted playthrough proving the whole loop
## integrates end-to-end (see M1_PLAN.md "Definition of done"):
##   shack (home spawn) -> fell a tree -> load the log -> sell at the mill ->
##   complete a side mission -> save -> mutate -> load (state restored).
## Every stage is the real game code path; no stage is stubbed.

const CENTER := Vector2(16, 16)          # hill top, used for the felling stand-off

var game: Node3D
var player: Player
var terrain: VoxelTerrain
var target: FellingTree

var frames := 0
var phase := 0
var checks := {}

var money_before_mission := 0
var money_at_save := 0
var carried_value := 0   # Phase 2.7: value of the log we hauled to the mill
var player_pos_at_save := Vector3.ZERO


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
    player = game.player
    terrain = game.terrain
    target = game.trees[0]
    print("[play] game built: %d trees, %d missions wired" \
        % [game.trees.size(), 3])


func _physics_process(_delta: float) -> void:
    frames += 1
    match phase:
        0:
            _phase_shack()
        1:
            _phase_approach_cut()
        2:
            _phase_wait_fell()
        3:
            _phase_pickup()
        4:
            _phase_deliver()
        5:
            _phase_mission()
        6:
            _phase_save()
        7:
            _phase_load()
        _:
            _finish()


## 1) shack: the logger starts at the home base, feet on the ground.
func _phase_shack() -> void:
    if frames < 40:
        return
    checks["spawn_grounded"] = player.is_on_floor()
    var to_shack := Vector2(player.global_position.x, player.global_position.z) \
        .distance_to(Vector2(180, 187))   # Phase 6.1 shack at the MAP.md farm
    checks["spawn_near_shack"] = to_shack < 6.0
    print("[play] shack: grounded=%s near_shack=%s (dist=%.1fm)" \
        % [checks["spawn_grounded"], checks["spawn_near_shack"], to_shack])
    _goto(1)


## 2) fell: stand uphill of tree 0, face it, run the chainsaw.
func _phase_approach_cut() -> void:
    if frames == 5:
        var tree_xz := Vector2(target.position.x, target.position.z)
        var fall_dir := (tree_xz - CENTER).normalized()
        var stand := tree_xz - fall_dir * 2.2
        player.global_position = Vector3(stand.x, terrain.height_at(stand.x, stand.y) + 0.1, stand.y)
        player.look_yaw = atan2(-fall_dir.x, -fall_dir.y)
        player.rotation.y = player.look_yaw
    elif frames == 15:
        player.cutting = true
    elif frames == 20:
        _goto(2)


func _phase_wait_fell() -> void:
    if target.fell:
        player.cutting = false
        _buck_three(target)   # Phase 2.6: logs come from bucking, not scatter
        checks["tree_fell"] = true
        _goto(3)
    elif frames > 520:
        player.cutting = false
        checks["tree_fell"] = false
        print("[play] tree_fell: FALSE (timeout)")
        _finish()


## Phase 2.6 — buck the fallen trunk at three chosen points.
func _buck_three(t: FellingTree) -> void:
    for s in [5.0, 3.0, 1.5]:
        t.buck_cut(t.buck_point(s))


## 3) load: wait for the logs to spawn, then pick one up.
func _phase_pickup() -> void:
    if frames < 120:
        return
    checks["logs_spawned"] = game.logs.size() >= 2
    var log0: LogProp = null
    for l in game.logs:
        if is_instance_valid(l) and l.carrier == null:
            log0 = l
            break
    if log0 == null:
        checks["log_pickup"] = false
        _finish()
        return
    _stand_near(log0)
    carried_value = log0.value   # Phase 2.7: species-priced, not flat
    var got := player.try_pickup_log()
    checks["log_pickup"] = got and player.carried_logs.size() == 1
    print("[play] fell+load: logs=%d pickup=%s carried=%d" \
        % [game.logs.size(), checks["log_pickup"], player.carried_logs.size()])
    _goto(4)


## 4) mill: haul the log to the mill and sell it.
func _phase_deliver() -> void:
    if frames < 10:
        _teleport_to_mill()
        return
    checks["mill_sold"] = game.money == carried_value   # Phase 2.7
    checks["carried_emptied"] = player.carried_logs.is_empty()
    print("[play] mill: money=$%d (expect $%d) carried_emptied=%s" \
        % [game.money, carried_value, checks["carried_emptied"]])
    _goto(5)


## 5) mission: clear the roadblock (3 trunk sections) for the side payout.
func _phase_mission() -> void:
    if frames == 1:
        money_before_mission = game.money
        game.mission_clear.cut_section()
    elif frames == 3:
        game.mission_clear.cut_section()
    elif frames == 5:
        game.mission_clear.cut_section()
    elif frames >= 8:
        checks["mission_completed"] = game.mission_clear.done
        # Phase 4.5: the creek mission also closes its jobs-board contract
        checks["mission_reward"] = game.money == money_before_mission + game.mission_clear.REWARD + 90
        print("[play] mission: done=%s money=$%d (+$%d)" \
            % [checks["mission_completed"], game.money, game.money - money_before_mission])
        _goto(6)


## 6) save: write the full state, then mutate it so load has something to undo.
func _phase_save() -> void:
    if frames == 2:
        money_at_save = game.money
        player_pos_at_save = player.global_position
        checks["save_ok"] = game.save_game()
    elif frames == 5:
        game.money += 777
        player.global_position += Vector3(5, 0, 0)
        _goto(7)


## 7) load: restore — money and player must snap back to the saved state.
func _phase_load() -> void:
    if frames == 2:
        checks["load_ok"] = game.load_game()
    elif frames >= 8:
        checks["money_restored"] = game.money == money_at_save
        checks["player_restored"] = player.global_position.distance_to(player_pos_at_save) < 0.6
        print("[play] save/load: saved $%d -> mutated $%d -> loaded $%d  player_restored=%s" \
            % [money_at_save, money_at_save + 777, game.money, checks["player_restored"]])
        _finish()


func _stand_near(log: LogProp) -> void:
    var lp := log.global_position
    player.global_position = Vector3(lp.x + 0.9, lp.y + 0.3, lp.z)
    player.look_yaw = atan2(0.9, 0.0)   # face -X toward the log
    player.rotation.y = player.look_yaw


func _teleport_to_mill() -> void:
    var mz: Vector3 = game.mill_zone.global_position
    player.global_position = Vector3(mz.x, terrain.height_at(mz.x, mz.z) + 0.5, mz.z)


func _finish() -> void:
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[play] === M1 capstone playthrough verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _goto(p: int) -> void:
    phase = p
    frames = 0
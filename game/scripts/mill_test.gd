extends Node3D
## M1.2 headless verification (see M1_PLAN.md):
##   fell a tree -> logs spawn -> pick one up -> deliver at the mill -> money
##   increases and the HUD updates; repeat for the rest; totals must match.

const CENTER := Vector2(16, 16)

var game: Node3D
var player: Player
var terrain: VoxelTerrain
var target: FellingTree

var frames := 0
var phase := 0
var total_logs := 0
var total_value := 0      # Phase 2.7: sum of species-priced log values
var first_log_value := 0  # Phase 2.7: value of the first delivered log
var checks := {}


## Move to a phase with a fresh frame counter (guards are phase-relative).
func _goto(p: int) -> void:
    phase = p
    frames = 0


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
    player = game.player
    terrain = game.terrain
    target = game.trees[0]


func _physics_process(_delta: float) -> void:
    frames += 1
    match phase:
        0:
            _phase_approach_and_cut()
        1:
            _phase_wait_fell()
        2:
            _phase_logs_spawned()
        3:
            _phase_pickup_one()
        4:
            _phase_deliver_one()
        5:
            _phase_pickup_rest()
        6:
            _phase_deliver_rest()
        _:
            _finish()


func _phase_approach_and_cut() -> void:
    if frames == 5:
        # stand uphill of tree 0, facing it (tree falls away, runs downhill)
        var tree_xz := Vector2(target.position.x, target.position.z)
        var fall_dir := (tree_xz - CENTER).normalized()
        var stand := tree_xz - fall_dir * 2.2
        player.global_position = Vector3(stand.x, terrain.height_at(stand.x, stand.y) + 0.1, stand.y)
        player.look_yaw = atan2(-fall_dir.x, -fall_dir.y)
        player.rotation.y = player.look_yaw
    elif frames == 15:
        player.cutting = true
    elif frames == 20:
        _goto(1)  # cut is under way; phase 1 waits for the fall


func _phase_wait_fell() -> void:
    if target.fell:
        player.cutting = false
        _buck_three(target)   # Phase 2.6: logs come from bucking, not scatter
        _goto(2)
    elif frames > 520:
        player.cutting = false
        checks["tree_fell"] = false
        print("[mill] tree_fell: FALSE (timeout)")
        _finish()


## Phase 2.6 — buck the fallen trunk at three chosen points.
func _buck_three(t: FellingTree) -> void:
    for s in [5.0, 3.0, 1.5]:
        t.buck_cut(t.buck_point(s))


func _phase_logs_spawned() -> void:
    if frames < 120:  # let the logs spawn and settle
        return
    total_logs = game.logs.size()
    checks["logs_spawned"] = total_logs >= 2
    var tv := 0   # Phase 2.7: log values are species-priced, not flat
    for l in game.logs:
        if is_instance_valid(l):
            tv += l.value
    total_value = tv
    print("[mill] logs_spawned: %s (n=%d)" % [total_logs >= 2, total_logs])
    _goto(3)


func _phase_pickup_one() -> void:
    if frames < 5:
        return
    var log0: LogProp = null
    for l in game.logs:
        if is_instance_valid(l):
            log0 = l
            break
    if log0 == null:
        checks["log_pickup"] = false
        _finish()
        return
    _stand_near(log0)
    first_log_value = log0.value
    var got := player.try_pickup_log()
    checks["log_pickup"] = got and player.carried_logs.size() == 1
    var cp_dist := 99.0
    if is_instance_valid(log0):
        cp_dist = log0.global_position.distance_to(player.carry_point.global_position)
    checks["carried_log_at_carry_point"] = cp_dist < 0.6
    print("[mill] log_pickup: %s  carried_log_at_carry_point: %s (dist=%.2f)" \
        % [checks["log_pickup"], checks["carried_log_at_carry_point"], cp_dist])
    _goto(4)


func _phase_deliver_one() -> void:
    if frames < 10:  # keep the player pinned in the zone while the physics
        _teleport_to_mill()  # server catches up with the teleported position
        return
    var expect: int = first_log_value   # Phase 2.7: species-priced, not flat
    checks["money_after_first_delivery"] = game.money == expect
    checks["hud_shows_money"] = game.hud_label.text.contains("$%d" % expect)
    checks["carried_emptied"] = player.carried_logs.is_empty()
    print("[mill] money_after_first_delivery: %s ($%d)  hud: %s  carried_emptied: %s" \
        % [checks["money_after_first_delivery"], game.money,
           checks["hud_shows_money"], checks["carried_emptied"]])
    _goto(5)


func _phase_pickup_rest() -> void:
    if frames < 5:
        return
    var picked := 0
    for l in game.logs:
        if not is_instance_valid(l) or l.carrier != null:
            continue
        _stand_near(l)
        if player.try_pickup_log():
            picked += 1
    checks["remaining_logs_picked"] = picked >= 1
    print("[mill] remaining_logs_picked: %s (picked=%d, carried=%d)" \
        % [picked >= 1, picked, player.carried_logs.size()])
    _goto(6)


func _phase_deliver_rest() -> void:
    if frames < 10:
        _teleport_to_mill()
        return
    # Phase 4.5: three delivered logs also close the haul contract
    var expect: int = total_value + 120
    checks["final_money_correct"] = game.money == expect
    checks["final_hud_correct"] = game.hud_label.text.contains("$%d" % expect)
    checks["all_delivered"] = player.carried_logs.is_empty()
    print("[mill] final_money_correct: %s ($%d of $%d)  all_delivered: %s" \
        % [checks["final_money_correct"], game.money, expect, checks["all_delivered"]])
    _finish()


## Teleport next to a world log, facing it, so the proximity pickup succeeds.
func _stand_near(log: LogProp) -> void:
    var lp := log.global_position
    player.global_position = Vector3(lp.x + 0.9, lp.y + 0.3, lp.z)
    player.look_yaw = atan2(0.9, 0.0)  # face -X toward the log
    player.rotation.y = player.look_yaw


func _teleport_to_mill() -> void:
    var mz: Vector3 = game.mill_zone.global_position
    player.global_position = Vector3(mz.x, terrain.height_at(mz.x, mz.z) + 0.5, mz.z)


func _finish() -> void:
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[mill] === M1.2 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)
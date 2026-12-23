extends Node3D
## M1.5 headless verification (see M1_PLAN.md): each side mission completes
## via scripted actions, and the failure paths recover (no softlock):
##   (a) winch — truck slides away -> winched back (fee) -> re-hooked -> done
##   (b) clear — saw the blocked trunk into sections -> done
##   (c) rush  — rain window closes -> new window, reduced reward -> delivered

var game: Node3D
var player: Player
var terrain: VoxelTerrain
var mw: MissionWinch
var mc: MissionClear
var mr: MissionRush

var frames := 0
var phase := 0
var checks := {}


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
    player = game.player
    terrain = game.terrain
    mw = game.mission_winch
    mc = game.mission_clear
    mr = game.mission_rush


func _physics_process(_delta: float) -> void:
    frames += 1
    match phase:
        0:
            _phase_settle()
        1:
            _phase_winch_recovery()
        2:
            _phase_winch_complete()
        3:
            _phase_clear()
        4:
            _phase_rush_timeout()
        5:
            _phase_rush_deliver()
        _:
            _finish()


func _phase_settle() -> void:
    if frames < 60:
        return
    _goto(1)


func _phase_winch_recovery() -> void:
    # failure path: shove the truck off its ledge; it must winch back
    if frames == 2:
        mw.truck.global_position = Vector3(16, terrain.height_at(16, 0.3), 0.3)
    elif frames >= 8:
        checks["winch_setback_recovered"] = mw.fees_paid == 1
        checks["winch_truck_reset_to_start"] = \
            mw.truck.global_position.distance_to(mw.start_pos) < 1.5
        print("[m1.5] winch recovery: fees=%d truck_reset=%s money=$%d" \
            % [mw.fees_paid, checks["winch_truck_reset_to_start"], game.money])
        _goto(2)


func _phase_winch_complete() -> void:
    if frames == 2:
        mw.try_winch()
    if mw.done:
        checks["winch_completed"] = true
        print("[m1.5] winch complete at frame %d, money=$%d" % [frames, game.money])
        _goto(3)
    elif frames > 420:
        checks["winch_completed"] = false
        print("[m1.5] winch TIMEOUT — truck stuck at %s" % str(mw.truck.global_position))
        _goto(3)


func _phase_clear() -> void:
    if frames == 2:
        mc.cut_section()
    elif frames == 4:
        mc.cut_section()
    elif frames == 6:
        mc.cut_section()
    elif frames >= 10:
        checks["clear_completed"] = mc.done
        print("[m1.5] clear complete, money=$%d" % game.money)
        _goto(4)


func _phase_rush_timeout() -> void:
    if frames == 2:
        var cp: Vector3 = mr.cargo.global_position
        player.global_position = Vector3(cp.x, cp.y + 0.3, cp.z + 1.3)
        player.look_yaw = 0.0
        player.rotation.y = 0.0
        player.try_pickup_log()
    elif frames == 8:
        checks["rush_pickup"] = mr.cargo.carrier == player
        checks["rush_started"] = mr.started
        mr.timer = 0.3   # fast-forward the rain window
    elif frames >= 34:
        checks["rush_window_closed"] = mr.attempts == 1
        checks["rush_reward_reduced"] = mr.reward_now == MissionRush.RETRY_REWARD
        print("[m1.5] rush window closed: attempts=%d reward=$%d" \
            % [mr.attempts, mr.reward_now])
        _goto(5)


func _phase_rush_deliver() -> void:
    if frames == 2:
        var h := terrain.height_at(game.economy.mill_pos.x, game.economy.mill_pos.y)
        player.global_position = Vector3(game.economy.mill_pos.x, h + 0.2, game.economy.mill_pos.y)
    elif frames >= 12:
        checks["rush_delivered"] = mr.done
        print("[m1.5] rush delivered, money=$%d" % game.money)
        _finish()


func _finish() -> void:
    checks["all_missions_done"] = mw.done and mc.done and mr.done
    # Phase 4.5: clearing the creek also closes its jobs-board contract (+90)
    checks["final_money_correct"] = game.money == 470
    print("[m1.5] final money=$%d (expect 470 = -20 fee +150 winch +100 clear +150 rush +90 job)" \
        % game.money)
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[m1.5] === M1.5 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _goto(p: int) -> void:
    phase = p
    frames = 0
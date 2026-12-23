extends Node3D
## M1.1 headless verification (see M1_PLAN.md):
##   1. player walks on deformable terrain and stays on it
##   2. player faces a tree and cuts it -> tree falls in the facing direction
##   3. no softlock: the player can still move after the fall

const CENTER := Vector2(16, 16)  # hill top, used to pick an uphill stand-off

var game: Node3D
var player: Player
var terrain: VoxelTerrain
var target: FellingTree

var frames := 0
var phase := 0
var walk_start := Vector3.ZERO
var walk_max_disp := 0.0
var after_start := Vector3.ZERO
var top_at_cut := Vector3.ZERO
var facing_at_cut := Vector3.ZERO
var fell_at_frame := -1

var checks := {}


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    game = packed.instantiate()
    add_child(game)
    player = game.player
    terrain = game.terrain
    target = game.trees[0]
    print("[slice] game built: %d trees, terrain %dx%d" % [game.trees.size(), terrain.grid_size, terrain.grid_size])


func _physics_process(_delta: float) -> void:
    frames += 1
    match phase:
        0:
            _phase_settle()
        1:
            _phase_walk()
        2:
            _phase_approach()
        3:
            _phase_cut()
        4:
            _phase_after()
        _:
            _finish()


func _phase_settle() -> void:
    if frames < 30:
        return
    var on_ground := player.is_on_floor()
    checks["player_grounded_at_spawn"] = on_ground
    print("[slice] player_grounded_at_spawn: %s (y=%.2f)" % [on_ground, player.global_position.y])
    walk_start = player.global_position
    walk_max_disp = 0.0
    phase = 1
    player.look_yaw = 0.0            # face -Z, toward the hill
    player.move_direction = Vector2(0, -1)  # walk forward


func _phase_walk() -> void:
    if frames < 120:
        return
    var disp := player.global_position.distance_to(walk_start)
    walk_max_disp = disp
    var on_terrain := player.global_position.y > terrain.height_at(player.global_position.x, player.global_position.z) - 1.0
    checks["player_walked"] = disp > 3.0
    checks["player_stayed_on_terrain"] = on_terrain
    print("[slice] player_walked: %s (disp=%.2fm)" % [disp > 3.0, disp])
    print("[slice] player_stayed_on_terrain: %s" % on_terrain)
    player.move_direction = Vector2.ZERO
    phase = 2


func _phase_approach() -> void:
    if frames < 130:
        return
    # Stand uphill of the target tree (toward the hill top), facing it, so the
    # tree falls away from the player and runs downhill.
    var tree_xz := Vector2(target.position.x, target.position.z)
    var fall_dir := (tree_xz - CENTER).normalized()          # downhill/outward
    var stand := tree_xz - fall_dir * 2.2                    # uphill stand-off
    player.global_position = Vector3(stand.x, terrain.height_at(stand.x, stand.y) + 0.1, stand.y)
    # facing = (-sin t, 0, -cos t); solve t so facing == fall_dir
    player.look_yaw = atan2(-fall_dir.x, -fall_dir.y)
    player.rotation.y = player.look_yaw  # sync transform now (physics tick does it later)
    checks["facing_matches_fall_dir"] = player.facing().dot(Vector3(fall_dir.x, 0, fall_dir.y)) > 0.99
    print("[slice] facing_matches_fall_dir: %s (facing=%s)" % [checks["facing_matches_fall_dir"], player.facing()])
    phase = 3


func _phase_cut() -> void:
    if frames == 131:
        top_at_cut = target.bodies[target.bodies.size() - 1].global_position
        facing_at_cut = player.facing()
        player.cutting = true
    if target.fell:
        if fell_at_frame < 0:
            fell_at_frame = frames
        player.cutting = false
        var top: Vector3 = target.bodies[target.bodies.size() - 1].global_position
        var disp := top - top_at_cut
        disp.y = 0.0
        var dot := -1.0
        if disp.length() > 0.01:
            dot = disp.normalized().dot(facing_at_cut)
        checks["tree_fell"] = true
        checks["fell_in_facing_direction"] = dot > 0.7
        print("[slice] tree_fell: true (after %.2fs)" % target.cut_elapsed_s)
        print("[slice] fell_in_facing_direction: %s (dot=%.2f)" % [dot > 0.7, dot])
        phase = 4
        frames = 0  # rebase for the post-fall phase
    elif frames > 131 + 420:   # Phase 6.1: two 1.6 s holds plus fall lag on the new map
        player.cutting = false
        checks["tree_fell"] = false
        checks["fell_in_facing_direction"] = false
        print("[slice] tree_fell: FALSE (timeout)")
        _finish()


func _phase_after() -> void:
    if frames == 60:
        # No softlock: walk again, toward the hill top. Record the start ONCE.
        after_start = player.global_position
        var to_center := (CENTER - Vector2(after_start.x, after_start.z)).normalized()
        player.look_yaw = atan2(-to_center.x, -to_center.y)
        player.rotation.y = player.look_yaw
        player.move_direction = Vector2(0, -1)
    elif frames >= 105:  # 45 ticks (~0.75 s) of walking — margin for re-grounding
        var disp := player.global_position.distance_to(after_start)
        player.move_direction = Vector2.ZERO
        checks["player_moves_after_fall"] = disp > 2.0
        print("[slice] player_moves_after_fall: %s (disp=%.2fm)" % [disp > 2.0, disp])
        _finish()


func _finish() -> void:
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[slice] === M1.1 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)
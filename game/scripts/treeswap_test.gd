extends Node
## Phase 2.2 — proximity swap: a nearby scenery tree becomes a cuttable
## FellingTree stand-in; untouched ones go back to scenery when the player
## walks away; cut ones stay.

var all_ok := true


func _check(cond: bool, what: String) -> void:
    if not cond:
        all_ok = false
        print("[treeswap] FAIL: ", what)


func _frames(n: int) -> void:
    for i in n:
        await get_tree().process_frame


func _ready():
    var game = load("res://scenes/game.tscn").instantiate()
    add_child(game)
    await _frames(5)
    var forest = game.forest
    var world = game.world
    _check(forest != null and forest.spots.size() > 0, "forest generated")
    _check(world.forest_mms.size() == 3, "multimesh layers exist")
    var base_trees: int = game.trees.size()

    # 1) walk to a scatter tree -> it becomes a cuttable stand-in
    var p: Vector2 = forest.spots[0]
    game.player.global_position = Vector3(p.x, game.terrain.height_at(p.x, p.y) + 0.2, p.y)
    await _frames(5)
    _check(world.forest_swaps.has(0), "nearby tree swapped to FellingTree")
    var swap_t: FellingTree = world.forest_swaps.get(0, null)
    if swap_t != null:
        _check(swap_t.tree_id == forest.ids[0], "stand-in carries the stable tree ID")
        _check(game.trees.has(swap_t), "stand-in is in the cuttable tree list")
    _check(world.forest_hidden.has(0),
            "scenery instance hidden while swapped")

    # Phase 2.4 — the standing trunk is solid: walking into it stops at
    # trunk radius + player radius, it never passes through
    var tp: Vector3 = swap_t.bodies[0].global_position
    var start := tp + Vector3(1.5, 0, 0)
    game.player.global_position = Vector3(start.x,
            game.terrain.height_at(start.x, start.z) + 0.2, start.z)
    var dir := Vector2(tp.x - start.x, tp.z - start.z).normalized()
    game.player.look_yaw = atan2(-dir.x, -dir.y)   # facing = -basis.z
    game.player.move_direction = Vector2(0, -1)
    var min_d := 1e9
    for i in 30:
        await _frames(1)
        var hd := Vector2(game.player.global_position.x - tp.x,
                game.player.global_position.z - tp.z).length()
        min_d = min(min_d, hd)
    game.player.move_direction = Vector2.ZERO
    _check(min_d > 0.5, "standing trunk is solid (closest approach %.2f m)" % min_d)

    # 2) walk away untouched -> it goes back to scenery
    # Phase 6.1: the corner is no longer a guaranteed empty clearing, so
    # pick a spot far from the swapped tree instead of a fixed point
    var far := Vector2(16, 29)
    if far.distance_to(p) < 150.0:
        far = Vector2(180, 184)
    if far.distance_to(p) < 150.0:
        far = Vector2(500, 500)
    game.player.global_position = Vector3(far.x, game.terrain.height_at(far.x, far.y) + 0.2, far.y)
    await _frames(5)
    _check(not world.forest_swaps.has(0), "untouched tree restored when player leaves")
    _check(not world.forest_hidden.has(0),
            "scenery instance visible again")
    _check(game.trees.size() == base_trees, "tree list back to base count")

    # 3) swap again, mark it cut, walk away -> it stays
    game.player.global_position = Vector3(p.x, game.terrain.height_at(p.x, p.y) + 0.2, p.y)
    await _frames(5)
    _check(world.forest_swaps.has(0), "swap happens again after returning")
    var t2: FellingTree = world.forest_swaps[0]
    t2.cut = true
    game.player.global_position = Vector3(far.x, game.terrain.height_at(far.x, far.y) + 0.2, far.y)
    await _frames(5)
    _check(world.forest_swaps.has(0), "cut tree is not restored")
    _check(game.trees.size() == base_trees + 1, "cut stand-in stays in tree list")

    print("[treeswap] === Phase 2.2 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 1)
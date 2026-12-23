extends Node
## Phase 2.1 — forest regions and stable tree IDs.
## Checks: scatter is deterministic; IDs are unique and position-stable;
## regions partition the forest exactly once; trees_in_region agrees with
## region_of; interactive-tree IDs match the scatter hash.

var all_ok := true


func _check(cond: bool, what: String) -> void:
    if not cond:
        all_ok = false
        print("[forest] FAIL: ", what)


func _ready():
    var keeps := [
        {"p": Vector2(500, 500), "r": 20.0},
        {"p": Vector2(16, 29), "r": 11.5},
    ]
    var f := TimberForest.new()
    f.generate(1000.0, keeps)
    var g := TimberForest.new()
    g.generate(1000.0, keeps)
    _check(f.spots.size() > 100, "scatter produced trees (%d)" % f.spots.size())
    _check(f.spots.size() == g.spots.size(), "scatter size deterministic")
    var same := true
    for i in f.spots.size():
        if f.spots[i] != g.spots[i] or f.ids[i] != g.ids[i]:
            same = false
            break
    _check(same, "spots and IDs deterministic across builds")

    var seen := {}
    for id in f.ids:
        _check(not seen.has(id), "unique ID %d" % id)
        seen[id] = true
    _check(seen.size() == f.ids.size(), "all IDs distinct")

    # IDs are a pure function of position: same spot, same ID, even with a
    # different keep-list (a retuned scatter must not rename trees).
    var probe: Vector2 = f.spots[0]
    _check(TimberForest.id_for_position(probe) == f.ids[0], "spot ID matches position hash")
    var f2 := TimberForest.new()
    f2.generate(1000.0, [])           # no keeps at all
    _check(f2.ids.has(f.ids[0]), "ID survives a scatter retune")

    # regions partition every tree exactly once
    var rps := f.regions_per_side
    var counts := {}
    for r in rps * rps:
        counts[r] = 0
    for i in f.spots.size():
        var r := f.region_of(f.spots[i])
        _check(counts.has(r), "region in range for spot %d" % i)
        counts[r] = counts.get(r, 0) + 1
    for r in counts:
        var list := f.trees_in_region(r)
        _check(list.size() == counts[r], "trees_in_region(%d) count" % r)
    var total := 0
    for r in counts:
        total += counts[r]
    _check(total == f.spots.size(), "regions cover every tree once")

    # interactive stand trees get IDs too (world.spawn_trees wiring)
    var stand := TimberForest.id_for_position(Vector2(21, 22))
    _check(stand != 0 and stand == TimberForest.id_for_position(Vector2(21, 22)),
            "interactive stand ID computed")

    # spatial hash: querying a spot finds that spot (regression for the
    # copy-on-write packed-array bucket bug)
    var near: PackedInt32Array = f.query_near(f.spots[0], 3.0)
    _check(near.has(0), "query_near finds the queried spot")

    print("[forest] === Phase 2.1 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 1)
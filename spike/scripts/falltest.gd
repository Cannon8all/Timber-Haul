extends Node3D
## Fall-direction probe: cut trees with different cutter facings and verify the
## crown lands in the direction the cutter was facing (dot product ~1).

var frames := 0
var trees_data := []  # {tree, facing, base_top_pos}


func _ready() -> void:
    var facings := [
        Vector3.RIGHT,
        Vector3.FORWARD,
        Vector3.LEFT,
        Vector3.BACK,
        Vector3(1, 0, 1).normalized(),
        Vector3(-1, 0, 1).normalized(),
    ]
    var x := 4.0
    for f in facings:
        var t := FellingTree.new()
        t.segment_count = 7
        t.trunk_mass = 60.0
        add_child(t)
        var base := Vector3(x, 3.5, 16)
        t.build(base)
        trees_data.append({"tree": t, "facing": f, "base": base})
        x += 6.0
    # let them settle frozen, then cut all in their facing directions
    await get_tree().physics_frame
    await get_tree().physics_frame
    for d in trees_data:
        d.tree.cut_fell(d.facing)


func _physics_process(_delta: float) -> void:
    frames += 1
    for d in trees_data:
        d.tree.update_fell_check()
    if frames > 360:
        var all_ok := true
        for d in trees_data:
            var t: FellingTree = d.tree
            var f: Vector3 = d.facing
            var base_top: Vector3 = d.base + Vector3(0, 7 * 1.1, 0)
            var top: Vector3 = t.bodies[t.bodies.size() - 1].global_position
            var disp := top - base_top
            disp.y = 0
            var dot := 0.0
            if disp.length() > 0.01:
                dot = disp.normalized().dot(Vector3(f.x, 0, f.z).normalized())
            var ok := dot > 0.7 and t.fell
            if not ok:
                all_ok = false
            print("[falltest] facing=(%.2f,%.2f) disp=(%.2f,%.2f) dot=%.2f fell=%s %s" \
                % [f.x, f.z, disp.x, disp.z, dot, t.fell, "OK" if ok else "BAD"])
        print("[falltest] verdict: ", "DIRECTION OK" if all_ok else "DIRECTION FAILED")
        get_tree().quit(0 if all_ok else 2)
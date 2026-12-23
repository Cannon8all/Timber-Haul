extends Node
## Phase 7.5 headless test: the graphics presets move the far mesh, the
## shadows and the particle density together.

var checks := {}


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    var g: Node3D = packed.instantiate()
    add_child(g)
    checks["light_exists"] = g.sun != null
    g.set_quality("low")
    checks["low_no_shadows"] = not g.sun.shadow_enabled
    checks["low_far_mesh"] = g.terrain.far_mesh_divisions == 48
    checks["low_few_particles"] = g.effects.sawdust.amount < 30
    g.set_quality("medium")
    checks["medium_shadows"] = g.sun.shadow_enabled
    checks["medium_far_mesh"] = g.terrain.far_mesh_divisions == 80
    g.set_quality("high")
    checks["high_shadows"] = g.sun.shadow_enabled
    checks["high_far_mesh"] = g.terrain.far_mesh_divisions == 125
    checks["high_full_particles"] = g.effects.sawdust.amount == 60
    var passed := true
    for k in checks:
        if not checks[k]:
            passed = false
            print("[quality] FAIL: ", k)
    print("[quality] === verdict: ", "PASS" if passed else "FAIL", " ===")
    get_tree().quit(0 if passed else 1)

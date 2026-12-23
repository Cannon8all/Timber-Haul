extends Node3D
## M2 integration headless verification: the unified valley world wires the
## terrain, river, seasons and economy together correctly.

var world: Node3D
var checks := {}
var frames := 0


func _ready() -> void:
    world = Node3D.new()
    world.set_script(load("res://scripts/valley_world.gd"))
    add_child(world)          # _ready builds the whole valley world


func _physics_process(_delta: float) -> void:
    frames += 1
    if frames >= 180:
        _verify()
        var all_ok := true
        for k in checks:
            if not checks[k]:
                all_ok = false
        print("[ivalley] ", str(checks))
        print("[ivalley] === M2 integration verdict: ", "PASS" if all_ok else "FAIL", " ===")
        get_tree().quit(0 if all_ok else 2)


func _verify() -> void:
    # seasons are wired to the terrain: a season changes ground wetness
    world.seasons.set_season("fall")
    checks["seasons_drive_terrain"] = is_equal_approx(world.terrain.wetness, 0.7)
    world.seasons.set_season("summer")
    checks["season_reset_dry"] = is_equal_approx(world.terrain.wetness, 0.1)

    # river is wired: the log floated and the jam is holding it short
    checks["log_floated"] = bool(world.float_log.in_water)
    checks["jam_holds_log"] = float(world.float_log.global_position.x) < 12.5

    # economy is wired: progression gates the upgrade tier ...
    world.upgrades.add_money(1000)
    checks["upgrade_gated_at_tier1"] = not bool(world.upgrades.can_buy("engine"))
    world.progression.add_xp(500)                    # -> tier 2
    checks["upgrade_opens_at_tier2"] = bool(world.upgrades.can_buy("engine"))

    # ... and gates the jobs board (log drive needs tier 3)
    checks["job_still_gated_at_tier2"] = not world.jobs.eligible_ids().has("log_drive")
    world.progression.add_xp(500)                    # -> tier 3
    # Phase 4.5: no tier unlocks an objectiveless job — the eligible set
    # stays the two jobs the valley can actually see
    checks["tier3_eligible_are_objective_jobs"] = \
        world.jobs.eligible_ids() == ["clear_creek", "haul_timber"]
    checks["jobs_stocked"] = int(world.jobs.jobs.size()) >= 1
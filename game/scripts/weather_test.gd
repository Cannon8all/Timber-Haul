extends Node
## Phase 6.4 headless test: rain soaks the ground and is visible around the
## player; clear air dries back to the season baseline; winter frosts the
## ground pale.

var checks := {}


func _ready() -> void:
    var packed := load("res://scenes/game.tscn") as PackedScene
    var g: Node3D = packed.instantiate()
    add_child(g)
    var terrain = g.terrain
    var weather = g.weather
    var seasons = g.seasons
    checks["weather_wired"] = weather != null and seasons != null
    checks["rain_follows_camera"] = weather != null \
            and weather.particles != null \
            and weather.particles.get_parent() == g.camera
    weather.set_raining(true)
    checks["rain_visible"] = weather.particles.emitting
    var before: float = terrain.wetness
    for i in 180:
        await g.get_tree().physics_frame
    checks["rain_soaks_ground"] = terrain.wetness > before + 0.4
    checks["soak_tractions_wet"] = terrain.wetness > 0.5
    weather.set_raining(false)
    var wet: float = terrain.wetness
    for i in 120:
        await g.get_tree().physics_frame
    checks["clear_dries_back"] = terrain.wetness < wet - 0.2
    # winter frosts the ground
    seasons.set_season("winter")
    checks["winter_frosts"] = terrain.frost > 0.4
    seasons.set_season("summer")
    checks["summer_thaws"] = terrain.frost < 0.05
    var passed := true
    for k in checks:
        if not checks[k]:
            passed = false
            print("[weather] FAIL: ", k)
    print("[weather] wetness now %.2f frost %.2f" % [terrain.wetness, terrain.frost])
    print("[weather] === verdict: ", "PASS" if passed else "FAIL", " ===")
    get_tree().quit(0 if passed else 1)

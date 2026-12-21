extends Node3D
## M2.4 headless verification: seasons change ground wetness, the tint follows
## (wetter = darker/muddier), and the season cycle advances.

var terrain: VoxelTerrain
var seasons: Node
var checks := {}


func _ready() -> void:
    terrain = VoxelTerrain.new()      # default hill shape; wetness is shape-agnostic
    add_child(terrain)
    seasons = Node.new()
    seasons.set_script(load("res://scripts/seasons.gd"))
    add_child(seasons)
    seasons.bind(terrain)


func _physics_process(_delta: float) -> void:
    _run()
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[season] === M2.4 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _chunk_tint() -> Color:
    var mats: Array = terrain._chunk_mats
    if mats.is_empty():
        return Color.WHITE
    var m: StandardMaterial3D = mats[0]
    return m.albedo_color


func _run() -> void:
    seasons.set_season("summer")                 # wetness 0.1 — dry-ish
    var summer_w: float = terrain.wetness
    var summer_tint := _chunk_tint()

    seasons.set_season("fall")                   # wetness 0.7 — muddy
    var fall_w: float = terrain.wetness
    var fall_tint := _chunk_tint()

    checks["season_sets_wetness"] = is_equal_approx(summer_w, 0.1) and is_equal_approx(fall_w, 0.7)
    var tint_diff := absf(fall_tint.r - summer_tint.r) + absf(fall_tint.g - summer_tint.g) + absf(fall_tint.b - summer_tint.b)
    checks["tint_follows_season"] = tint_diff > 0.1
    checks["wetter_is_darker"] = fall_tint.get_luminance() < summer_tint.get_luminance()

    seasons.set_season("summer")
    seasons.next_season()
    checks["cycle_advances"] = seasons.season == "fall"

    print("[season] summer_w=%.2f fall_w=%.2f  tint_lum summer=%.3f fall=%.3f  cycle->%s" \
        % [summer_w, fall_w, summer_tint.get_luminance(), fall_tint.get_luminance(), seasons.season])
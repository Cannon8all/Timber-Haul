extends Node
## M2.4 — seasons change how the ground behaves. Each season maps to a
## wetness (0 dry .. 1 muddy), which VoxelTerrain applies to traction (read by
## the tractor), rut depth, and ground tint (the M1.6 mechanics). A season is
## settable directly, steps with next_season(), or auto-cycles over time.

signal season_changed(season: String)

const SEASON_ORDER := ["spring", "summer", "fall", "winter"]
const SEASON_WETNESS := {
    "spring": 0.5,   # thaw / rain — soft ground
    "summer": 0.1,   # dry and firm
    "fall": 0.7,     # autumn rains — muddy
    "winter": 0.3,   # frozen, slushy in places
}

const SEASON_FROST := {
    "spring": 0.2,   # thaw patchiness
    "summer": 0.0,
    "fall": 0.1,
    "winter": 0.6,   # frost on the ground
}

var season := "summer"
var terrain: VoxelTerrain = null
var auto_cycle := false
var cycle_seconds := 20.0
var _t := 0.0


## Attach to a terrain and apply the current season to it.
func bind(t: VoxelTerrain) -> void:
    terrain = t
    set_season(season)


func set_season(s: String) -> void:
    if not SEASON_WETNESS.has(s):
        push_warning("unknown season: %s" % s)
        return
    season = s
    if terrain != null:
        terrain.set_wetness(SEASON_WETNESS[s])
        terrain.frost = SEASON_FROST[s]
    season_changed.emit(s)


## Step to the next season in the cycle.
func next_season() -> void:
    var idx := SEASON_ORDER.find(season)
    if idx < 0:
        idx = 0
    set_season(SEASON_ORDER[(idx + 1) % SEASON_ORDER.size()])


func _process(delta: float) -> void:
    if auto_cycle:
        _t += delta
        if _t >= cycle_seconds:
            _t = 0.0
            next_season()
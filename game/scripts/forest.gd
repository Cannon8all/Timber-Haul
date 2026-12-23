class_name TimberForest
extends RefCounted

## Phase 2.1 — the forest as data: deterministic scatter spots, stable
## per-tree IDs and map regions. An ID is a hash of (forest seed,
## centimetre-quantised position), so a tree keeps its identity across
## sessions and saves even if the scatter density is retuned later — as
## long as it still stands in the same spot. Regions are a plain grid over
## the map, ready for culling, missions and the cuttable-tree swap (2.2).


const SEED := 20261221                # the seed the visual scatter has used
const CELL := 2.6                     # metres between candidate slots

var span := 256.0                     # map side in metres
var regions_per_side := 4
var spots := PackedVector2Array()     # deterministic scatter positions
var ids := PackedInt64Array()         # stable id per spot (parallel array)


## Deterministic scatter generation — same maths as the original inline
## code in world.spawn_forest, so the forest looks exactly the same.
func generate(p_span: float, keeps: Array) -> void:
    span = p_span
    spots.clear()
    ids.clear()
    var rng := RandomNumberGenerator.new()
    rng.seed = SEED                   # deterministic — headless tests stay reproducible
    var density := FastNoiseLite.new()
    density.seed = 99
    density.fractal_type = FastNoiseLite.FRACTAL_FBM
    density.fractal_octaves = 2
    density.frequency = 0.02          # patchy clearings / thickets across the map
    for gz in int(span / CELL):
        for gx in int(span / CELL):
            var px := float(gx) * CELL + rng.randf_range(0.15, 0.85) * CELL
            var pz := float(gz) * CELL + rng.randf_range(0.15, 0.85) * CELL
            if px < 1.5 or pz < 1.5 or px > span - 1.5 or pz > span - 1.5:
                continue
            var blocked := false
            for k in keeps:
                if Vector2(px, pz).distance_to(k["p"]) < float(k["r"]):
                    blocked = true
                    break
            if blocked:
                continue
            if density.get_noise_2d(px, pz) < -0.22:
                continue              # natural clearing
            spots.append(Vector2(px, pz))
            ids.append(id_for_position(Vector2(px, pz)))


## Stable identity of a position: FNV-1a over seed + centimetre-quantised
## coordinates. Pure function — usable before/without generate().
static func id_for_position(pos: Vector2) -> int:
    # FNV-1a 64-bit offset basis as a signed literal (GDScript ints are signed)
    var h := -3750763034362895579
    h = _mix(h, SEED)
    h = _mix(h, int(round(pos.x * 100.0)))
    h = _mix(h, int(round(pos.y * 100.0)))
    return h


static func _mix(h: int, v: int) -> int:
    h = h ^ v
    h = h * 0x100000001B3             # 64-bit multiply wraps in GDScript
    return h


## Region index (row-major grid over the map) containing a world position.
func region_of(pos: Vector2) -> int:
    var rps := regions_per_side
    var rx := clampi(int(pos.x / span * rps), 0, rps - 1)
    var rz := clampi(int(pos.y / span * rps), 0, rps - 1)
    return rz * rps + rx


## Spot indices standing in a region — partitions the forest exactly once.
func trees_in_region(region: int) -> PackedInt32Array:
    var out := PackedInt32Array()
    for i in spots.size():
        if region_of(spots[i]) == region:
            out.append(i)
    return out


## Spot index whose stable id matches, or -1.
func index_of_id(id: int) -> int:
    for i in ids.size():
        if ids[i] == id:
            return i
    return -1
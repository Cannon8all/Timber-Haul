class_name TimberTerrainData
extends RefCounted
## Phase 1.3 — the terrain as pure data: column heights, the unquantized
## accumulation buffer (ruts), the trample mask and all height math.
## No nodes and no meshes live here: voxel_terrain.gd owns the chunk nodes
## and only asks this object for heights and deform results.

const MUD_DEPTH_BONUS := 1.0                 # fully-wet ruts sink 2x deeper

var grid_size := 64
var chunk_size := 8
var cell_size := 0.5
var voxel_step := 0.25
var min_height := -3.0

var heights := PackedFloat32Array()          ## quantized column heights, idx = z*grid_size+x
var raw_heights := PackedFloat32Array()      ## unquantized accumulation buffer (ruts sink gradually)
var trampled := PackedFloat32Array()         ## 0..1 per cell: grass worn to bare dirt
var wetness := 0.0                           ## 0 = dry .. 1 = muddy
var shape_name := ""                         ## "hill" / "valley" / "bigmap"

## Phase 1.9 — bigmap heights are generated lazily, one cell at a time (the
## whole-grid formula over 2000² cells would freeze startup for seconds).
## _gen records which cells exist; noise objects are cached for the hot path.
var _gen: PackedByteArray = PackedByteArray()
var _fn: FastNoiseLite = null
var _fn2: FastNoiseLite = null


## Allocate the arrays, generate the requested shape and quantize.
## "bigmap" is lazy: cells are generated on demand by ensure_cell().
func setup(shape: String) -> void:
    shape_name = shape
    heights.resize(grid_size * grid_size)
    raw_heights.resize(grid_size * grid_size)
    trampled.resize(grid_size * grid_size)
    _gen.resize(grid_size * grid_size)
    match shape:
        "valley":
            generate_valley()
            quantize_all()
            _gen.fill(1)
        _:
            if shape == "bigmap":
                return                      # lazy: nothing to pre-generate
            generate_hills()
            quantize_all()
            _gen.fill(1)


func generate_hills() -> void:
    for z in grid_size:
        for x in grid_size:
            raw_heights[z * grid_size + x] = _hills_cell(x, z)


func _hills_cell(x: int, z: int) -> float:
    var nx := float(x) / float(grid_size) - 0.5
    var nz := float(z) / float(grid_size) - 0.5
    var h := 3.5 * exp(-(nx * nx + nz * nz) * 5.0)
    h += 0.8 * sin(float(x) * 0.21) * cos(float(z) * 0.17)
    h += 0.4 * sin(float(x) * 0.07 + float(z) * 0.11)
    return h


## M2.1 — a river valley: a meandering low channel (the river) with valley
## walls rising on both sides, plus gentle rolling hills. The channel stays
## well below the walls so it can hold water and reads clearly from above.
func generate_valley() -> void:
    for z in grid_size:
        for x in grid_size:
            raw_heights[z * grid_size + x] = _valley_cell(x, z)


func _valley_cell(x: int, z: int) -> float:
    var gs := float(grid_size)
    var half := gs * 0.5
    # river centreline meanders across the world (along X)
    var rz := half + sin(float(x) * 0.12) * (gs * 0.12)
    var d := absf(float(z) - rz)               # distance from the river (cells)
    # valley cross-section: low channel -> walls rising with distance
    var t := clampf(d / (gs * 0.45), 0.0, 1.0)
    var h := 0.2 + 5.5 * t * t
    # gentle rolling hills, damped near the channel so the river bed stays
    # a clean low channel below the waterline (raftable, not pebbled)
    var hill := 0.7 * sin(float(x) * 0.21) * cos(float(z) * 0.17) + 0.35 * sin(float(x) * 0.07 + float(z) * 0.11)
    h += hill * smoothstep(0.0, 13.0, d)
    return h


## The big map: the home 32 m box (cells 0..63) keeps the EXACT M1 hill
## formula so every test, landmark and save stays valid; outside it the same
## formula continues and broad, gently rolling hills ramp in beyond the home
## box — slopes stay inside what the tractor can climb (no stranded-vehicle
## softlocks). Phase 1.9: evaluated per cell on demand (the map is 1 km =
## 2000² cells; pre-generating the whole grid stalls startup for seconds).
func _bigmap_cell(x: int, z: int) -> float:
    var wx := float(x) * cell_size
    var wz := float(z) * cell_size
    # the M1 formula, grid-64 normalised: identical inside the home box
    var nx := float(x) / 64.0 - 0.5
    var nz := float(z) / 64.0 - 0.5
    var h := 3.5 * exp(-(nx * nx + nz * nz) * 5.0)
    h += 0.8 * sin(float(x) * 0.21) * cos(float(z) * 0.17)
    h += 0.4 * sin(float(x) * 0.07 + float(z) * 0.11)
    # rolling hills, ramped in outside the home box (cells 64..112)
    var m := maxf(smoothstep(64.0, 112.0, float(x)), smoothstep(64.0, 112.0, float(z)))
    h += m * ((_noise().get_noise_2d(wx, wz) * 0.5 + 0.5) * 4.6
            + _noise2().get_noise_2d(wx, wz) * 2.2)
    # Phase 6.1 — MAP.md shaping: location pads, road corridors and the
    # river channel on top of the rolling base
    h = MapData.shape(wx, wz, h)
    return h


func _noise() -> FastNoiseLite:
    if _fn == null:
        _fn = FastNoiseLite.new()
        _fn.seed = 90210
        _fn.fractal_type = FastNoiseLite.FRACTAL_FBM
        _fn.fractal_octaves = 2
        _fn.frequency = 0.0045        # per metre -> ~220 m wavelengths, ~9° max slope
    return _fn


func _noise2() -> FastNoiseLite:
    if _fn2 == null:
        _fn2 = FastNoiseLite.new()
        _fn2.seed = 5150
        _fn2.fractal_type = FastNoiseLite.FRACTAL_FBM
        _fn2.fractal_octaves = 2
        _fn2.frequency = 0.0018       # very broad swells for horizon variety
    return _fn2


## Generate one cell if it does not exist yet (lazy bigmap). Pure math on
## cached noise objects — main-thread only; workers read ensured snapshots.
func ensure_cell(x: int, z: int) -> void:
    x = clampi(x, 0, grid_size - 1)
    z = clampi(z, 0, grid_size - 1)
    var gidx := z * grid_size + x
    if _gen[gidx] != 0:
        return
    _gen[gidx] = 1
    var h := _bigmap_cell(x, z)
    raw_heights[gidx] = h
    heights[gidx] = round(h / voxel_step) * voxel_step


## Ensure every cell of an w×w square (called before chunk snapshots).
func ensure_square(x0: int, z0: int, w: int) -> void:
    for vz in w:
        for vx in w:
            ensure_cell(x0 + vx, z0 + vz)


## Phase 1.9 — generate every remaining cell now (one-time cost for the lazy
## bigmap). Used by things that need the WHOLE heightfield defined at once,
## e.g. the save test's terrain hash: a hash over placeholder zeros would be
## a hash of "how many frames have elapsed", not of the terrain.
func generate_all() -> void:
    if shape_name != "bigmap":
        return                      # hill/valley are fully generated at setup
    for z in grid_size:
        for x in grid_size:
            ensure_cell(x, z)


## Phase 1.8 — regenerate one cell to its pristine generated value (used to
## roll back chunks modified this session but absent from the save, so a
## chunk-only save still restores the exact terrain at save time).
func reset_cell(x: int, z: int) -> void:
    x = clampi(x, 0, grid_size - 1)
    z = clampi(z, 0, grid_size - 1)
    var gidx := z * grid_size + x
    var h := 0.0
    match shape_name:
        "valley":
            h = _valley_cell(x, z)
        "bigmap":
            h = _bigmap_cell(x, z)
        _:
            h = _hills_cell(x, z)
    raw_heights[gidx] = h
    heights[gidx] = round(h / voxel_step) * voxel_step
    _gen[gidx] = 1


func quantize_all() -> void:
    for i in heights.size():
        heights[i] = round(raw_heights[i] / voxel_step) * voxel_step


func cell_height(x: int, z: int) -> float:
    x = clampi(x, 0, grid_size - 1)
    z = clampi(z, 0, grid_size - 1)
    ensure_cell(x, z)
    return heights[z * grid_size + x]


func vertex_height(x: int, z: int) -> float:
    # average of the 4 cells touching this vertex for smoother shading
    var x0 := clampi(x - 1, 0, grid_size - 1)
    var z0 := clampi(z - 1, 0, grid_size - 1)
    var x1 := clampi(x, 0, grid_size - 1)
    var z1 := clampi(z, 0, grid_size - 1)
    var h := (cell_height(x0, z0) + cell_height(x1, z0)
            + cell_height(x0, z1) + cell_height(x1, z1))
    return h * 0.25


func height_at(world_x: float, world_z: float) -> float:
    var x := clampi(int(floor(world_x / cell_size)), 0, grid_size - 1)
    var z := clampi(int(floor(world_z / cell_size)), 0, grid_size - 1)
    ensure_cell(x, z)
    return heights[z * grid_size + x]


func trample_at_world(x: float, z: float) -> float:
    var cx := clampi(int(floor(x / cell_size)), 0, grid_size - 1)
    var cz := clampi(int(floor(z / cell_size)), 0, grid_size - 1)
    return trampled[cz * grid_size + cx]


func world_size() -> float:
    return float(grid_size) * cell_size


## Lower terrain in a circular falloff around a world-space point.
## Accumulates in raw_heights; returns true when a QUANTIZED height actually
## changed (thin ruts don't trigger rebuilds). Dirty-chunk marking is the
## caller's job (voxel_terrain.gd) — this object stays pure data.
func deform(world_pos: Vector3, radius: float, depth: float) -> bool:
    var cx := int(floor(world_pos.x / cell_size))
    var cz := int(floor(world_pos.z / cell_size))
    var r_cells := int(ceil(radius / cell_size))
    var changed := false
    for dz in range(-r_cells, r_cells + 1):
        var z := cz + dz
        if z < 0 or z >= grid_size:
            continue
        for dx in range(-r_cells, r_cells + 1):
            var x := cx + dx
            if x < 0 or x >= grid_size:
                continue
            var d := sqrt(float(dx * dx + dz * dz)) * cell_size
            if d > radius:
                continue
            var falloff := 1.0 - d / radius
            var gidx := z * grid_size + x
            ensure_cell(x, z)
            # mud: wet ground gives way more under the same load (M1.6)
            var eff_depth := depth * (1.0 + wetness * MUD_DEPTH_BONUS)
            var nh := raw_heights[gidx] - eff_depth * falloff * falloff
            raw_heights[gidx] = maxf(min_height, nh)
            var q: float = round(raw_heights[gidx] / voxel_step) * voxel_step
            if q != heights[gidx]:
                heights[gidx] = q
                changed = true
    return changed


## Deform along a segment (wheel ruts).
func rut(from: Vector3, to: Vector3, radius: float, depth: float) -> void:
    var dist := from.distance_to(to)
    var steps := maxi(1, int(ceil(dist / (cell_size * 0.5))))
    for s in steps:
        var t := float(s) / float(steps)
        deform(from.lerp(to, t), radius, depth)


## Wear the grass down to bare dirt (0..1 per cell, circular falloff).
## Returns true when a cell crosses a 0.2 visual step.
func trample(world_pos: Vector3, radius: float, amount: float) -> bool:
    var cx := int(floor(world_pos.x / cell_size))
    var cz := int(floor(world_pos.z / cell_size))
    var r_cells := int(ceil(radius / cell_size))
    var changed := false
    for dz in range(-r_cells, r_cells + 1):
        var z := cz + dz
        if z < 0 or z >= grid_size:
            continue
        for dx in range(-r_cells, r_cells + 1):
            var x := cx + dx
            if x < 0 or x >= grid_size:
                continue
            var d := sqrt(float(dx * dx + dz * dz)) * cell_size
            if d > radius:
                continue
            var falloff := 1.0 - d / radius
            var gidx := z * grid_size + x
            var old := trampled[gidx]
            var nv := clampf(old + amount * falloff, 0.0, 1.0)
            trampled[gidx] = nv
            if int(old / 0.2) != int(nv / 0.2):
                changed = true
    return changed


## Rain softens the ground (M1.6): ruts sink deeper (applied in deform()),
## traction drops (read by the tractor). Call with 0..1.
func set_wetness(w: float) -> void:
    wetness = clampf(w, 0.0, 1.0)


## M1.4 save/load: adopt restored height arrays.
func restore_saved_heights(h: PackedFloat32Array, raw: PackedFloat32Array) -> void:
    heights = h
    raw_heights = raw
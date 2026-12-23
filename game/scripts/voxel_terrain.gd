class_name VoxelTerrain
extends Node3D
## Heightfield voxel terrain with deformation + CHUNKED mesh/collision rebuild.
##
## The grid is split into fixed chunks; only chunks whose quantized heights
## actually changed are rebuilt. This keeps per-rebuild cost small enough for
## GDScript (a full-grid rebuild costs ~20ms and hitches; a chunk rebuild is
## ~0.2ms). All rebuilds are timed and counted for the benchmark harness.

signal mesh_rebuilt(rebuild_us: int, deform_count: int)

@export var grid_size: int = 64          ## cells per side (64 @ 0.5m = 32m x 32m)
@export var terrain_shape := "hill"      ## "hill" (M1 slice) or "valley" (M2 river valley)
@export var cell_size: float = 0.5       ## meters per cell
@export var voxel_step: float = 0.25     ## height quantization (voxel look)
@export var chunk_size: int = 8          ## cells per chunk side
@export var min_height: float = -3.0
@export var max_rebuilds_per_frame: int = 12  ## hitch guard

var heights: PackedFloat32Array          ## quantized column heights, idx = z*grid_size+x
var raw_heights: PackedFloat32Array      ## unquantized accumulation buffer (ruts sink gradually)

# --- weather (M1.6): rain softens the ground into mud ---
# The chunk albedo stays near-neutral: the vivid palette lives in the
# per-vertex tint (_terrain_tint), so mud darkening multiplies cleanly.
const DRY_COLOR := Color(0.96, 0.93, 0.88)
const MUD_COLOR := Color(0.44, 0.32, 0.21)    # dark, saturated mud
const MUD_DEPTH_BONUS := 1.0                 # fully-wet ruts sink 2x deeper
var wetness := 0.0                           # 0 = dry .. 1 = muddy
var _chunk_mats: Array = []                  ## per-chunk materials (for the tint)

## Trample mask (0..1 per cell): grass worn to bare dirt by wheels/feet.
## Recoloured in _terrain_tint and sunk slightly by deform() ruts.
var trampled: PackedFloat32Array = PackedFloat32Array()
const TRAMPLE_COLOR := Color(0.40, 0.26, 0.13)   # worn earth, darker than fresh dirt

## Optional detail texture multiplied into the ground albedo (set by game.gd
## before _ready; the chunk mesh carries world-space UVs for it).
var ground_texture: Texture2D = null

# --- instrumentation (read by benchmark.gd) ---
var rebuild_count: int = 0
var rebuild_time_total_us: int = 0
var rebuild_time_max_us: int = 0
var deform_count: int = 0
var last_rebuild_us: int = 0

var chunks_x := 0
var chunks_z := 0
var _chunk_meshes: Array = []            ## MeshInstance3D per chunk
var _chunk_bodies: Array = []            ## StaticBody3D per chunk
var _chunk_dirty: Array = []             ## bool per chunk
var _chunk_indices: Dictionary = {}      ## cached static index arrays per chunk

var _deform_queue: Array = []            ## (chunk_x, chunk_z) pairs pending rebuild


func _ready() -> void:
    chunks_x = grid_size / chunk_size
    chunks_z = grid_size / chunk_size
    heights = PackedFloat32Array()
    heights.resize(grid_size * grid_size)
    raw_heights = PackedFloat32Array()
    raw_heights.resize(grid_size * grid_size)
    trampled = PackedFloat32Array()
    trampled.resize(grid_size * grid_size)
    if terrain_shape == "valley":
        _generate_valley()
    elif terrain_shape == "bigmap":
        _generate_bigmap()
    else:
        _generate_hills()
    _quantize_all()
    _build_chunks()
    _rebuild_all()
    _build_skirt()


func _generate_hills() -> void:
    for z in grid_size:
        for x in grid_size:
            var nx := float(x) / float(grid_size) - 0.5
            var nz := float(z) / float(grid_size) - 0.5
            var h := 3.5 * exp(-(nx * nx + nz * nz) * 5.0)
            h += 0.8 * sin(float(x) * 0.21) * cos(float(z) * 0.17)
            h += 0.4 * sin(float(x) * 0.07 + float(z) * 0.11)
            raw_heights[z * grid_size + x] = h


## M2.1 — a river valley: a meandering low channel (the river) with valley
## walls rising on both sides, plus gentle rolling hills. Used when
## terrain_shape == "valley". The channel stays well below the walls so it
## can hold water and reads clearly from above.
func _generate_valley() -> void:
    var gs := float(grid_size)
    var half := gs * 0.5
    for z in grid_size:
        for x in grid_size:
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
            raw_heights[z * grid_size + x] = h


## The big map (game.gd uses grid 512 @ 0.5 m = 256 m x 256 m, ~64x the M1
## area). The home 32 m box (cells 0..63) keeps the EXACT M1 hill formula so
## every test, landmark and save stays valid; outside it the same formula
## continues (the dome fades to zero, the sines are continuous) and broad,
## gently rolling hills ramp in beyond a 24 m blend band — slopes stay inside
## what the tractor can climb (no stranded-vehicle softlocks).
func _generate_bigmap() -> void:
    var fn := FastNoiseLite.new()
    fn.seed = 90210
    fn.fractal_type = FastNoiseLite.FRACTAL_FBM
    fn.fractal_octaves = 2
    fn.frequency = 0.0045        # per metre -> ~220 m wavelengths, ~9° max slope
    var fn2 := FastNoiseLite.new()
    fn2.seed = 5150
    fn2.fractal_type = FastNoiseLite.FRACTAL_FBM
    fn2.fractal_octaves = 2
    fn2.frequency = 0.0018       # very broad swells for horizon variety
    for z in grid_size:
        var wz := float(z) * cell_size
        for x in grid_size:
            var wx := float(x) * cell_size
            # the M1 formula, grid-64 normalised: identical inside the home box
            var nx := float(x) / 64.0 - 0.5
            var nz := float(z) / 64.0 - 0.5
            var h := 3.5 * exp(-(nx * nx + nz * nz) * 5.0)
            h += 0.8 * sin(float(x) * 0.21) * cos(float(z) * 0.17)
            h += 0.4 * sin(float(x) * 0.07 + float(z) * 0.11)
            # rolling hills, ramped in outside the home box (cells 64..112)
            var m := maxf(smoothstep(64.0, 112.0, float(x)), smoothstep(64.0, 112.0, float(z)))
            h += m * ((fn.get_noise_2d(wx, wz) * 0.5 + 0.5) * 4.6 + fn2.get_noise_2d(wx, wz) * 2.2)
            raw_heights[z * grid_size + x] = h


func _quantize_all() -> void:
    for i in heights.size():
        heights[i] = round(raw_heights[i] / voxel_step) * voxel_step


func _build_chunks() -> void:
    _chunk_meshes.clear()
    _chunk_bodies.clear()
    _chunk_dirty.clear()
    _chunk_indices.clear()
    _chunk_mats.clear()
    for cz in chunks_z:
        for cx in chunks_x:
            var idx := cz * chunks_x + cx
            var mi := MeshInstance3D.new()
            mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            var mat := StandardMaterial3D.new()
            mat.albedo_color = DRY_COLOR
            mat.roughness = 1.0
            # Double-sided: a winding-order slip would otherwise make patches of
            # the ground invisible (the classic "see-through terrain" bug).
            mat.cull_mode = BaseMaterial3D.CULL_DISABLED
            # per-vertex ground tinting (see _terrain_tint) multiplies the albedo
            mat.vertex_color_use_as_albedo = true
            if ground_texture != null:
                mat.albedo_texture = ground_texture   # fine world-space detail
            mi.material_override = mat
            add_child(mi)
            _chunk_meshes.append(mi)
            _chunk_mats.append(mat)

            var body := StaticBody3D.new()
            body.collision_layer = 1
            body.collision_mask = 1
            var cs := CollisionShape3D.new()
            body.add_child(cs)
            add_child(body)
            _chunk_bodies.append(body)
            _chunk_dirty.append(false)
            _chunk_indices[idx] = _make_chunk_indices()


## Static triangle indices for one chunk (never changes).
func _make_chunk_indices() -> PackedInt32Array:
    var n := chunk_size + 1
    var idx_arr := PackedInt32Array()
    idx_arr.resize(chunk_size * chunk_size * 6)
    var p := 0
    for z in chunk_size:
        for x in chunk_size:
            var a := z * n + x
            var b := a + 1
            var c := a + n
            var d := c + 1
            idx_arr[p] = a
            idx_arr[p + 1] = c
            idx_arr[p + 2] = b
            idx_arr[p + 3] = b
            idx_arr[p + 4] = c
            idx_arr[p + 5] = d
            p += 6
    return idx_arr


func _process(_delta: float) -> void:
    if _deform_queue.is_empty():
        return
    var budget := maxi(1, max_rebuilds_per_frame)
    while not _deform_queue.is_empty() and budget > 0:
        var entry: Array = _deform_queue.pop_front()
        _rebuild_chunk(entry[0], entry[1])
        budget -= 1


## Lower terrain in a circular falloff around a world-space point.
## Accumulates in raw_heights; only marks chunks dirty when the QUANTIZED
## height actually changes (thin ruts don't trigger rebuilds).
func deform(world_pos: Vector3, radius: float, depth: float) -> bool:
    deform_count += 1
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
            # mud: wet ground gives way more under the same load (M1.6)
            var eff_depth := depth * (1.0 + wetness * MUD_DEPTH_BONUS)
            var nh := raw_heights[gidx] - eff_depth * falloff * falloff
            raw_heights[gidx] = maxf(min_height, nh)
            var q: float = round(raw_heights[gidx] / voxel_step) * voxel_step
            if q != heights[gidx]:
                heights[gidx] = q
                changed = true
    if changed:
        _mark_dirty_around(cx, cz, r_cells)
    return changed


## Deform along a segment (wheel ruts).
func rut(from: Vector3, to: Vector3, radius: float, depth: float) -> void:
    var dist := from.distance_to(to)
    var steps := maxi(1, int(ceil(dist / (cell_size * 0.5))))
    for s in steps:
        var t := float(s) / float(steps)
        deform(from.lerp(to, t), radius, depth)


## Wear the grass down to bare dirt (0..1 per cell, circular falloff). Chunks
## are re-queued only when a cell crosses a 0.2 visual step, so a slow trample
## path recolours progressively without rebuilding every frame.
func trample(world_pos: Vector3, radius: float, amount: float) -> void:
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
    if changed:
        _mark_dirty_around(cx, cz, r_cells)


func _trample_at_world(x: float, z: float) -> float:
    var cx := clampi(int(floor(x / cell_size)), 0, grid_size - 1)
    var cz := clampi(int(floor(z / cell_size)), 0, grid_size - 1)
    return trampled[cz * grid_size + cx]


## Rain softens the ground (M1.6): ruts sink deeper (applied in deform()),
## traction drops (read by the tractor), and the ground turns a darker, wetter
## brown. Call with 0..1.
func set_wetness(w: float) -> void:
    wetness = clampf(w, 0.0, 1.0)
    var tint := DRY_COLOR.lerp(MUD_COLOR, wetness)
    for mat in _chunk_mats:
        mat.albedo_color = tint


func height_at(world_x: float, world_z: float) -> float:
    var x := clampi(int(floor(world_x / cell_size)), 0, grid_size - 1)
    var z := clampi(int(floor(world_z / cell_size)), 0, grid_size - 1)
    return heights[z * grid_size + x]


## Number of chunks whose mesh has been built (F3 overlay; streaming later).
func loaded_chunks() -> int:
    var n := 0
    for mi in _chunk_meshes:
        if mi is MeshInstance3D and (mi as MeshInstance3D).mesh != null:
            n += 1
    return n


func world_size() -> float:
    return float(grid_size) * cell_size


## M1.4 save/load: adopt restored height arrays and rebuild every chunk.
## (Public so game.gd can restore without reaching into private rebuilds.)
func restore_saved_heights(h: PackedFloat32Array, raw: PackedFloat32Array) -> void:
    heights = h
    raw_heights = raw
    _rebuild_all()


func _mark_dirty_around(cx: int, cz: int, r_cells: int) -> void:
    var x0 := clampi((cx - r_cells) / chunk_size, 0, chunks_x - 1)
    var x1 := clampi((cx + r_cells) / chunk_size, 0, chunks_x - 1)
    var z0 := clampi((cz - r_cells) / chunk_size, 0, chunks_z - 1)
    var z1 := clampi((cz + r_cells) / chunk_size, 0, chunks_z - 1)
    for z in range(z0, z1 + 1):
        for x in range(x0, x1 + 1):
            _queue_chunk(x, z)


func _queue_chunk(x: int, z: int) -> void:
    var idx := z * chunks_x + x
    if _chunk_dirty[idx]:
        return
    _chunk_dirty[idx] = true
    _deform_queue.append([x, z])


func _rebuild_all() -> void:
    for z in chunks_z:
        for x in chunks_x:
            _chunk_dirty[z * chunks_x + x] = true
            _rebuild_chunk(x, z)


func _rebuild_chunk(cx: int, cz: int) -> void:
    var t0 := Time.get_ticks_usec()
    var idx := cz * chunks_x + cx
    if not _chunk_dirty[idx]:
        return
    _chunk_dirty[idx] = false

    var x0 := cx * chunk_size
    var z0 := cz * chunk_size
    var n := chunk_size + 1

    # --- vertices + normals + tint + UVs (global heights, so seams match) ---
    var verts := PackedVector3Array()
    verts.resize(n * n)
    var norms := PackedVector3Array()
    norms.resize(n * n)
    var cols := PackedColorArray()
    cols.resize(n * n)
    var uvs := PackedVector2Array()
    uvs.resize(n * n)
    for vz in n:
        for vx in n:
            var gx := x0 + vx
            var gz := z0 + vz
            var h := _vertex_height(gx, gz)
            verts[vz * n + vx] = Vector3(float(gx) * cell_size, h, float(gz) * cell_size)
            var hx := _vertex_height(mini(gx + 1, grid_size), gz) - _vertex_height(maxi(gx - 1, 0), gz)
            var hz := _vertex_height(gx, mini(gz + 1, grid_size)) - _vertex_height(gx, maxi(gz - 1, 0))
            norms[vz * n + vx] = Vector3(-hx / (2.0 * cell_size), 1.0, -hz / (2.0 * cell_size)).normalized()
            cols[vz * n + vx] = _terrain_tint(float(gx) * cell_size, float(gz) * cell_size, h)
            # world-space planar UVs so the ground detail texture tiles seamlessly
            uvs[vz * n + vx] = Vector2(float(gx) * cell_size * 0.25, float(gz) * cell_size * 0.25)

    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = verts
    arrays[Mesh.ARRAY_NORMAL] = norms
    arrays[Mesh.ARRAY_COLOR] = cols
    arrays[Mesh.ARRAY_TEX_UV] = uvs
    arrays[Mesh.ARRAY_INDEX] = _chunk_indices[idx]
    var am := ArrayMesh.new()
    am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    _chunk_meshes[idx].mesh = am

    # --- collision (same cells, trimesh) ---
    var faces := PackedVector3Array()
    faces.resize(chunk_size * chunk_size * 6)
    var p := 0
    for z in chunk_size:
        for x in chunk_size:
            var gx := x0 + x
            var gz := z0 + z
            var p00 := Vector3(float(gx) * cell_size, _cell_height(gx, gz), float(gz) * cell_size)
            var p10 := Vector3(float(gx + 1) * cell_size, _cell_height(gx + 1, gz), float(gz) * cell_size)
            var p01 := Vector3(float(gx) * cell_size, _cell_height(gx, gz + 1), float(gz + 1) * cell_size)
            var p11 := Vector3(float(gx + 1) * cell_size, _cell_height(gx + 1, gz + 1), float(gz + 1) * cell_size)
            faces[p] = p00
            faces[p + 1] = p01
            faces[p + 2] = p10
            faces[p + 3] = p10
            faces[p + 4] = p01
            faces[p + 5] = p11
            p += 6
    var shape := ConcavePolygonShape3D.new()
    shape.set_faces(faces)
    # CRITICAL: concave shapes are single-sided by default; accept both sides.
    shape.set_backface_collision_enabled(true)
    var body: StaticBody3D = _chunk_bodies[idx]
    (body.get_child(0) as CollisionShape3D).shape = shape

    var dt := Time.get_ticks_usec() - t0
    rebuild_count += 1
    rebuild_time_total_us += dt
    last_rebuild_us = dt
    if dt > rebuild_time_max_us:
        rebuild_time_max_us = dt
    mesh_rebuilt.emit(dt, deform_count)


func _cell_height(x: int, z: int) -> float:
    x = clampi(x, 0, grid_size - 1)
    z = clampi(z, 0, grid_size - 1)
    return heights[z * grid_size + x]


func _vertex_height(x: int, z: int) -> float:
    # average of the 4 cells touching this vertex for smoother shading
    var x0 := clampi(x - 1, 0, grid_size - 1)
    var z0 := clampi(z - 1, 0, grid_size - 1)
    var x1 := clampi(x, 0, grid_size - 1)
    var z1 := clampi(z, 0, grid_size - 1)
    var h := (_cell_height(x0, z0) + _cell_height(x1, z0)
            + _cell_height(x0, z1) + _cell_height(x1, z1))
    return h * 0.25


## A dark "earth" apron around the island. The heightfield is an open surface
## with no underside, so without this the player can see straight under the
## map from the edges. Static — deformation never reaches the border.
func _build_skirt() -> void:
    var n := grid_size + 1
    var w := float(grid_size) * cell_size
    var bottom := min_height - 8.0
    var verts := PackedVector3Array()
    var norms := PackedVector3Array()
    var idx := PackedInt32Array()
    # four rim strips: top verts ride the terrain edge, bottom verts at `bottom`
    for s in 4:
        var out_n := Vector3.ZERO
        match s:
            0: out_n = Vector3(0, 0, -1)    # north rim (z = 0)
            1: out_n = Vector3(0, 0, 1)     # south rim (z = grid_size)
            2: out_n = Vector3(-1, 0, 0)    # west rim (x = 0)
            3: out_n = Vector3(1, 0, 0)     # east rim (x = grid_size)
        var base := verts.size()
        for i in n:
            var px := 0.0
            var pz := 0.0
            var gx := 0
            var gz := 0
            match s:
                0: px = float(i) * cell_size; pz = 0.0; gx = i; gz = 0
                1: px = float(i) * cell_size; pz = w; gx = i; gz = grid_size
                2: px = 0.0; pz = float(i) * cell_size; gx = 0; gz = i
                3: px = w; pz = float(i) * cell_size; gx = grid_size; gz = i
            verts.append(Vector3(px, _vertex_height(gx, gz), pz))
            norms.append(out_n)
            verts.append(Vector3(px, bottom, pz))
            norms.append(out_n)
        for i in grid_size:
            var ta := base + i * 2
            idx.append_array(PackedInt32Array([ta, ta + 1, ta + 2, ta + 1, ta + 3, ta + 2]))
    # bottom cap so the island reads solid from below too
    var cap := verts.size()
    var down := Vector3(0, -1, 0)
    verts.append_array([
        Vector3(0, bottom, 0), Vector3(w, bottom, 0),
        Vector3(0, bottom, w), Vector3(w, bottom, w),
    ])
    for _i in 4:
        norms.append(down)
    idx.append_array(PackedInt32Array([cap, cap + 2, cap + 1, cap + 1, cap + 2, cap + 3]))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = verts
    arrays[Mesh.ARRAY_NORMAL] = norms
    arrays[Mesh.ARRAY_INDEX] = idx
    var am := ArrayMesh.new()
    am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.19, 0.14, 0.10)
    mat.roughness = 1.0
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    var mi := MeshInstance3D.new()
    mi.mesh = am
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)


## Deterministic ground tint (no texture assets needed): lush saturated grass
## on low ground, warm red-brown earth up high, patchy meadow variation and
## fine grain — the reference-art look. Multiplied into the near-neutral
## chunk albedo, so set_wetness still darkens everything toward mud.
func _terrain_tint(x: float, z: float, h: float) -> Color:
    var n1 := sin(x * 0.55 + sin(z * 0.31) * 2.0)
    var n2 := sin(z * 0.71 + sin(x * 0.23) * 1.7)
    var n3 := sin(x * 1.9 + 0.7) * sin(z * 2.3 + 1.3)     # mid-scale mottling
    var patch := (n1 + n2) * 0.3 + n3 * 0.2 + 0.5         # 0..1 patches
    var grass_a := Color(0.36, 0.55, 0.17)                # deep green
    var grass_b := Color(0.58, 0.74, 0.28)                # sunny yellow-green
    var earth := Color(0.60, 0.37, 0.19)                  # warm red-brown dirt
    var g := grass_a.lerp(grass_b, clampf(patch * 1.5, 0.0, 1.0))
    var dry_amt := clampf((h - 1.4) / 2.8, 0.0, 1.0) * 0.75
    var c := g.lerp(earth, dry_amt)
    # trampled ground: grass worn to bare trodden earth under wheels/feet
    var tr := _trample_at_world(x, z)
    if tr > 0.0:
        c = c.lerp(TRAMPLE_COLOR, clampf(tr * 1.15, 0.0, 0.9))
    var grain := sin(x * 6.7 + z * 3.1) * 0.03 + n3 * 0.02   # fine grain
    return Color(clampf(c.r + grain, 0, 1), clampf(c.g + grain, 0, 1),
            clampf(c.b + grain, 0, 1), 1.0)
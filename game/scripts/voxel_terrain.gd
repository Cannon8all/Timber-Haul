class_name VoxelTerrain
extends Node3D
## Heightfield voxel terrain with deformation + CHUNKED mesh/collision rebuild.
##
## Phase 1.3: the heights, ruts and trample mask live in TimberTerrainData
## (terrain_data.gd). This node owns the chunk nodes (mesh + collision), the
## dirty-chunk queue and the rebuild budget, and forwards the data-facing API
## so existing callers are unchanged.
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
## Phase 1.4 — chunk streaming: chunks within load_radius are built (mesh +
## collision); beyond it they are unloaded. Builds entering the radius are
## capped per frame by stream_budget_per_frame.
@export var load_radius: float = 100.0
@export var stream_budget_per_frame: int = 8
## Phase 1.6/1.9 — distant ground is ONE low-detail mesh spanning the whole
## map (single draw call, no collision), built under the full-detail chunks.
## Per-chunk LOD meshes were dropped: on a 1 km map that is 15,625 extra
## draw calls per frame.
@export var far_mesh_divisions := 125       ## quads per side of the far mesh
## Who to keep loaded around, set by the game each frame (player or tractor).
var streaming_center := Vector3.ZERO
## Phase 3.1 — a second streaming focus (the tractor when parked or when the
## player drives it): chunks must be loaded around BOTH so nothing ever sits
## on the collision-less far mesh and sinks. Vector3.INF = unused.
var streaming_center_b := Vector3.INF

## Phase 1.3 — pure data (heights, ruts, trample). Set in _ready.
var data: TimberTerrainData

# --- weather (M1.6): rain softens the ground into mud ---
# Phase 6.4: frost, 0..1, tints the ground pale in winter
# The chunk albedo stays near-neutral: the vivid palette lives in the
# per-vertex tint (_terrain_tint), so mud darkening multiplies cleanly.
const DRY_COLOR := Color(0.96, 0.93, 0.88)
const MUD_COLOR := Color(0.44, 0.32, 0.21)    # dark, saturated mud
const TRAMPLE_COLOR := Color(0.40, 0.26, 0.13)   # worn earth, darker than fresh dirt
const ROAD_COLOR := Color(0.66, 0.63, 0.58)      # Phase 6.2: firm gravel road
const FROST_COLOR := Color(0.82, 0.86, 0.90)     # Phase 6.4: winter frost
var _chunk_mats: Array = []                  ## per-chunk materials (for the tint)

## Optional detail texture multiplied into the ground albedo (set by game.gd
## before _ready; the chunk mesh carries world-space UVs for it).
var ground_texture: Texture2D = null

# --- instrumentation (read by benchmark.gd) ---
var rebuild_count: int = 0
var rebuild_time_total_us: int = 0
var rebuild_time_max_us: int = 0
var deform_count: int = 0
var last_rebuild_us: int = 0

# --- Phase 1.5 — worker-thread chunk building ---
# Mesh/collision computation runs on a background thread; the main thread
# only applies finished results (mesh + shape) and keeps the scene tree
# untouched off-thread. Requests and responses are mutex-guarded queues.
var _worker: Thread
var _worker_on := false
var _req_mutex := Mutex.new()
var _resp_mutex := Mutex.new()
var _req_queue: Array = []
var _resp_queue: Array = []

var chunks_x := 0
var chunks_z := 0
var _chunk_meshes: Array = []            ## MeshInstance3D per chunk
var _chunk_bodies: Array = []            ## StaticBody3D per chunk
var _chunk_dirty: Array = []             ## bool per chunk
var _chunk_indices: Dictionary = {}      ## cached static index arrays per chunk
var _chunk_loaded: Array = []            ## bool per chunk: mesh + collision exist
var _chunk_modified: Array = []          ## bool per chunk: player-deformed (for saves)

var _deform_queue: Array = []            ## (chunk_x, chunk_z) pairs pending rebuild
var _far_mi: MeshInstance3D = null       ## Phase 1.6/1.9: one low-detail ground mesh
var _loaded_count := 0                   ## chunks with a mesh built (F3 overlay)

## Forwarding views of the data arrays (phase 1.3): callers keep reading
## terrain.heights / raw_heights / trampled / wetness as before.
var heights: PackedFloat32Array:
    get: return data.heights
var raw_heights: PackedFloat32Array:
    get: return data.raw_heights
var trampled: PackedFloat32Array:
    get: return data.trampled
var wetness: float:
    get: return data.wetness
    set(value):
        data.set_wetness(value)
        _retint_chunks()


func _ready() -> void:
    chunks_x = grid_size / chunk_size
    chunks_z = grid_size / chunk_size
    data = TimberTerrainData.new()
    data.grid_size = grid_size
    data.chunk_size = chunk_size
    data.cell_size = cell_size
    data.voxel_step = voxel_step
    data.min_height = min_height
    data.setup(terrain_shape)
    _build_chunks()
    _init_streaming()
    _build_skirt()
    _build_far_mesh()
    _start_worker()


func _exit_tree() -> void:
    if _worker != null and _worker.is_started():
        _worker_on = false
        _worker.wait_to_finish()


func _start_worker() -> void:
    _worker_on = true
    _worker = Thread.new()
    _worker.start(_worker_loop)


func _worker_loop() -> void:
    while _worker_on:
        var req: Dictionary = {}
        _req_mutex.lock()
        if not _req_queue.is_empty():
            req = _req_queue.pop_front()
        _req_mutex.unlock()
        if req.is_empty():
            OS.delay_msec(1)
            continue
        var res := _compute_chunk_arrays(req)
        _resp_mutex.lock()
        _resp_queue.append(res)
        _resp_mutex.unlock()


func _build_chunks() -> void:
    _chunk_meshes.clear()
    _chunk_bodies.clear()
    _chunk_dirty.clear()
    _chunk_indices.clear()
    _chunk_mats.clear()
    for cz in chunks_z:
        for cx in chunks_x:
            var idx := cz * chunks_x + cx
            # Phase 1.9: nodes are created lazily on first load — a 1 km map
            # is 15,625 chunks and instantiating them all up front costs FPS
            # even while unloaded. Bookkeeping only here.
            _chunk_meshes.append(null)
            _chunk_bodies.append(null)
            _chunk_mats.append(null)
            _chunk_dirty.append(false)
            _chunk_loaded.append(false)
            _chunk_modified.append(false)
            _chunk_indices[idx] = _make_chunk_indices()


## Phase 1.9 — instantiate a chunk's mesh + collision nodes on first load.
func _ensure_chunk_nodes(idx: int) -> void:
    if _chunk_meshes[idx] != null:
        return
    var mi := MeshInstance3D.new()
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var mat := StandardMaterial3D.new()
    mat.albedo_color = DRY_COLOR.lerp(MUD_COLOR, wetness) \
            .lerp(FROST_COLOR, frost * 0.5)
    mat.roughness = 1.0
    # Double-sided: a winding-order slip would otherwise make patches of
    # the ground invisible (the classic "see-through terrain" bug).
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    mat.vertex_color_use_as_albedo = true
    if ground_texture != null:
        mat.albedo_texture = ground_texture   # fine world-space detail
    mi.material_override = mat
    add_child(mi)
    _chunk_meshes[idx] = mi
    _chunk_mats[idx] = mat

    var body := StaticBody3D.new()
    body.collision_layer = 1
    body.collision_mask = 1
    var cs := CollisionShape3D.new()
    body.add_child(cs)
    add_child(body)
    _chunk_bodies[idx] = body


## Phase 1.9 — free a chunk's nodes on unload.
func _free_chunk_nodes(idx: int) -> void:
    var mi: MeshInstance3D = _chunk_meshes[idx]
    var body: StaticBody3D = _chunk_bodies[idx]
    if mi != null and is_instance_valid(mi):
        if mi.mesh != null:
            _loaded_count -= 1
        mi.queue_free()
    if body != null and is_instance_valid(body):
        body.queue_free()
    _chunk_meshes[idx] = null
    _chunk_bodies[idx] = null
    _chunk_mats[idx] = null


## Phase 1.4 — build every chunk inside the load radius synchronously at
## startup (the home area must be solid on frame one); the rest streams in.
func _init_streaming() -> void:
    var side := float(chunk_size) * cell_size
    var focus := Vector2(streaming_center.x, streaming_center.z)
    for cz in chunks_z:
        for cx in chunks_x:
            var c := Vector2((float(cx) + 0.5) * side, (float(cz) + 0.5) * side)
            if c.distance_to(focus) <= load_radius:
                _load_chunk(cx, cz, true)


## Phase 1.4/1.9 — per frame: chunks within load_radius get full mesh +
## collision; everything else is unloaded (the far mesh shows under it).
## Builds are capped at stream_budget_per_frame. The scan pre-checks with
## integer bounds so a 15,625-chunk grid costs ~1 ms per frame, not 20.
func _update_streaming() -> void:
    var side := float(chunk_size) * cell_size
    var centers: Array[Vector2] = [Vector2(streaming_center.x, streaming_center.z)]
    if is_finite(streaming_center_b.x):
        centers.append(Vector2(streaming_center_b.x, streaming_center_b.z))
    var budget := maxi(1, stream_budget_per_frame)
    var load2 := load_radius * load_radius
    # integer bounds over the UNION of the focus boxes: chunks outside this
    # box cannot be inside load_radius of any center
    var lx := centers[0].x
    var hx := lx
    var lz := centers[0].y
    var hz := lz
    for c in centers:
        lx = minf(lx, c.x)
        hx = maxf(hx, c.x)
        lz = minf(lz, c.y)
        hz = maxf(hz, c.y)
    var bx0 := int(floor((lx - load_radius - side) / side))
    var bx1 := int(ceil((hx + load_radius + side) / side))
    var bz0 := int(floor((lz - load_radius - side) / side))
    var bz1 := int(ceil((hz + load_radius + side) / side))
    for cz in range(maxi(0, bz0), mini(chunks_z - 1, bz1) + 1):
        for cx in range(maxi(0, bx0), mini(chunks_x - 1, bx1) + 1):
            var idx := cz * chunks_x + cx
            var px := (float(cx) + 0.5) * side
            var pz := (float(cz) + 0.5) * side
            var inside := false
            for c in centers:
                var dx := px - c.x
                var dz := pz - c.y
                if dx * dx + dz * dz <= load2:
                    inside = true
                    break
            if inside:
                if not _chunk_loaded[idx] and budget > 0:
                    budget -= 1
                    _load_chunk(cx, cz)
            elif _chunk_loaded[idx]:
                _unload_chunk(idx)


## Phase 1.6/1.9 — one low-detail ground mesh for the whole map: coarse
## quads sampled from the data, no collision, sunk 5 cm so full-detail
## chunks always draw on top of it. Rebuilt after a save restore.
## Phase 5.2 — graphics quality rebuilds the distant mesh at a new stride.
func rebuild_far() -> void:
    _build_far_mesh()


func _build_far_mesh() -> void:
    if _far_mi != null and is_instance_valid(_far_mi):
        _far_mi.queue_free()
    _far_mi = null
    var stride := maxi(1, grid_size / far_mesh_divisions)
    var nv := int(grid_size / stride) + 2
    var verts := PackedVector3Array()
    verts.resize(nv * nv)
    var norms := PackedVector3Array()
    norms.resize(nv * nv)
    var cols := PackedColorArray()
    cols.resize(nv * nv)
    var uvs := PackedVector2Array()
    uvs.resize(nv * nv)
    for vz in nv:
        for vx in nv:
            var gx := clampi(vx * stride, 0, grid_size - 1)
            var gz := clampi(vz * stride, 0, grid_size - 1)
            var h := data.vertex_height(gx, gz) - 0.05
            verts[vz * nv + vx] = Vector3(float(gx) * cell_size, h, float(gz) * cell_size)
            var hx := data.vertex_height(mini(gx + stride, grid_size), gz) \
                    - data.vertex_height(maxi(gx - stride, 0), gz)
            var hz := data.vertex_height(gx, mini(gz + stride, grid_size)) \
                    - data.vertex_height(gx, maxi(gz - stride, 0))
            norms[vz * nv + vx] = Vector3(-hx / (2.0 * stride * cell_size), 1.0,
                    -hz / (2.0 * stride * cell_size)).normalized()
            cols[vz * nv + vx] = _terrain_tint(float(gx) * cell_size, float(gz) * cell_size, h)
            uvs[vz * nv + vx] = Vector2(float(gx) * cell_size * 0.25, float(gz) * cell_size * 0.25)
    var idx_arr := PackedInt32Array()
    idx_arr.resize((nv - 1) * (nv - 1) * 6)
    var p := 0
    for z in nv - 1:
        for x in nv - 1:
            var a := z * nv + x
            var b := a + 1
            var c := a + nv
            var d := c + 1
            idx_arr[p] = a
            idx_arr[p + 1] = c
            idx_arr[p + 2] = b
            idx_arr[p + 3] = b
            idx_arr[p + 4] = c
            idx_arr[p + 5] = d
            p += 6
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = verts
    arrays[Mesh.ARRAY_NORMAL] = norms
    arrays[Mesh.ARRAY_COLOR] = cols
    arrays[Mesh.ARRAY_TEX_UV] = uvs
    arrays[Mesh.ARRAY_INDEX] = idx_arr
    var am := ArrayMesh.new()
    am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var mat := StandardMaterial3D.new()
    mat.albedo_color = DRY_COLOR.lerp(MUD_COLOR, wetness) \
            .lerp(FROST_COLOR, frost * 0.5)
    mat.roughness = 1.0
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    mat.vertex_color_use_as_albedo = true
    if ground_texture != null:
        mat.albedo_texture = ground_texture
    var mi := MeshInstance3D.new()
    mi.mesh = am
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)
    _far_mi = mi


func _load_chunk(cx: int, cz: int, sync := false) -> void:
    var idx := cz * chunks_x + cx
    if _chunk_loaded[idx]:
        return
    _ensure_chunk_nodes(idx)
    _chunk_loaded[idx] = true
    _chunk_dirty[idx] = true
    _rebuild_chunk(cx, cz, sync)


func _unload_chunk(idx: int) -> void:
    _chunk_loaded[idx] = false
    _free_chunk_nodes(idx)


## Static triangle indices for one chunk (never changes).
func _make_chunk_indices() -> PackedInt32Array:
    var q := chunk_size
    var n := q + 1
    var idx_arr := PackedInt32Array()
    idx_arr.resize(q * q * 6)
    var p := 0
    for z in q:
        for x in q:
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
    _update_streaming()
    _drain_responses()
    if _deform_queue.is_empty():
        return
    var budget := maxi(1, max_rebuilds_per_frame)
    while not _deform_queue.is_empty() and budget > 0:
        var entry: Array = _deform_queue.pop_front()
        _rebuild_chunk(entry[0], entry[1])
        budget -= 1


## Lower terrain in a circular falloff around a world-space point. Deform is
## pure data (terrain_data.gd); this wrapper marks the affected chunks dirty
## when the QUANTIZED height actually changed (thin ruts don't rebuild).
func deform(world_pos: Vector3, radius: float, depth: float) -> bool:
    deform_count += 1
    var changed := data.deform(world_pos, radius, depth)
    var cx := int(floor(world_pos.x / cell_size))
    var cz := int(floor(world_pos.z / cell_size))
    var r_cells := int(ceil(radius / cell_size))
    # Phase 1.8: raw heights move on every deform call (even sub-quantized),
    # so mark the chunks modified for saving regardless of `changed`.
    _mark_modified_around(cx, cz, r_cells)
    if changed:
        _mark_dirty_around(cx, cz, r_cells)
    return changed


## Deform along a segment (wheel ruts).
func rut(from: Vector3, to: Vector3, radius: float, depth: float) -> void:
    data.rut(from, to, radius, depth)


## Wear the grass down to bare dirt; re-queue chunks when a cell crosses a
## 0.2 visual step so a slow trample path recolours progressively.
func trample(world_pos: Vector3, radius: float, amount: float) -> void:
    var changed := data.trample(world_pos, radius, amount)
    var cx := int(floor(world_pos.x / cell_size))
    var cz := int(floor(world_pos.z / cell_size))
    var r_cells := int(ceil(radius / cell_size))
    _mark_modified_around(cx, cz, r_cells)
    if changed:
        _mark_dirty_around(cx, cz, r_cells)


## Rain softens the ground (M1.6): ruts sink deeper (applied in deform()),
## traction drops (read by the tractor), and the ground turns a darker, wetter
## brown. Call with 0..1.
var frost := 0.0


func set_wetness(w: float) -> void:
    data.set_wetness(w)
    _retint_chunks()


func _retint_chunks() -> void:
    var tint := DRY_COLOR.lerp(MUD_COLOR, wetness)
    for mat in _chunk_mats:
        if mat != null:
            mat.albedo_color = tint


func height_at(world_x: float, world_z: float) -> float:
    return data.height_at(world_x, world_z)


func trample_at_world(world_x: float, world_z: float) -> float:
    return data.trample_at_world(world_x, world_z)


## Phase 6.2 — 1 on a road corridor, 0 off it: the road keeps its firm
## surface while the countryside turns to mud in the wet.
func road_at(world_x: float, world_z: float) -> float:
    if terrain_shape != "bigmap":
        return 0.0
    return MapData.road_weight(world_x, world_z)


## The tint a ground vertex gets: base colour, trample wear, then the road.
func tint_at(world_x: float, world_z: float, h: float) -> Color:
    return _terrain_tint(world_x, world_z, h)


## Phase 6.1 — unquantized height: tests that measure gradients need the
## smooth field, not the half-metre quantized one the mesh draws from.
func raw_at(world_x: float, world_z: float) -> float:
    var x := clampi(int(floor(world_x / cell_size)), 0, grid_size - 1)
    var z := clampi(int(floor(world_z / cell_size)), 0, grid_size - 1)
    data.ensure_cell(x, z)
    return data.raw_heights[z * data.grid_size + x]


## Forwarded to the data object (vehicle_test.gd reads the trample mask).
func _trample_at_world(x: float, z: float) -> float:
    return data.trample_at_world(x, z)


## Number of chunks whose mesh has been built (F3 overlay).
func loaded_chunks() -> int:
    return _loaded_count


func world_size() -> float:
    return data.world_size()


## M1.4 save/load: adopt restored height arrays and rebuild every chunk.
## (Public so game.gd can restore without reaching into private rebuilds.)
func restore_saved_heights(h: PackedFloat32Array, raw: PackedFloat32Array) -> void:
    data.restore_saved_heights(h, raw)
    _rebuild_all()


func _mark_dirty_around(cx: int, cz: int, r_cells: int) -> void:
    var x0 := clampi((cx - r_cells) / chunk_size, 0, chunks_x - 1)
    var x1 := clampi((cx + r_cells) / chunk_size, 0, chunks_x - 1)
    var z0 := clampi((cz - r_cells) / chunk_size, 0, chunks_z - 1)
    var z1 := clampi((cz + r_cells) / chunk_size, 0, chunks_z - 1)
    for z in range(z0, z1 + 1):
        for x in range(x0, x1 + 1):
            _queue_chunk(x, z)


## Phase 1.8 — record which chunks the player has touched (deform/trample),
## so saves can carry only those instead of the whole heightfield.
func _mark_modified_around(cx: int, cz: int, r_cells: int) -> void:
    var x0 := clampi((cx - r_cells) / chunk_size, 0, chunks_x - 1)
    var x1 := clampi((cx + r_cells) / chunk_size, 0, chunks_x - 1)
    var z0 := clampi((cz - r_cells) / chunk_size, 0, chunks_z - 1)
    var z1 := clampi((cz + r_cells) / chunk_size, 0, chunks_z - 1)
    for z in range(z0, z1 + 1):
        for x in range(x0, x1 + 1):
            _chunk_modified[z * chunks_x + x] = true


## Phase 1.8 — per-chunk snapshots (chunk_size+1)² of quantized heights,
## raw accumulation buffer and trample mask for every modified chunk.
func changed_chunks() -> Dictionary:
    var out: Dictionary = {}
    var cs := chunk_size
    var n := cs + 1
    for cz in chunks_z:
        for cx in chunks_x:
            var idx := cz * chunks_x + cx
            if not _chunk_modified[idx]:
                continue
            var x0 := cx * chunk_size
            var z0 := cz * chunk_size
            var h := []
            var raw := []
            var tr := []
            h.resize(n * n)
            raw.resize(n * n)
            tr.resize(n * n)
            for vz in n:
                for vx in n:
                    var gxc := clampi(x0 + vx, 0, data.grid_size - 1)
                    var gzc := clampi(z0 + vz, 0, data.grid_size - 1)
                    var gidx := gzc * data.grid_size + gxc
                    var p := vz * n + vx
                    h[p] = data.heights[gidx]
                    raw[p] = data.raw_heights[gidx]
                    tr[p] = data.trampled[gidx]
            out["%d,%d" % [cx, cz]] = {"h": h, "raw": raw, "tr": tr}
    return out


## Phase 1.8 — apply a changed-chunks save on top of the generated terrain
## and rebuild the loaded chunks so meshes and collision match.
func restore_chunks(d: Dictionary) -> void:
    var cs := chunk_size
    var n := cs + 1
    # Roll back chunks modified this session but absent from the save, so the
    # terrain matches the save point exactly (chunk-only save, full rollback).
    for idx in _chunk_modified.size():
        if not _chunk_modified[idx]:
            continue
        var rcx := idx % chunks_x
        var rcz := int(idx / chunks_x)
        if d.has("%d,%d" % [rcx, rcz]):
            continue
        _reset_chunk_cells(rcx, rcz)
        _chunk_modified[idx] = false
    for key in d:
        var parts: Array = str(key).split(",")
        if parts.size() != 2:
            continue
        var cx := int(parts[0])
        var cz := int(parts[1])
        if cx < 0 or cz < 0 or cx >= chunks_x or cz >= chunks_z:
            continue
        var sd: Dictionary = d[key]
        var x0 := cx * chunk_size
        var z0 := cz * chunk_size
        var h: Array = sd.get("h", [])
        var raw: Array = sd.get("raw", [])
        var tr: Array = sd.get("tr", [])
        if h.size() != n * n:
            continue
        for vz in n:
            for vx in n:
                var gxc := clampi(x0 + vx, 0, data.grid_size - 1)
                var gzc := clampi(z0 + vz, 0, data.grid_size - 1)
                var gidx := gzc * data.grid_size + gxc
                var p := vz * n + vx
                data.heights[gidx] = float(h[p])
                if raw.size() == n * n:
                    data.raw_heights[gidx] = float(raw[p])
                if tr.size() == n * n:
                    data.trampled[gidx] = float(tr[p])
    for z in chunks_z:
        for x in chunks_x:
            var idx := z * chunks_x + x
            _chunk_dirty[idx] = true
            if _chunk_loaded[idx]:
                _rebuild_chunk(x, z, true)
    _build_far_mesh()   # restored ruts/trample may show on the far mesh


## Phase 1.8 — regenerate one chunk's cells to pristine (save rollback).
func _reset_chunk_cells(cx: int, cz: int) -> void:
    var x0 := cx * chunk_size
    var z0 := cz * chunk_size
    var n := chunk_size + 1
    for vz in n:
        for vx in n:
            var gx := clampi(x0 + vx, 0, data.grid_size - 1)
            var gz := clampi(z0 + vz, 0, data.grid_size - 1)
            var gidx := gz * data.grid_size + gx
            data.reset_cell(gx, gz)
            data.trampled[gidx] = 0.0


func _queue_chunk(x: int, z: int) -> void:
    var idx := z * chunks_x + x
    if _chunk_dirty[idx]:
        return
    _chunk_dirty[idx] = true
    _deform_queue.append([x, z])


func _rebuild_all() -> void:
    for z in chunks_z:
        for x in chunks_x:
            var idx := z * chunks_x + x
            _chunk_dirty[idx] = true
            if _chunk_loaded[idx]:
                _rebuild_chunk(x, z, true)


func _rebuild_chunk(cx: int, cz: int, sync := false) -> void:
    var idx := cz * chunks_x + cx
    if not _chunk_dirty[idx]:
        return
    if not _chunk_loaded[idx]:
        return   # unloaded: stays dirty, gets built when it streams in
    _chunk_dirty[idx] = false
    var req := _make_chunk_request(cx, cz)
    if sync or _worker == null or not _worker.is_started():
        _apply_chunk_result(_compute_chunk_arrays(req))
    else:
        # Phase 1.5: hand the build to the worker thread; the main thread
        # only applies finished results (_drain_responses) and keeps the
        # scene tree untouched off-thread.
        _req_mutex.lock()
        _req_queue.append(req)
        _req_mutex.unlock()


## Phase 1.5 — snapshot the chunk's height/trample neighbourhood (cells
## x0-1 .. x0+n, clamped) so the worker never touches live data.
func _make_chunk_request(cx: int, cz: int) -> Dictionary:
    var x0 := cx * chunk_size
    var z0 := cz * chunk_size
    var n := chunk_size + 1
    var w := n + 2
    var hs := PackedFloat32Array()
    hs.resize(w * w)
    var tr := PackedFloat32Array()
    tr.resize(w * w)
    # Phase 1.9: lazy bigmap — make sure the square exists before snapshotting
    data.ensure_square(x0 - 1, z0 - 1, w)
    for vz in w:
        for vx in w:
            var gxc := clampi(x0 - 1 + vx, 0, data.grid_size - 1)
            var gzc := clampi(z0 - 1 + vz, 0, data.grid_size - 1)
            var gidx := gzc * data.grid_size + gxc
            hs[vz * w + vx] = data.heights[gidx]
            tr[vz * w + vx] = data.trampled[gidx]
    return {"cx": cx, "cz": cz, "x0": x0, "z0": z0, "n": n, "cs": chunk_size,
            "cell": cell_size, "w": w, "hs": hs, "tr": tr,
            "idx": _chunk_indices[cz * chunks_x + cx]}


## Phase 1.5 — pure chunk computation (no scene tree, no live data reads):
## vertices, normals, tint, UVs and collision faces from the request's
## snapshot. Runs on the worker thread; the sync path (startup, restore)
## calls the same function on the main thread, so both paths agree exactly.
func _compute_chunk_arrays(req: Dictionary) -> Dictionary:
    var t0 := Time.get_ticks_usec()
    var x0: int = req["x0"]
    var z0: int = req["z0"]
    var n: int = req["n"]
    var cs: int = req["cs"]
    var cell: float = req["cell"]
    var w: int = req["w"]
    var hs: PackedFloat32Array = req["hs"]
    var tr: PackedFloat32Array = req["tr"]

    # --- vertices + normals + tint + UVs (global heights, so seams match) ---
    var nv := n
    var verts := PackedVector3Array()
    verts.resize(nv * nv)
    var norms := PackedVector3Array()
    norms.resize(nv * nv)
    var cols := PackedColorArray()
    cols.resize(nv * nv)
    var uvs := PackedVector2Array()
    uvs.resize(nv * nv)
    for vz in nv:
        for vx in nv:
            var gx := x0 + vx
            var gz := z0 + vz
            var h := _sq_vertex(hs, w, x0, z0, gx, gz)
            verts[vz * nv + vx] = Vector3(float(gx) * cell, h, float(gz) * cell)
            var hx := _sq_vertex(hs, w, x0, z0, gx + 1, gz) - _sq_vertex(hs, w, x0, z0, gx - 1, gz)
            var hz := _sq_vertex(hs, w, x0, z0, gx, gz + 1) - _sq_vertex(hs, w, x0, z0, gx, gz - 1)
            norms[vz * nv + vx] = Vector3(-hx / (2.0 * cell), 1.0, -hz / (2.0 * cell)).normalized()
            cols[vz * nv + vx] = _terrain_tint_core(float(gx) * cell, float(gz) * cell, h,
                    _sq_cell(tr, w, x0, z0, gx, gz))
            # world-space planar UVs so the ground detail texture tiles seamlessly
            uvs[vz * nv + vx] = Vector2(float(gx) * cell * 0.25, float(gz) * cell * 0.25)

    # --- collision faces (same cells, trimesh) ---
    # Phase 1.7: corners use the SAME averaged vertex heights as the mesh,
    # so collision matches the visible ground (no invisible steps or gaps).
    var faces := PackedVector3Array()
    faces.resize(cs * cs * 6)
    var p := 0
    for z in cs:
        for x in cs:
            var gx := x0 + x
            var gz := z0 + z
            var p00 := Vector3(float(gx) * cell, _sq_vertex(hs, w, x0, z0, gx, gz), float(gz) * cell)
            var p10 := Vector3(float(gx + 1) * cell, _sq_vertex(hs, w, x0, z0, gx + 1, gz), float(gz) * cell)
            var p01 := Vector3(float(gx) * cell, _sq_vertex(hs, w, x0, z0, gx, gz + 1), float(gz + 1) * cell)
            var p11 := Vector3(float(gx + 1) * cell, _sq_vertex(hs, w, x0, z0, gx + 1, gz + 1), float(gz + 1) * cell)
            faces[p] = p00
            faces[p + 1] = p01
            faces[p + 2] = p10
            faces[p + 3] = p10
            faces[p + 4] = p01
            faces[p + 5] = p11
            p += 6

    return {"cx": req["cx"], "cz": req["cz"], "verts": verts, "norms": norms,
            "cols": cols, "uvs": uvs, "idx": req["idx"], "faces": faces,
            "us": Time.get_ticks_usec() - t0}


## Main thread only: turn a finished result into mesh + collision, and count it.
func _apply_chunk_result(res: Dictionary) -> void:
    var idx: int = res["cz"] * chunks_x + res["cx"]
    var mi: MeshInstance3D = _chunk_meshes[idx]
    var body: StaticBody3D = _chunk_bodies[idx]
    if mi == null or not is_instance_valid(mi) \
            or body == null or not is_instance_valid(body):
        return   # chunk unloaded while in flight: drop the stale result
    if not _chunk_loaded[idx]:
        return
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = res["verts"]
    arrays[Mesh.ARRAY_NORMAL] = res["norms"]
    arrays[Mesh.ARRAY_COLOR] = res["cols"]
    arrays[Mesh.ARRAY_TEX_UV] = res["uvs"]
    arrays[Mesh.ARRAY_INDEX] = res["idx"]
    var am := ArrayMesh.new()
    am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    if mi.mesh == null:
        _loaded_count += 1
    mi.mesh = am
    var shape := ConcavePolygonShape3D.new()
    shape.set_faces(res["faces"])
    # CRITICAL: concave shapes are single-sided by default; accept both sides.
    shape.set_backface_collision_enabled(true)
    (body.get_child(0) as CollisionShape3D).shape = shape

    var dt: int = res["us"]
    rebuild_count += 1
    rebuild_time_total_us += dt
    last_rebuild_us = dt
    if dt > rebuild_time_max_us:
        rebuild_time_max_us = dt
    mesh_rebuilt.emit(dt, deform_count)


## Main thread: apply up to max_rebuilds_per_frame finished worker results.
func _drain_responses() -> void:
    var budget := maxi(1, max_rebuilds_per_frame)
    while budget > 0:
        var res: Variant = null
        _resp_mutex.lock()
        if not _resp_queue.is_empty():
            res = _resp_queue.pop_front()
        _resp_mutex.unlock()
        if res == null:
            return
        _apply_chunk_result(res)
        budget -= 1


## Cell height from a request snapshot (indices clamped inside the snapshot,
## matching data.cell_height's grid clamping at map edges).
func _sq_cell(hs: PackedFloat32Array, w: int, x0: int, z0: int, gx: int, gz: int) -> float:
    var vx := clampi(gx - (x0 - 1), 0, w - 1)
    var vz := clampi(gz - (z0 - 1), 0, w - 1)
    return hs[vz * w + vx]


## Averaged vertex height from a snapshot (matches data.vertex_height).
func _sq_vertex(hs: PackedFloat32Array, w: int, x0: int, z0: int, gx: int, gz: int) -> float:
    var h := (_sq_cell(hs, w, x0, z0, gx - 1, gz - 1) + _sq_cell(hs, w, x0, z0, gx, gz - 1)
            + _sq_cell(hs, w, x0, z0, gx - 1, gz) + _sq_cell(hs, w, x0, z0, gx, gz))
    return h * 0.25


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
            verts.append(Vector3(px, data.vertex_height(gx, gz), pz))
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
    return _terrain_tint_core(x, z, h, data.trample_at_world(x, z))


## Pure tint computation — the worker thread calls this with the trample
## value from its snapshot copy, so it never reads live data off-thread.
func _terrain_tint_core(x: float, z: float, h: float, tr: float) -> Color:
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
    # Phase 6.2 — firm gravel corridors read as road, not meadow
    var rw := MapData.road_weight(x, z)
    if rw > 0.0:
        c = c.lerp(ROAD_COLOR, rw * 0.85)
    # trampled ground: grass worn to bare trodden earth under wheels/feet
    if tr > 0.0:
        c = c.lerp(TRAMPLE_COLOR, clampf(tr * 1.15, 0.0, 0.9))
    var grain := sin(x * 6.7 + z * 3.1) * 0.03 + n3 * 0.02   # fine grain
    return Color(clampf(c.r + grain, 0, 1), clampf(c.g + grain, 0, 1),
            clampf(c.b + grain, 0, 1), 1.0)
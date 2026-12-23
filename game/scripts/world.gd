class_name TimberWorld
extends Node
## Phase 1.1 — world construction, split out of game.gd (no behavior change).
## Terrain, sky, walls, trees, player, camera, tractor, trailer, mill, shack,
## forest scatter and the distant backdrop. Every node is parented to the
## game node exactly as it was before the split.

const Tex := preload("res://scripts/textures.gd")

## Deterministic stand positions (world meters, 32x32 hill) — same ground the
## M0 benchmark proved out, plus one more so the slice has a few extra trees.
const TREE_SPOTS := [
    Vector2(8, 6), Vector2(23, 4), Vector2(4, 22),
    Vector2(16, 25), Vector2(26, 14), Vector2(12, 17),
]
const TREE_SEGS := [7, 8, 6, 7, 6, 7]
const TREE_MASS := [60.0, 75.0, 45.0, 60.0, 45.0, 60.0]
## Phase 2.2 — proximity swap: a scenery tree within SWAP_RADIUS of the
## player becomes a cuttable FellingTree stand-in; an untouched one that
## moves beyond RESTORE_RADIUS goes back to being scenery. Cut or felled
## trees stay in the world (stumps/logs are later steps, 2.6/2.8).
const SWAP_RADIUS := 5.0
const RESTORE_RADIUS := 7.5
var forest_mms: Array = []            ## MultiMeshInstance3D trio trunk/lower/upper
var forest_swaps := {}                ## spot index -> FellingTree stand-in
var forest_hidden := {}               ## spot index -> true while its instance is hidden
const PLAIN_Y := -2.4          ## the surrounding plain's height (under island rim)

var game: TimberGame


func build_terrain() -> void:
    game.terrain = VoxelTerrain.new()
    # The big map: 2000 cells @ 0.5 m = 1 km x 1 km (phase 1.9). The home
    # 32 m box stays bit-identical to the M1 hill (tests/landmarks), the rest
    # rolls into hills. Heights generate lazily per cell; chunks grow to 16
    # so the node count stays sane (125 x 125 chunks).
    game.terrain.terrain_shape = "bigmap"
    game.terrain.grid_size = 2000
    game.terrain.chunk_size = 16
    game.terrain.ground_texture = Tex.ground()   # fine world-space ground detail
    # Phase 6.1 — the home area moved to the MAP.md farm: the synchronous
    # startup build must be solid around the new spawn, not the old corner
    game.terrain.streaming_center = Vector3(180, 0, 184)
    game.add_child(game.terrain)


## Sky, sun and atmosphere — bright, warm, saturated (reference-art look):
## golden-hour sun, sky ambient, clear sky gradient, no fog on the 32 m map.
func build_environment() -> void:
    var we := WorldEnvironment.new()
    var env := Environment.new()
    var sm := ProceduralSkyMaterial.new()
    sm.sky_top_color = Color(0.20, 0.44, 0.80)
    sm.sky_horizon_color = Color(0.72, 0.82, 0.90)
    sm.ground_bottom_color = Color(0.45, 0.55, 0.56)
    sm.ground_horizon_color = Color(0.72, 0.82, 0.90)
    var sky := Sky.new()
    sky.sky_material = sm
    env.sky = sky
    env.background_mode = Environment.BG_SKY
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_energy = 0.75
    # no fog: the map is only 32 m across and fog just washed it to haze
    env.fog_enabled = false
    env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
    we.environment = env
    game.add_child(we)
    var sun := DirectionalLight3D.new()
    # warm golden sun from behind-right of the default view: lights the ground
    # the player looks across and casts long readable tree shadows
    sun.rotation_degrees = Vector3(-58.0, 25.0, 0.0)
    sun.light_color = Color(1.0, 0.93, 0.80)
    sun.shadow_enabled = true
    sun.light_energy = 1.2
    game.add_child(sun)
    game.sun = sun   # Phase 7.5: the graphics presets switch its shadows


## Invisible boundary walls (port of the M0 benchmark): walking off the world
## would be a softlock, and the GDD forbids those.
## Phase 6.3 — the MAP.md river, live: a water ribbon following the
## channel, a floating log riding the current down from the log landing,
## and the log jam holding Jam Bend until it is cleared.
var river_water: MeshInstance3D
var float_log: RigidBody3D
var river_jam: Node3D


func build_river_water() -> void:
    # Phase 6.3 — water ribbon: one flat plane per river segment, sitting
    # at the water surface of its ends (the bed steps, so each reach gets
    # its own level; the joints read as small weirs, which is honest)
    var mat := StandardMaterial3D.new()
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.albedo_color = Color(0.15, 0.45, 0.75, 0.55)
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    river_water = MeshInstance3D.new()
    game.add_child(river_water)
    var n := MapData.RIVER.size()
    for i in n - 1:
        var a: Vector3 = MapData.water_point(i)
        var b: Vector3 = MapData.water_point(i + 1)
        var mid := (a + b) * 0.5
        var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
        var plane := PlaneMesh.new()
        plane.size = Vector2(flat.length(), MapData.RIVER_HALF * 2.0)
        var seg := MeshInstance3D.new()
        seg.mesh = plane
        seg.material_override = mat
        river_water.add_child(seg)
        seg.global_position = mid
        seg.rotation.y = atan2(flat.x, flat.z) - PI / 2.0
    # the floating log: rides the current from the first waypoint down
    float_log = RigidBody3D.new()
    float_log.set_script(load("res://scripts/float_log.gd"))
    var path := PackedVector3Array()
    for i in n:
        path.append(MapData.water_point(i))
    float_log.path = path
    game.add_child(float_log)
    float_log.global_position = path[0] + Vector3(0, 0.6, 0)
    var log_mesh := MeshInstance3D.new()
    var cm := CylinderMesh.new()
    cm.height = 4.0
    cm.top_radius = 0.25
    cm.bottom_radius = 0.25
    log_mesh.mesh = cm
    log_mesh.rotation_degrees = Vector3(90.0, 0.0, 0.0)
    var lm := StandardMaterial3D.new()
    lm.albedo_color = Color(0.42, 0.26, 0.12)
    log_mesh.material_override = lm
    float_log.add_child(log_mesh)
    # and the jam: piled across the channel at Jam Bend (610, 670)
    river_jam = Node3D.new()
    river_jam.set_script(load("res://scripts/river_jam.gd"))
    game.add_child(river_jam)
    river_jam.global_position = MapData.water_point(3)


func build_walls() -> void:
    var span := game.terrain.world_size()
    var h := 8.0
    var t := 0.5
    var walls := [
        {"pos": Vector3(span / 2.0, h / 2.0, -t), "size": Vector3(span + 2, h, t)},
        {"pos": Vector3(span / 2.0, h / 2.0, span + t), "size": Vector3(span + 2, h, t)},
        {"pos": Vector3(-t, h / 2.0, span / 2.0), "size": Vector3(t, h, span + 2)},
        {"pos": Vector3(span + t, h / 2.0, span / 2.0), "size": Vector3(t, h, span + 2)},
    ]
    for w in walls:
        var body := StaticBody3D.new()
        body.collision_layer = 1
        body.collision_mask = 1
        var cs := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = w.size
        cs.shape = box
        body.add_child(cs)
        body.position = w.pos
        game.add_child(body)


func spawn_trees() -> void:
    var spots := MapData.tree_spots()
    for i in game.tree_count:
        var t := FellingTree.new()
        t.segment_count = TREE_SEGS[i % TREE_SEGS.size()]
        t.trunk_mass = TREE_MASS[i % TREE_MASS.size()]
        game.add_child(t)  # in-tree BEFORE build() so joint paths resolve
        var pos := Vector3(spots[i % spots.size()].x, 0, spots[i % spots.size()].y)
        pos.y = game.terrain.height_at(pos.x, pos.z)
        var id := TimberForest.id_for_position(Vector2(pos.x, pos.z))
        # Phase 6.1 — species by MAP.md region, hash fallback outside
        var sp := MapData.species_at(pos.x, pos.z)
        if sp == "":
            sp = WoodSpecies.species_for_id(id)
        t.build(pos, Vector3.RIGHT, sp)
        t.tree_id = id
        t.species = sp
        game.trees.append(t)


func spawn_player() -> void:
    game.player = Player.new()
    game.add_child(game.player)
    var spawn := Vector2(180, 184)   # MAP.md farm
    game.player.global_position = Vector3(spawn.x, game.terrain.height_at(spawn.x, spawn.y) + 0.2, spawn.y)


func spawn_camera() -> void:
    game.camera = Camera3D.new()
    game.camera.position = Vector3(0, 1.6, 0)  # eye height, looks -Z (player facing)
    game.camera.far = 4000.0                   # the 256 m map + 1 km backdrop rings
    game.player.add_child(game.camera)


func spawn_tractor_and_trailer() -> void:
    game.tractor = Tractor.new()
    game.add_child(game.tractor)
    game.tractor.terrain = game.terrain   # so wheel grip tracks the weather (M1.6)
    # Parked EAST of the player spawn (16,29). The first attempt (16,28) sat
    # directly on the player's northward walking path toward the trees and
    # 1 m from the spawn, blocking movement (broke the M1.1 walk check).
    var h1 := game.terrain.height_at(186, 184)
    game.tractor.global_position = Vector3(186, h1 + 0.7, 184)
    game.trailer = Trailer.new()
    game.add_child(game.trailer)
    # parked behind the tractor, front hitch point aligned with the tractor's
    var h2 := h1
    game.trailer.global_position = Vector3(186, h2 + 0.7, 186.8)
    # Phase 3.2: hinge hitch — locks distance, roll and pitch, allows the
    # yaw a trailer needs. Axis = node local Z, so the node lies on its back.
    # (game.make_hitch() owns creation so H can re-hook it later.)
    game.make_hitch()


func build_mill() -> void:
    var h := game.terrain.height_at(game.economy.mill_pos.x, game.economy.mill_pos.y)
    game.economy.mill_zone = Area3D.new()
    game.economy.mill_zone.collision_mask = 1  # spots the player (layer 1)
    game.economy.mill_zone.position = Vector3(game.economy.mill_pos.x, h + 1.5, game.economy.mill_pos.y)
    var col := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(7, 4, 7)
    col.shape = box
    game.economy.mill_zone.add_child(col)
    game.add_child(game.economy.mill_zone)
    var mill := MeshInstance3D.new()  # sawmill shed beside the zone
    var mbox := BoxMesh.new()
    mbox.size = Vector3(4, 3, 4)
    mill.mesh = mbox
    mill.position = Vector3(game.economy.mill_pos.x, h + 1.5, game.economy.mill_pos.y + 5.0)
    var mill_mat := StandardMaterial3D.new()
    mill_mat.albedo_color = Color.WHITE   # sawn timber — plank texture carries colour
    mill_mat.roughness = 1.0
    mill_mat.albedo_texture = Tex.planks()
    mill.material_override = mill_mat
    game.add_child(mill)
    var mill_roof := MeshInstance3D.new()
    var prism := PrismMesh.new()
    prism.size = Vector3(4.5, 1.2, 4.5)
    mill_roof.mesh = prism
    mill_roof.position = Vector3(game.economy.mill_pos.x, h + 3.0 + 0.6, game.economy.mill_pos.y + 5.0)
    var roof_mat := StandardMaterial3D.new()
    roof_mat.albedo_color = Color(0.32, 0.24, 0.17)
    roof_mat.roughness = 1.0
    mill_roof.material_override = roof_mat
    game.add_child(mill_roof)


## M1.4 farm shack: the home base / spawn landmark, just behind the player
## start (they face north toward the trees; the shack is "home" to the south).
## Placeholder cabin — wooden box + prism roof — with solid collision.
    # Phase 7.2 — a log pile stacked beside the shed, the way a working
    # mill looks: delivered timber waiting their turn on the blade
    var pile_mat := StandardMaterial3D.new()
    pile_mat.albedo_color = Color(0.45, 0.30, 0.15)
    pile_mat.roughness = 1.0
    for i in 4:
        var lm := MeshInstance3D.new()
        var lc := CylinderMesh.new()
        lc.height = 2.4
        lc.top_radius = 0.22
        lc.bottom_radius = 0.22
        lm.mesh = lc
        lm.material_override = pile_mat
        lm.rotation_degrees = Vector3(90.0, 0.0, 0.0)
        game.add_child(lm)
        lm.global_position = mill.global_position + Vector3(
                3.2 + float(i % 2) * 0.5, 0.28 + float(i / 2) * 0.44, -2.0)


func build_shack() -> void:
    var sx := 180.0   # MAP.md farm, shack just behind the spawn
    var sz := 187.0
    var h := game.terrain.height_at(sx, sz)
    var wood := StandardMaterial3D.new()
    wood.albedo_color = Color.WHITE
    wood.roughness = 1.0
    wood.albedo_texture = Tex.planks()
    var body := MeshInstance3D.new()
    var bmesh := BoxMesh.new()
    bmesh.size = Vector3(3.0, 2.2, 3.0)
    body.mesh = bmesh
    body.material_override = wood
    body.position = Vector3(sx, h + 1.1, sz)
    game.add_child(body)
    var roof := MeshInstance3D.new()
    var rmesh := PrismMesh.new()
    rmesh.size = Vector3(3.4, 1.1, 3.4)
    roof.mesh = rmesh
    var roof_mat := StandardMaterial3D.new()
    roof_mat.albedo_color = Color(0.30, 0.22, 0.16)
    roof_mat.roughness = 1.0
    roof.material_override = roof_mat
    roof.position = Vector3(sx, h + 2.2 + 0.55, sz)
    game.add_child(roof)
    var col_body := StaticBody3D.new()
    col_body.collision_layer = 1
    col_body.collision_mask = 1
    var cs := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(3.0, 2.2, 3.0)
    cs.shape = box
    col_body.add_child(cs)
    col_body.position = Vector3(sx, h + 1.1, sz)
    game.add_child(col_body)


## The visual forest: a deterministic MultiMesh scatter filling the whole
## 256 m map (thousands of trees, three draw nodes total). Placement is
## grid-jittered (O(n), no pairwise spacing check) with a noise-driven density
## so there are natural clearings and thickets. The home landmarks stay clear.
    # Phase 7.2 — chimney: the shack reads as inhabited from the ridge
    var chimney := MeshInstance3D.new()
    var chm := BoxMesh.new()
    chm.size = Vector3(0.5, 1.2, 0.5)
    chimney.mesh = chm
    var chim_mat := StandardMaterial3D.new()
    chim_mat.albedo_color = Color(0.35, 0.33, 0.32)
    chim_mat.roughness = 1.0
    chimney.material_override = chim_mat
    game.add_child(chimney)
    chimney.global_position = Vector3(sx + 1.2, h + 3.6, sz + 0.8)


func spawn_forest() -> void:
    var keeps := [
        {"p": Vector2(180, 184), "r": 11.5},  # player spawn + yard (sunlit)
        {"p": Vector2(180, 187), "r": 5.0},   # shack
        {"p": Vector2(186, 184), "r": 4.0},   # tractor
        {"p": game.economy.mill_pos, "r": 7.0},          # mill yard
        {"p": Vector2(21, 22), "r": 5.0},   # clear-the-track mission
    ]
    # Phase 6.1 — the interactive stands live in the MAP.md woods, not the
    # corner: the scatter keeps them clear too
    for s in MapData.tree_spots():
        keeps.append({"p": s, "r": 4.5})    # the interactive stand
    # Phase 2.1: scatter spots, stable IDs and regions live in TimberForest
    var forest := TimberForest.new()
    forest.generate(game.terrain.world_size(), keeps)
    game.forest = forest
    var spots := forest.spots
    # tall slim pines with a two-tier cone canopy (reference-art silhouette)
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.13
    trunk_mesh.bottom_radius = 0.24
    trunk_mesh.height = 5.0
    var trunk_mat := StandardMaterial3D.new()
    trunk_mat.albedo_color = Color.WHITE
    trunk_mat.roughness = 1.0
    trunk_mat.albedo_texture = Tex.bark()
    var lower_mesh := CylinderMesh.new()
    lower_mesh.top_radius = 0.12
    lower_mesh.bottom_radius = 1.30
    lower_mesh.height = 3.4
    var upper_mesh := CylinderMesh.new()
    upper_mesh.top_radius = 0.02
    upper_mesh.bottom_radius = 0.95
    upper_mesh.height = 3.8
    var leaf_mat := StandardMaterial3D.new()
    leaf_mat.albedo_color = Color(0.11, 0.31, 0.13)
    leaf_mat.roughness = 1.0
    leaf_mat.albedo_texture = Tex.leaves()
    var tm := MultiMesh.new()
    tm.mesh = trunk_mesh
    tm.transform_format = MultiMesh.TRANSFORM_3D
    tm.instance_count = spots.size()
    var trunk_mm := MultiMeshInstance3D.new()
    trunk_mm.multimesh = tm
    trunk_mm.material_override = trunk_mat
    trunk_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    game.add_child(trunk_mm)
    var lmm := MultiMesh.new()
    lmm.mesh = lower_mesh
    lmm.transform_format = MultiMesh.TRANSFORM_3D
    lmm.use_colors = true
    lmm.instance_count = spots.size()
    var lower_mm := MultiMeshInstance3D.new()
    lower_mm.multimesh = lmm
    lower_mm.material_override = leaf_mat
    lower_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    game.add_child(lower_mm)
    var umm := MultiMesh.new()
    umm.mesh = upper_mesh
    umm.transform_format = MultiMesh.TRANSFORM_3D
    umm.use_colors = true
    umm.instance_count = spots.size()
    var upper_mm := MultiMeshInstance3D.new()
    upper_mm.multimesh = umm
    upper_mm.material_override = leaf_mat
    upper_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    game.add_child(upper_mm)
    forest_mms = [trunk_mm, lower_mm, upper_mm]
    for i in spots.size():
        var p: Vector2 = spots[i]
        var s := 0.75 + float(i * 37 % 100) / 100.0 * 0.95   # per-tree scale 0.75..1.7
        var b := Basis(Vector3.UP, float(i * 53 % 360) * TAU / 360.0)
        var y := game.terrain.height_at(p.x, p.y)
        tm.set_instance_transform(i, Transform3D(b, Vector3(p.x, y + 2.5 * s, p.y)))
        lmm.set_instance_transform(i, Transform3D(b, Vector3(p.x, y + 4.4 * s, p.y)))
        umm.set_instance_transform(i, Transform3D(b, Vector3(p.x, y + 6.4 * s, p.y)))
        # per-tree green variation: deep pine base, slight hue/brightness drift
        var v := 0.82 + float(i * 61 % 100) / 100.0 * 0.45    # 0.82..1.27
        var warm := float(i * 17 % 100) / 100.0               # 0..1 hue drift
        var col := Color(0.11 * v * (0.85 + warm * 0.35), 0.31 * v,
                0.13 * v * (1.05 - warm * 0.3))
        # Phase 2.7 — species tints the scatter canopy (birch lighter, oak darker)
        # Phase 6.1 — tint follows the MAP.md region species, hash outside
        var sp := MapData.species_at(p.x, p.y)
        if sp == "":
            sp = WoodSpecies.species_for_id(forest.ids[i])
        var tint: float = {"pine": 1.0, "birch": 1.35, "oak": 0.8}.get(sp, 1.0)
        col = Color(clamp(col.r * tint, 0.0, 1.0), clamp(col.g * tint, 0.0, 1.0),
                clamp(col.b * tint, 0.0, 1.0))
        lmm.set_instance_color(i, col)
        umm.set_instance_color(i, col)


## Phase 2.2 — hide one scatter tree across the three MultiMesh layers.
## (The transform buffer lives in the rendering server and reads back zero
## headless, so forest_hidden mirrors the state for tests.)
func _hide_forest_instance(i: int) -> void:
    for mm in forest_mms:
        (mm as MultiMeshInstance3D).multimesh.set_instance_transform(i,
                Transform3D(Basis(), Vector3(0.0, -500.0, 0.0)))
    forest_hidden[i] = true


## Phase 2.2 — put a scatter tree back: the same deterministic transform
## the spawn loop used (scale/rotation derive from the spot index).
func _show_forest_instance(i: int) -> void:
    if forest_mms.size() < 3:
        return
    var p: Vector2 = game.forest.spots[i]
    var s := 0.75 + float(i * 37 % 100) / 100.0 * 0.95
    var b := Basis(Vector3.UP, float(i * 53 % 360) * TAU / 360.0)
    var y := game.terrain.height_at(p.x, p.y)
    (forest_mms[0] as MultiMeshInstance3D).multimesh.set_instance_transform(i,
            Transform3D(b, Vector3(p.x, y + 2.5 * s, p.y)))
    (forest_mms[1] as MultiMeshInstance3D).multimesh.set_instance_transform(i,
            Transform3D(b, Vector3(p.x, y + 4.4 * s, p.y)))
    (forest_mms[2] as MultiMeshInstance3D).multimesh.set_instance_transform(i,
            Transform3D(b, Vector3(p.x, y + 6.4 * s, p.y)))
    forest_hidden.erase(i)


## Phase 2.2 — per frame: swap nearby scenery trees to cuttable stand-ins;
## untouched ones go back to scenery when the player walks away.
func update_tree_swaps() -> void:
    if game.forest == null or game.player == null or forest_mms.is_empty():
        return
    var pp := game.player.global_position
    var focus := Vector2(pp.x, pp.z)
    for i in game.forest.query_near(focus, SWAP_RADIUS):
        if forest_swaps.has(i):
            continue
        var t := FellingTree.new()
        t.segment_count = 7
        t.trunk_mass = 60.0
        game.add_child(t)   # in-tree BEFORE build() so joint paths resolve
        var p: Vector2 = game.forest.spots[i]
        t.tree_id = game.forest.ids[i]
        # Phase 6.1 — species by MAP.md region where the stand grows
        var sp := MapData.species_at(p.x, p.y)
        t.species = sp if sp != "" else WoodSpecies.species_for_id(t.tree_id)
        t.build(Vector3(p.x, game.terrain.height_at(p.x, p.y), p.y),
                Vector3.RIGHT, t.species)
        game.trees.append(t)
        forest_swaps[i] = t
        _hide_forest_instance(i)
    for i in forest_swaps.keys():
        var t: FellingTree = forest_swaps[i]
        if t.cut or t.fell:
            continue        # a cut tree stays cut even if the player leaves
        if game.forest.spots[i].distance_to(focus) > RESTORE_RADIUS:
            _show_forest_instance(i)
            game.trees.erase(t)
            forest_swaps.erase(i)
            t.queue_free()


## Distant backdrop: an endless surrounding plain (radial grass→haze gradient
## disc) plus three rings of forested mountains on it — near = dark pine,
## far = blue-grey atmospheric perspective. The island sits on the plain like
## a plateau with dirt cliffs, so the horizon reads vast like the reference
## art. Pure decoration — no collision, far outside the boundary walls.
func build_backdrop() -> void:
    build_plain()
    var rng := RandomNumberGenerator.new()
    rng.seed = 777
    var center := Vector2(128, 128)   # map centre — mountains ring the whole 256 m island
    var rings := [
        {"r0": 215.0, "r1": 295.0, "n": 30, "h0": 14.0, "h1": 34.0, "col": Color(0.16, 0.30, 0.19)},
        {"r0": 315.0, "r1": 425.0, "n": 34, "h0": 26.0, "h1": 60.0, "col": Color(0.26, 0.42, 0.44)},
        {"r0": 445.0, "r1": 600.0, "n": 38, "h0": 40.0, "h1": 90.0, "col": Color(0.44, 0.56, 0.62)},
    ]
    for ring in rings:
        var mat := StandardMaterial3D.new()
        mat.albedo_color = ring["col"]
        mat.roughness = 1.0
        var mm := MultiMesh.new()
        var cone := CylinderMesh.new()
        cone.top_radius = 0.03
        cone.bottom_radius = 1.0
        cone.height = 1.0
        mm.mesh = cone
        mm.transform_format = MultiMesh.TRANSFORM_3D
        mm.instance_count = int(ring["n"])
        var mi := MultiMeshInstance3D.new()
        mi.multimesh = mm
        mi.material_override = mat
        mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        game.add_child(mi)
        for i in int(ring["n"]):
            var ang := rng.randf_range(0.0, TAU)
            var rad := rng.randf_range(float(ring["r0"]), float(ring["r1"]))
            var h := rng.randf_range(float(ring["h0"]), float(ring["h1"]))
            var rw := h * rng.randf_range(0.6, 0.95)
            var pos := center + Vector2(cos(ang), sin(ang)) * rad
            # NOTE: scale the BASIS only — Transform3D.scaled() would scale the
            # origin too, launching mountains kilometres away and into the sky
            var b := Basis().scaled(Vector3(rw, h, rw))
            mm.set_instance_transform(i,
                    Transform3D(b, Vector3(pos.x, PLAIN_Y - 0.4 + h * 0.5, pos.y)))


## The endless plain: concentric vertex-coloured rings, grass green at the
## island fading to haze blue at the horizon. One static mesh, ~800 verts.
func build_plain() -> void:
    var segs := 112
    # full disc under the whole island: the plain passes UNDER the 256 m map,
    # which reads as a plateau with dirt cliffs; no moat gap at the rim
    var radii: Array[float] = [0.5, 30.0, 80.0, 140.0, 200.0, 280.0, 380.0, 500.0, 640.0]
    var near_col := Color(0.26, 0.44, 0.14)
    var far_col := Color(0.24, 0.38, 0.42)   # clearly land against the sky
    var center := Vector2(128, 128)
    var verts := PackedVector3Array()
    var norms := PackedVector3Array()
    var cols := PackedColorArray()
    var idx := PackedInt32Array()
    for r in radii.size():
        var rad := radii[r]
        var t := smoothstep(30.0, 420.0, rad)
        var c := near_col.lerp(far_col, t)
        for s in segs:
            var ang := TAU * float(s) / float(segs)
            verts.append(Vector3(center.x + cos(ang) * rad, PLAIN_Y, center.y + sin(ang) * rad))
            norms.append(Vector3.UP)
            cols.append(c)
    for r in radii.size() - 1:
        for s in segs:
            var a := r * segs + s
            var b := r * segs + (s + 1) % segs
            var c2 := (r + 1) * segs + s
            var d := (r + 1) * segs + (s + 1) % segs
            idx.append_array(PackedInt32Array([a, c2, b, b, c2, d]))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = verts
    arrays[Mesh.ARRAY_NORMAL] = norms
    arrays[Mesh.ARRAY_COLOR] = cols
    arrays[Mesh.ARRAY_INDEX] = idx
    var am := ArrayMesh.new()
    am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color.WHITE
    mat.roughness = 1.0
    mat.vertex_color_use_as_albedo = true
    # render double-sided: the ring winding alone can face away from the view
    # and pure backface culling made the whole plain invisible from above
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    var mi := MeshInstance3D.new()
    mi.mesh = am
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    game.add_child(mi)
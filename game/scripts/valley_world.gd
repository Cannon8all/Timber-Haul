extends Node3D
## M2 integration — the unified valley world. Valley terrain with a river
## (water, a floating log and a jam), seasons that drive ground wetness, and
## the economy (progression -> upgrades & jobs board) wired together. Built in
## _ready so it can be dropped into the game or a test as one node.

const WATER_Y := 1.0

var terrain: VoxelTerrain
var water: MeshInstance3D
var seasons: Node
var economy: TimberEconomy
var progression: Node
var upgrades: Node
var jobs: Node
var float_log: RigidBody3D
var jam: Node3D


func _ready() -> void:
    _build_terrain()
    _build_water()
    _build_river()
    _build_seasons()
    _build_economy()


func _build_terrain() -> void:
    terrain = VoxelTerrain.new()
    terrain.grid_size = 96
    terrain.terrain_shape = "valley"
    add_child(terrain)


func _build_water() -> void:
    water = MeshInstance3D.new()
    var plane := PlaneMesh.new()
    plane.size = Vector2(48, 48)
    water.mesh = plane
    var mat := StandardMaterial3D.new()
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.albedo_color = Color(0.15, 0.45, 0.75, 0.55)
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    water.material_override = mat
    water.position = Vector3(24.0, WATER_Y, 24.0)
    add_child(water)


func _build_river() -> void:
    float_log = _make_log(Vector3(10.0, WATER_Y + 1.5, 27.88))
    # Phase 6.3 — the float follows the river path: straight across the
    # little valley, the same code the big map's meandering river uses
    float_log.path = PackedVector3Array([
        Vector3(4.0, WATER_Y, 24.0), Vector3(44.0, WATER_Y, 24.0)])
    jam = Node3D.new()
    jam.set_script(load("res://scripts/river_jam.gd"))
    add_child(jam)
    jam.global_position = Vector3(12.5, WATER_Y, 24.8)


func _build_seasons() -> void:
    seasons = Node.new()
    seasons.set_script(load("res://scripts/seasons.gd"))
    add_child(seasons)
    seasons.bind(terrain)          # seasons drive this world's ground wetness


func _build_economy() -> void:
    # Phase 1.2 — one economy object owns the money in this world; upgrades
    # and the jobs board spend only through it.
    economy = TimberEconomy.new()
    add_child(economy)
    progression = Node.new()
    progression.set_script(load("res://scripts/progression.gd"))
    add_child(progression)
    upgrades = Node.new()
    upgrades.set_script(load("res://scripts/upgrades.gd"))
    add_child(upgrades)
    upgrades.bind_wallet(economy)
    upgrades.bind_progression(progression)
    jobs = Node.new()
    jobs.set_script(load("res://scripts/jobs_board.gd"))
    add_child(jobs)
    jobs.bind_progression(progression)


func _make_log(pos: Vector3) -> RigidBody3D:
    var log := RigidBody3D.new()
    var col := CollisionShape3D.new()
    var shape := CylinderShape3D.new()
    shape.radius = 0.25
    shape.height = 1.2
    col.shape = shape
    log.add_child(col)
    var mesh := MeshInstance3D.new()
    var cm := CylinderMesh.new()
    cm.top_radius = 0.25
    cm.bottom_radius = 0.25
    cm.height = 1.2
    mesh.mesh = cm
    var lmat := StandardMaterial3D.new()
    lmat.albedo_color = Color(0.45, 0.3, 0.15)
    mesh.material_override = lmat
    log.add_child(mesh)
    log.mass = 5.0
    log.set_script(load("res://scripts/float_log.gd"))
    add_child(log)
    log.global_position = pos
    return log
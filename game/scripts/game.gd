extends Node3D
## M1 vertical-slice orchestrator: one hill, a stand of trees, the player.
## (Mill, HUD, tractor, missions and weather layer on in later increments.)

@export var tree_count := 6

var terrain: VoxelTerrain
var trees: Array[FellingTree] = []
var player: Player
var camera: Camera3D

## Deterministic stand positions (world meters, 32x32 hill) — same ground the
## M0 benchmark proved out, plus one more so the slice has a few extra trees.
const TREE_SPOTS := [
    Vector2(8, 6), Vector2(23, 4), Vector2(4, 22),
    Vector2(16, 25), Vector2(26, 14), Vector2(12, 17),
]
const TREE_SEGS := [7, 8, 6, 7, 6, 7]
const TREE_MASS := [60.0, 75.0, 45.0, 60.0, 45.0, 60.0]


func _ready() -> void:
    terrain = VoxelTerrain.new()
    add_child(terrain)
    _build_walls()
    _spawn_trees()
    _spawn_player()
    _spawn_camera()


## Invisible boundary walls (port of the M0 benchmark): walking off the world
## would be a softlock, and the GDD forbids those.
func _build_walls() -> void:
    var span := terrain.world_size()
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
        add_child(body)


func _spawn_trees() -> void:
    for i in tree_count:
        var t := FellingTree.new()
        t.segment_count = TREE_SEGS[i % TREE_SEGS.size()]
        t.trunk_mass = TREE_MASS[i % TREE_MASS.size()]
        add_child(t)  # in-tree BEFORE build() so joint paths resolve
        var pos := Vector3(TREE_SPOTS[i % TREE_SPOTS.size()].x, 0, TREE_SPOTS[i % TREE_SPOTS.size()].y)
        pos.y = terrain.height_at(pos.x, pos.z)
        t.build(pos)
        trees.append(t)


func _spawn_player() -> void:
    player = Player.new()
    add_child(player)
    var spawn := Vector2(16, 29)
    player.global_position = Vector3(spawn.x, terrain.height_at(spawn.x, spawn.y) + 0.2, spawn.y)


func _spawn_camera() -> void:
    camera = Camera3D.new()
    camera.position = Vector3(0, 1.6, 0)  # eye height, looks -Z (player facing)
    player.add_child(camera)
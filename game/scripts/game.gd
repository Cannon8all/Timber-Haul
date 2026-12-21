extends Node3D
## M1 vertical-slice orchestrator: one hill, a stand of trees, the player,
## and the mill sell loop. (Tractor, missions and weather layer on later.)

@export var tree_count := 6

var terrain: VoxelTerrain
var trees: Array[FellingTree] = []
var player: Player
var camera: Camera3D

## Economy
const LOG_VALUE := 25                   ## $ per log delivered to the mill
var money := 0
var logs: Array[LogProp] = []           ## world logs (carried ones stay here too)
var mill_zone: Area3D
var mill_pos := Vector2(27, 27)         ## valley corner, lowest ground
var hud_label: Label
signal money_changed(amount: int)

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
    _build_mill()
    _build_hud()
    for t in trees:
        t.felled.connect(_on_tree_felled)


func _physics_process(_delta: float) -> void:
    # Mill delivery: walk into the zone while carrying and the logs sell.
    if player != null and mill_zone != null \
            and not player.carried_logs.is_empty() \
            and mill_zone.overlaps_body(player):
        _deliver_carried()


## A felled tree yields 2-3 logs scattered along its fall direction.
func _on_tree_felled(tree: FellingTree) -> void:
    var dir := Vector3.ZERO
    if tree.bodies.size() > 0:
        dir = tree.bodies[tree.bodies.size() - 1].global_position - tree.global_position
        dir.y = 0.0
    if dir.length_squared() < 0.01:
        dir = Vector3.FORWARD
    dir = dir.normalized()
    var n := 2 + randi() % 2
    for i in n:
        var log := LogProp.new()
        log.value = LOG_VALUE
        add_child(log)
        var along := 1.5 + float(i) * 1.3
        var lateral := randf_range(-0.7, 0.7)
        var p := tree.global_position + dir * along + Vector3(-dir.z, 0, dir.x) * lateral
        p.y = terrain.height_at(p.x, p.z) + 0.35
        log.global_position = p
        logs.append(log)


func _build_mill() -> void:
    var h := terrain.height_at(mill_pos.x, mill_pos.y)
    mill_zone = Area3D.new()
    mill_zone.collision_mask = 1  # spots the player (layer 1)
    mill_zone.position = Vector3(mill_pos.x, h + 1.5, mill_pos.y)
    var col := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(7, 4, 7)
    col.shape = box
    mill_zone.add_child(col)
    add_child(mill_zone)
    var mill := MeshInstance3D.new()  # placeholder building beside the zone
    var mbox := BoxMesh.new()
    mbox.size = Vector3(4, 3, 4)
    mill.mesh = mbox
    mill.position = Vector3(mill_pos.x, h + 1.5, mill_pos.y + 5.0)
    add_child(mill)


func _deliver_carried() -> void:
    var delivered := player.carried_logs.size()
    if delivered == 0:
        return
    var total := 0
    for log in player.carried_logs:
        if is_instance_valid(log):
            total += log.value
            log.queue_free()  # removes it from the carry point too
    player.carried_logs.clear()
    player.logs_changed.emit(0)
    money += total
    money_changed.emit(money)
    print("[game] delivered %d log(s) for $%d — balance $%d" % [delivered, total, money])


func _build_hud() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)
    hud_label = Label.new()
    hud_label.position = Vector2(12, 10)
    layer.add_child(hud_label)
    money_changed.connect(func(_a: int) -> void: _update_hud())
    player.logs_changed.connect(func(_c: int) -> void: _update_hud())
    _update_hud()


func _update_hud() -> void:
    if hud_label == null:
        return
    hud_label.text = "Money: $%d   Carried: %d/%d   [E] cut  [F] pick up  [Q] drop   Mill: walk in to sell" % [
        money, player.carried_logs.size(), Player.MAX_CARRY]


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
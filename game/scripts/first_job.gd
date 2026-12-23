extends Node
## Phase 5.4 — the first job: six small steps that teach the whole loop
## (find, cut, carry, load, drive, sell) with a beacon and a checklist
## line. Finishing pays a small reward through the wallet.

signal finished(reward: int)

const REWARD := 50
const STEP_TEXT := [
    "1/6  walk to the marked tree",
    "2/6  hold E at the trunk — cut it down",
    "3/6  F — pick the log up",
    "4/6  F at the trailer — load the log",
    "5/6  T — drive, trailer to the mill yard",
    "6/6  roll into the yard — the logs sell",
]

var game: Node
var step := 0
var tree: Node3D
var beacon: MeshInstance3D
var money_at_sale := -1
var done := false
var started := false


func _ready() -> void:
    var mesh := CylinderMesh.new()
    mesh.top_radius = 0.35
    mesh.bottom_radius = 0.35
    mesh.height = 1.4
    beacon = MeshInstance3D.new()
    beacon.mesh = mesh
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(1.0, 0.85, 0.1, 0.55)
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.emission_enabled = true
    mat.emission = Color(1.0, 0.85, 0.1)
    mat.emission_energy_multiplier = 1.4
    beacon.material_override = mat
    add_child(beacon)
    # the tree is picked lazily: _ready runs before spawn_trees fills
    # game.trees, and the HUD later still — the checklist text goes out
    # on the first physics tick instead
    _pick_tree()
    _place_beacon()


func _pick_tree() -> void:
    if tree != null:
        return
    for t in game.trees:
        if not t.fell:
            tree = t
            break


func _physics_process(_delta: float) -> void:
    if done or game.player == null:
        return
    if not started:
        started = true
        if game.hud != null:
            game.hud.set_tutorial(STEP_TEXT[0])
    _pick_tree()
    match step:
        0:
            if tree != null and game.player.global_position.distance_to(tree.global_position) < 4.0:
                _advance(1)
        1:
            if tree != null and tree.fell:
                _advance(2)
        2:
            if game.player.carried_logs.size() > 0:
                _advance(3)
        3:
            if game.trailer != null and game.trailer.loaded_logs.size() > 0:
                money_at_sale = game.economy.money
                _advance(4)
        4:
            # the mill sells on arrival, so don't demand a loaded bed here
            # — the sale empties it in the same frame
            if game.driving and game.economy.trailer_at_mill():
                _advance(5)
        5:
            if game.economy.money > money_at_sale:
                _complete()
    _place_beacon()


func _advance(next: int) -> void:
    step = next
    if game.hud != null:
        game.hud.set_tutorial(STEP_TEXT[next])


func _place_beacon() -> void:
    var target: Vector3 = Vector3.ZERO
    match step:
        0, 1:
            target = tree.global_position + Vector3(0, 6.5, 0) if tree != null else Vector3(0, 6.5, 0)
        2, 3:
            target = game.trailer.global_position + Vector3(0, 2.2, 0)
        _:
            target = Vector3(game.mill_pos.x, 0, game.mill_pos.y) + Vector3(0, 3.0, 0)
    beacon.global_position = target


func _complete() -> void:
    done = true
    beacon.visible = false
    if game.hud != null:
        game.hud.set_tutorial("First job complete!")
        game.hud.toast("First job done: +$%d" % REWARD)
    game.economy.on_mission_completed(REWARD)
    finished.emit(REWARD)

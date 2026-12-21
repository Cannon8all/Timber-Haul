class_name Player
extends CharacterBody3D
## The logger. Walks on deformable terrain and cuts trees with a hand-me-down
## chainsaw. Felling rule (M0/F5): the tree falls in the direction the player
## is facing at the moment the cut completes — always away from the player.

@export var walk_speed: float = 4.0
@export var reach: float = 3.0          ## meters from player center to trunk
@export var cut_seconds: float = 1.6    ## the hand-me-down saw is slow (upgrade path)

## Scripted hooks — used by headless tests and (later) AI/network input.
## move_direction: x = strafe, y = forward (negative = forward, Godot input conv).
## look_yaw: facing in radians (0 = -Z). cutting: hold to saw.
var move_direction := Vector2.ZERO
var look_yaw := 0.0
var cutting := false

var cut_progress := 0.0                 ## 0..1 toward felling the current target
var cut_target: FellingTree = null

signal tree_cut(tree: FellingTree)
signal cut_progress_changed(progress: float)

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)


func _ready() -> void:
    _ensure_actions()
    # capsule collider so the player stands on terrain (layer 1)
    var col := CollisionShape3D.new()
    var cap := CapsuleShape3D.new()
    cap.radius = 0.35
    cap.height = 1.7
    col.shape = cap
    col.position = Vector3(0, 0.85, 0)
    add_child(col)
    collision_mask = 1  # terrain only; standing trees are not obstacles yet


## Horizontal facing direction (what the saw points at, what fells the tree).
func facing() -> Vector3:
    var f := -global_transform.basis.z
    f.y = 0.0
    if f.length_squared() < 0.001:
        return Vector3.FORWARD
    return f.normalized()


func _physics_process(delta: float) -> void:
    if not is_on_floor():
        velocity.y -= _gravity * delta
    var input := move_direction
    if input == Vector2.ZERO:
        input = _keyboard_input()
    var basis := Basis(Vector3.UP, look_yaw)
    var wish := basis * Vector3(input.x, 0.0, input.y)
    if wish.length_squared() > 1.0:
        wish = wish.normalized()
    velocity.x = wish.x * walk_speed
    velocity.z = wish.z * walk_speed
    rotation.y = look_yaw
    move_and_slide()
    _update_cut(delta)


func _update_cut(delta: float) -> void:
    var want := cutting
    if not want and InputMap.has_action("cut"):
        want = Input.is_action_pressed("cut")
    if not want:
        if cut_target != null:
            cut_target = null
            cut_progress = 0.0
            cut_progress_changed.emit(0.0)
        return
    var target := _find_tree_ahead()
    if target == null:
        if cut_target != null:
            cut_target = null
            cut_progress = 0.0
            cut_progress_changed.emit(0.0)
        return
    if cut_target != target:
        cut_target = target
        cut_progress = 0.0
    cut_progress += delta / cut_seconds
    cut_progress_changed.emit(cut_progress)
    if cut_progress >= 1.0:
        cut_progress = 0.0
        var t := cut_target
        cut_target = null
        t.cut_fell(facing())  # THE RULE: falls where the player faces
        tree_cut.emit(t)


func _find_tree_ahead() -> FellingTree:
    var space := get_world_3d().direct_space_state
    var from := global_position + Vector3(0, 1.0, 0)
    var to := from + facing() * reach
    var q := PhysicsRayQueryParameters3D.create(from, to)
    q.collide_with_bodies = true
    q.collide_with_areas = false
    var hit := space.intersect_ray(q)
    if hit.is_empty():
        return null
    var collider: Variant = hit.get("collider")
    if collider is Node and (collider as Node).has_meta("tree"):
        var t: Variant = (collider as Node).get_meta("tree")
        if t is FellingTree and not (t as FellingTree).cut:
            return t
    return null


func _keyboard_input() -> Vector2:
    if not InputMap.has_action("move_forward"):
        return Vector2.ZERO
    return Input.get_vector("move_left", "move_right", "move_forward", "move_back")


func _ensure_actions() -> void:
    if InputMap.has_action("move_forward"):
        return
    var defs := {
        "move_forward": KEY_W, "move_back": KEY_S,
        "move_left": KEY_A, "move_right": KEY_D, "cut": KEY_E,
    }
    for action: String in defs:
        InputMap.add_action(action)
        var ev := InputEventKey.new()
        ev.physical_keycode = defs[action]
        InputMap.action_add_event(action, ev)
class_name Player
extends CharacterBody3D
## The logger. Walks on deformable terrain and cuts trees with a hand-me-down
## chainsaw. Felling rule (M0/F5): the tree falls in the direction the player
## is facing at the moment the cut completes — always away from the player.

@export var walk_speed: float = 4.0
@export var reach: float = 3.0          ## meters from player center to trunk
const BASE_CUT_SECONDS := 1.6    ## the hand-me-down saw is slow (upgrade path)
@export var cut_seconds: float = BASE_CUT_SECONDS

## Scripted hooks — used by headless tests and (later) AI/network input.
## move_direction: x = strafe, y = forward (negative = forward, Godot input conv).
## look_yaw: facing in radians (0 = -Z). cutting: hold to saw.
var move_direction := Vector2.ZERO
var look_yaw := 0.0
var cutting := false

var cut_progress := 0.0                 ## 0..1 toward felling the current target
var cut_target: FellingTree = null
## Phase 2.6 — world point the saw ray last hit (buck aim point).
var cut_hit_pos: Vector3 = Vector3.ZERO

const MAX_CARRY := 3                    ## logs hauled at once (upgrade path later)
var carried_logs: Array = []            ## LogProp nodes currently carried
var carry_point: Node3D = null          ## attachment point in front of the player

signal tree_cut(tree: FellingTree)
## Phase 2.5 — notch stage done: dir is the locked fall direction.
signal notch_cut(tree: FellingTree, dir: Vector3)
signal cut_progress_changed(progress: float)
signal logs_changed(count: int)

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
    collision_mask = 1 | 2  # terrain + trunks (phase 2.4: trees are solid)
    _build_body()
    # log carry point: in front of the player, chest height
    carry_point = Node3D.new()
    carry_point.name = "CarryPoint"
    carry_point.position = Vector3(0, 1.1, -0.9)
    add_child(carry_point)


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
    # Phase 6.1 — teleports and chunk streaming can drop a body below a
    # surface (unloaded chunks, quantized heights vs collider tops): probe
    # for the real surface and snap back onto it instead of staying buried
    # and stuck forever
    if not is_on_floor() and velocity.y <= 0.0:
        var space := get_world_3d().direct_space_state
        var from := global_position + Vector3(0, 2.0, 0)
        var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -8.0, 0))
        q.exclude = [get_rid()]   # never hit our own capsule from above
        var hit := space.intersect_ray(q)
        if not hit.is_empty():
            var top: float = hit["position"].y
            if global_position.y < top - 0.1:
                global_position = Vector3(global_position.x, top + 0.15, global_position.z)
                velocity = Vector3.ZERO
        else:
            # no collider yet (chunks still streaming in): the terrain data
            # knows the surface before the collider does, so a teleport into
            # an unloaded region snaps to the data instead of sinking
            var g := get_parent()
            if g != null and g.get("terrain") != null:
                var gy: float = g.terrain.height_at(global_position.x, global_position.z)
                if global_position.y < gy - 1.0:
                    global_position = Vector3(global_position.x, gy + 0.2, global_position.z)
                    velocity = Vector3.ZERO
    _update_cut(delta)
    # NOTE: F (pickup/load) and Q (drop/unload) are handled in game.gd, which
    # knows about the trailer; the player only exposes try_pickup_log/drop_log.
    # carried logs ride the carry point (frozen bodies don't reliably follow
    # a moved parent, so pin them explicitly every tick)
    for log in carried_logs:
        if is_instance_valid(log):
            log.global_position = carry_point.global_position


func _update_cut(delta: float) -> void:
    if _saw != null:
        _saw.visible = cutting or cut_target != null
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
        if t.fell:
            # Phase 2.6 — buck at the point the saw hit: no random scatter
            t.buck_cut(cut_hit_pos)
            return
        if not t.has_notch:
            # Phase 2.5 — first hold is the notch cut: it locks the direction
            # the tree will fall (a notch does not vanish when you let go).
            t.mark_notch(facing())
            notch_cut.emit(t, t.notch_dir)
            return
        # second hold is the back cut: the tree falls where the notch aimed
        t.cut_fell(t.notch_dir)
        tree_cut.emit(t)


func _find_tree_ahead() -> FellingTree:
    var space := get_world_3d().direct_space_state
    cut_hit_pos = Vector3.ZERO
    # two eye heights: a standing trunk is tall, a felled one lies at knee
    # height — the low ray keeps bucking reachable after the fall
    for eye in [1.0, 0.45]:
        var from := global_position + Vector3(0, eye, 0)
        var to := from + facing() * reach
        var q := PhysicsRayQueryParameters3D.create(from, to)
        q.collide_with_bodies = true
        q.collide_with_areas = false
        var hit := space.intersect_ray(q)
        if hit.is_empty():
            continue
        var collider: Variant = hit.get("collider")
        if collider is Node and (collider as Node).has_meta("tree"):
            var t: Variant = (collider as Node).get_meta("tree")
            if t is FellingTree and (not (t as FellingTree).cut or (t as FellingTree).fell):
                cut_hit_pos = hit.get("position")
                return t
    return null


## Pick up the nearest log in front (within 2.5 m, roughly in the facing
## direction). Returns true if a log was picked up.
func try_pickup_log() -> bool:
    if carried_logs.size() >= MAX_CARRY:
        return false
    var best: LogProp = null
    var best_score := 0.35  # minimum alignment with facing
    for n in get_tree().get_nodes_in_group("logs"):
        var log := n as LogProp
        if log == null or not is_instance_valid(log) or log.carrier != null:
            continue
        var to_log := log.global_position - global_position
        to_log.y = 0.0
        if to_log.length() > 2.5:
            continue
        var score := to_log.normalized().dot(facing())
        if score > best_score:
            best_score = score
            best = log
    if best == null:
        return false
    # remove from wherever it lives (world, a mission, …) then ride the carry point
    var bp := best.get_parent()
    if bp != null:
        bp.remove_child(best)
    carry_point.add_child(best)
    best.transform = Transform3D.IDENTITY
    best.freeze = true
    best.carrier = self
    carried_logs.append(best)
    logs_changed.emit(carried_logs.size())
    return true


## Drop the most recently picked-up log in front of the player.
func drop_log() -> bool:
    if carried_logs.is_empty():
        return false
    var log: LogProp = carried_logs.pop_back()
    var gp := get_parent()
    carry_point.remove_child(log)
    gp.add_child(log)
    var drop_pos := global_position + facing() * 1.5
    log.global_position = Vector3(drop_pos.x, global_position.y + 0.5, drop_pos.z)
    log.freeze = false
    log.carrier = null
    logs_changed.emit(carried_logs.size())
    return true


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
        "pickup_log": KEY_F, "drop_log": KEY_Q,
        "save_game": KEY_F5, "load_game": KEY_F9,
        "winch": KEY_G, "toggle_vehicle": KEY_T,
    }
    for action: String in defs:
        InputMap.add_action(action)
        var ev := InputEventKey.new()
        ev.physical_keycode = defs[action]
        InputMap.action_add_event(action, ev)

## Phase 7.2 — the logger in flat-shaded low-poly: a boxy body, a round
## head, and the saw in the hand that appears while cutting.
var _saw: Node3D


func _build_body() -> void:
    var paint := StandardMaterial3D.new()
    paint.albedo_color = Color(0.35, 0.42, 0.55)   # work jacket
    paint.roughness = 0.9
    var skin := StandardMaterial3D.new()
    skin.albedo_color = Color(0.78, 0.60, 0.45)
    skin.roughness = 0.9
    var torso := MeshInstance3D.new()
    var tb := BoxMesh.new()
    tb.size = Vector3(0.42, 0.55, 0.26)
    torso.mesh = tb
    torso.material_override = paint
    torso.position = Vector3(0, 1.05, 0)
    add_child(torso)
    var head := MeshInstance3D.new()
    var hb := SphereMesh.new()
    hb.radius = 0.16
    hb.height = 0.32
    head.mesh = hb
    head.material_override = skin
    head.position = Vector3(0, 1.50, 0)
    add_child(head)
    # the saw: blade + handle, hidden until the cut starts
    _saw = Node3D.new()
    _saw.position = Vector3(0.34, 1.05, -0.25)
    add_child(_saw)
    var blade_mat := StandardMaterial3D.new()
    blade_mat.albedo_color = Color(0.75, 0.76, 0.78)
    blade_mat.metallic = 0.6
    blade_mat.roughness = 0.4
    var blade := MeshInstance3D.new()
    var bm := BoxMesh.new()
    bm.size = Vector3(0.06, 0.10, 0.85)
    blade.mesh = bm
    blade.material_override = blade_mat
    blade.position = Vector3(0, 0, -0.45)
    _saw.add_child(blade)
    var handle_mat := StandardMaterial3D.new()
    handle_mat.albedo_color = Color(0.72, 0.20, 0.12)
    handle_mat.roughness = 0.8
    var handle := MeshInstance3D.new()
    var hm := BoxMesh.new()
    hm.size = Vector3(0.09, 0.16, 0.22)
    handle.mesh = hm
    handle.material_override = handle_mat
    _saw.add_child(handle)
    _saw.visible = false

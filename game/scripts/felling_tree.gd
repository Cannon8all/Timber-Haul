class_name FellingTree
extends Node3D
const Tex := preload("res://scripts/textures.gd")
## Phase 2.3 — one rigid body per trunk. A frozen dynamic body stands until
## cut (zero physics cost, no solver creep, no joint stacks), then unfreezes
## and takes an impulse at the crown so it tips and lands in fall_dir. The
## old jointed segment chain (M0 spike) is gone: no hinge tuning, no jams.

signal felled(tree: FellingTree)

@export var segment_count: int = 7      ## legacy: trunk height = segments * height
@export var segment_height: float = 1.1
@export var base_radius: float = 0.28
@export var trunk_mass: float = 60.0        ## kg, whole trunk
@export var fall_impulse: float = 220.0     ## N*s applied at the crown (tips a full trunk)

var bodies: Array[RigidBody3D] = []     ## Phase 2.3: exactly one trunk body
var joints: Array = []                  ## unused since 2.3 (kept for API compat)
var cut: bool = false
var fell: bool = false
var tree_id: int = 0                  ## Phase 2.1: stable identity (saves, 2.8)
var cut_elapsed_s: float = -1.0             ## seconds from cut to felled
var fall_dir: Vector3 = Vector3.RIGHT     ## world-space fall direction once cut
var notch_dir: Vector3 = Vector3.ZERO     ## Phase 2.5: direction the notch aims
var has_notch: bool = false               ## Phase 2.5: notch cut made
var species: String = "pine"              ## Phase 2.7: looks + log price
const CANOPY_COLORS := {
    "pine": Color(0.11, 0.32, 0.13),
    "birch": Color(0.33, 0.46, 0.17),
    "oak": Color(0.09, 0.27, 0.10),
}
const TRUNK_TINTS := {
    "pine": Color(1.0, 1.0, 1.0),
    "birch": Color(0.92, 0.86, 0.78),
    "oak": Color(0.72, 0.62, 0.50),
}
var _origin: Vector3
var _fall_dir: Vector3 = Vector3.RIGHT
var _trunk: RigidBody3D
var _trunk_col_node: CollisionShape3D
var _trunk_mesh_node: MeshInstance3D
var _canopy_node: MeshInstance3D
var _trunk_height: float = 7.7
var _pos_at_cut: Vector3 = Vector3.ZERO     ## trunk centre position when cut
var _cut_time_s: float = 0.0
var pre_cut_drift_max: float = 0.0          ## max drift before cut (self-collapse probe)
## Phase 2.6 — bucking: a felled trunk is cut where the player aims.
const STUMP := 0.8                          ## metres left behind as a stump stub
var buck_points := PackedFloat32Array()     ## distances along the trunk, metres


func build(origin: Vector3, fall_dir: Vector3 = Vector3.RIGHT, sp := "pine") -> void:
    species = sp if WoodSpecies.is_valid(sp) else "pine"
    _origin = origin
    _fall_dir = fall_dir.normalized()
    position = origin
    _trunk_height = segment_count * segment_height

    var body := RigidBody3D.new()
    body.collision_layer = 2   # trees don't collide with each other
    body.collision_mask = 1 | 4 | 8  # terrain + logs + trailer (phase 3.4)
    body.mass = trunk_mass
    body.can_sleep = true

    var col := CollisionShape3D.new()
    var cyl := CylinderShape3D.new()
    cyl.height = _trunk_height
    cyl.radius = base_radius
    col.shape = cyl
    body.add_child(col)
    _trunk_col_node = col

    # visible trunk + canopy riding the same body
    var trunk_mat := StandardMaterial3D.new()
    trunk_mat.albedo_color = TRUNK_TINTS[species]
    trunk_mat.roughness = 1.0
    trunk_mat.albedo_texture = Tex.bark()
    var tm := MeshInstance3D.new()
    var tmc := CylinderMesh.new()
    tmc.top_radius = base_radius * 0.55
    tmc.bottom_radius = base_radius
    tmc.height = _trunk_height
    tm.mesh = tmc
    tm.material_override = trunk_mat
    body.add_child(tm)
    _trunk_mesh_node = tm

    var canopy := MeshInstance3D.new()
    var cone := CylinderMesh.new()
    cone.top_radius = 0.04
    cone.bottom_radius = base_radius * 4.2
    cone.height = _trunk_height * 0.34
    canopy.mesh = cone
    var canopy_mat := StandardMaterial3D.new()
    canopy_mat.albedo_color = CANOPY_COLORS[species]
    canopy_mat.roughness = 1.0
    canopy_mat.albedo_texture = Tex.leaves()
    canopy.material_override = canopy_mat
    canopy.position = Vector3(0, _trunk_height * 0.5, 0)
    body.add_child(canopy)
    # Phase 7.2 — three stacked tiers instead of one cone: the silhouette
    # reads as a conifer from across the valley, flat-shaded like the rest
    for tier in 2:
        var tier_cone := CylinderMesh.new()
        tier_cone.top_radius = 0.03
        tier_cone.bottom_radius = base_radius * (2.9 - float(tier) * 0.9)
        tier_cone.height = _trunk_height * 0.26
        var tier_node := MeshInstance3D.new()
        tier_node.mesh = tier_cone
        tier_node.material_override = canopy_mat
        tier_node.position = Vector3(0, _trunk_height * (0.18 + float(tier) * 0.15), 0)
        canopy.add_child(tier_node)
    _canopy_node = canopy

    # base slightly sunk so the stump reads planted, not floating
    body.position = Vector3(0, _trunk_height * 0.5 - 0.15, 0)
    body.set_meta("tree", self)  # raycast hits map back to this tree
    add_child(body)
    bodies.append(body)
    _trunk = body

    # Standing trees are FROZEN dynamic bodies: zero physics cost, no solver
    # creep, and they still collide (frozen bodies behave as static), which
    # is what makes them solid to the player and the tractor (2.4).
    body.freeze = true


## Phase 2.5 — notch cut: a visible wedge of fresh wood on the side the tree
## will fall. Locks the fall direction; the back cut releases the tree in
## notch_dir (player.gd decides the two-stage order).
func mark_notch(dir: Vector3) -> void:
    if has_notch:
        return
    var d := Vector3(dir.x, 0.0, dir.z)
    if d.length_squared() < 0.001:
        d = _fall_dir
    d = d.normalized()
    notch_dir = d
    has_notch = true
    if bodies.is_empty():
        return
    var notch := MeshInstance3D.new()
    var box := BoxMesh.new()
    box.size = Vector3(base_radius * 1.6, 0.5, 0.35)
    notch.mesh = box
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.55, 0.42, 0.26)   # fresh cut wood
    mat.roughness = 1.0
    notch.material_override = mat
    # local +X points along d: Godot Y-rotation maps +X to (cos t, 0, -sin t)
    notch.rotation.y = atan2(-d.z, d.x)
    notch.position = d * base_radius + Vector3(0, 1.1, 0)
    bodies[0].add_child(notch)


## World position at distance s along the (fallen) trunk axis.
func buck_point(s: float) -> Vector3:
    if bodies.is_empty():
        return _origin
    return bodies[0].to_global(Vector3(0, -_trunk_height / 2.0 + s, 0))


## Phase 2.6 — buck the fallen trunk at a player-chosen point: the segment
## from the aim point up to the current top becomes a LogProp; the trunk
## keeps what is left below the cut, so successive buckings at chosen
## points keep yielding logs. Returns null when the remaining segment would
## be too short or the cut would eat into the stump.
func buck_cut(aim: Vector3) -> LogProp:
    if not fell or bodies.is_empty():
        return null
    var b := bodies[0]
    var axis := b.global_basis * Vector3.UP
    var top := _trunk_height
    var s := (aim - b.to_global(Vector3(0, -top / 2.0, 0))).dot(axis)
    s = clamp(s, 0.0, top)
    if s < STUMP or top - s < 0.9:
        return null
    var log := LogProp.new()
    var par: Node = get_parent()
    if par != null and par.get("logs") != null:
        log.value = WoodSpecies.log_value(species)   # Phase 2.7: price by species
        log.species = species                        # Phase 4.1: load sheet
        par.logs.append(log)
        par.add_child(log)
    else:
        add_child(log)
    # set_length after entering the tree: _ready builds the shapes there
    log.set_length(top - s)
    var mid := (s + top) * 0.5
    log.global_position = b.to_global(Vector3(0, -top / 2.0 + mid, 0))
    log.global_transform.basis = Basis.looking_at(-axis, Vector3.UP)
    _shrink_trunk(s)
    buck_points.append(s)
    return log


## Shrink the remaining trunk to [0, s]: collision shape, visual and canopy
## all move to the cut face.
func _shrink_trunk(s: float) -> void:
    var h0 := _trunk_height
    _trunk_height = s
    if _trunk_col_node != null:
        (_trunk_col_node.shape as CylinderShape3D).height = s
        _trunk_col_node.position = Vector3(0, -h0 / 2.0 + s / 2.0, 0)
    if _trunk_mesh_node != null:
        (_trunk_mesh_node.mesh as CylinderMesh).height = s
        _trunk_mesh_node.position = Vector3(0, -h0 / 2.0 + s / 2.0, 0)
    if _canopy_node != null:
        _canopy_node.position = Vector3(0, -h0 / 2.0 + s + 0.1, 0)


## Cut the tree. It falls in `fall_dir` — the direction the cutter is facing
## at the moment of the cut (the player's look direction, or the direction a
## machine is traveling when it cuts). The tree always falls AWAY from the
## cutter.
func cut_fell(fall_dir: Vector3 = Vector3.ZERO) -> void:
    if cut:
        return
    cut = true
    _cut_time_s = float(Time.get_ticks_msec()) / 1000.0
    var d := fall_dir
    if d == Vector3.ZERO:
        d = _fall_dir
    d = Vector3(d.x, 0.0, d.z)
    if d.length_squared() < 0.001:
        d = Vector3.RIGHT
    d = d.normalized()
    _fall_dir = d
    fall_dir = d
    if bodies.is_empty():
        return
    _pos_at_cut = bodies[0].global_position
    # unfreeze: the trunk becomes dynamic the moment it's cut
    bodies[0].freeze = false
    # impulse at the crown: linear push plus the torque that tips it over
    bodies[0].apply_impulse(d * fall_impulse, Vector3(0, _trunk_height * 0.45, 0))


## Called by the benchmark each tick. Returns true once the trunk has clearly
## landed away from where it stood at cut time.
func update_fell_check() -> bool:
    if bodies.is_empty():
        return false
    var top_pos: Vector3 = bodies[0].global_position
    if not cut:
        # track pre-cut drift: a standing tree should barely move
        var drift := Vector2(top_pos.x - _origin.x, top_pos.z - _origin.z).length()
        if drift > pre_cut_drift_max:
            pre_cut_drift_max = drift
        return false
    if not fell:
        var moved := Vector2(top_pos.x - _pos_at_cut.x, top_pos.z - _pos_at_cut.z).length()
        if moved > _trunk_height * 0.45:
            fell = true
            cut_elapsed_s = float(Time.get_ticks_msec()) / 1000.0 - _cut_time_s
            felled.emit(self)
    return fell


## Stability probe: everything finite and not vibrating insanely.
func is_stable() -> bool:
    for b in bodies:
        var p := b.global_position
        if not is_finite(p.x) or not is_finite(p.y) or not is_finite(p.z):
            return false
        if b.linear_velocity.length() > 60.0:
            return false
        if b.angular_velocity.length() > 40.0:
            return false
    return true


## In the game, trees manage their own fell detection (the M0 benchmark called
## this from its orchestrator; self-managing means no tree can be orphaned).
func _physics_process(_delta: float) -> void:
    update_fell_check()
class_name FellingTree
extends Node3D
const Tex := preload("res://scripts/textures.gd")
## Segmented rigid-body tree with hinge joints. Stands until "cut", then the
## base joint is released and a push impulse tips the chain over.
##
## Spike scope: validates hinge-chain felling physics, impact with terrain,
## and numerical stability (no explosions / NaN jitter).

signal felled(tree: FellingTree)

@export var segment_count: int = 7
@export var segment_height: float = 1.1
@export var base_radius: float = 0.28
@export var trunk_mass: float = 60.0        ## kg, whole trunk
@export var fall_impulse: float = 40.0      ## N*s applied to the top segment

var bodies: Array[RigidBody3D] = []
var joints: Array[Generic6DOFJoint3D] = []
var anchor: StaticBody3D
var cut: bool = false
var fell: bool = false
var tree_id: int = 0                  ## Phase 2.1: stable identity (saves, 2.8)
var cut_elapsed_s: float = -1.0             ## seconds from cut to felled
var _cut_time_s: float = 0.0
var _origin: Vector3
var _fall_dir: Vector3 = Vector3.RIGHT
var _pos_at_cut: Vector3 = Vector3.ZERO     ## top-segment position when cut
var pre_cut_drift_max: float = 0.0          ## max drift before cut (self-collapse probe)


func build(origin: Vector3, fall_dir: Vector3 = Vector3.RIGHT) -> void:
    _origin = origin
    _fall_dir = fall_dir.normalized()
    position = origin

    # static anchor the trunk stands on.
    # IMPORTANT: the anchor is a JOINT MOUNT only — collision_layer 0 so the
    # trunk never collides with it. Otherwise the trunk's bottom corners clip
    # the anchor cylinder as the tree tips and the fall jams at ~6 degrees.
    anchor = StaticBody3D.new()
    anchor.collision_layer = 0
    anchor.collision_mask = 0
    var anchor_shape := CollisionShape3D.new()
    var ashape := CylinderShape3D.new()
    ashape.height = 0.2
    ashape.radius = base_radius * 1.4
    anchor_shape.shape = ashape
    anchor_shape.position = Vector3(0, -0.1, 0)
    anchor.add_child(anchor_shape)
    add_child(anchor)

    var seg_mass := trunk_mass / float(segment_count)
    var prev: RigidBody3D = null
    var trunk_mat := StandardMaterial3D.new()
    trunk_mat.albedo_color = Color.WHITE
    trunk_mat.roughness = 1.0
    trunk_mat.albedo_texture = Tex.bark()
    for i in segment_count:
        var body := RigidBody3D.new()
        body.collision_layer = 2   # trees don't collide with each other
        body.collision_mask = 1    # ...but do hit terrain
        body.mass = seg_mass
        body.can_sleep = true

        var col := CollisionShape3D.new()
        var cyl := CylinderShape3D.new()
        cyl.height = segment_height
        cyl.radius = base_radius * (1.0 - float(i) / float(segment_count) * 0.55)
        col.shape = cyl
        body.add_child(col)

        # visible trunk segment matching the collision cylinder (the tree used
        # to be invisible — collision only)
        var tm := MeshInstance3D.new()
        var tmc := CylinderMesh.new()
        tmc.top_radius = cyl.radius * 0.92
        tmc.bottom_radius = cyl.radius
        tmc.height = segment_height
        tm.mesh = tmc
        tm.material_override = trunk_mat
        body.add_child(tm)

        body.position = Vector3(0, segment_height * (float(i) + 0.5), 0)
        body.set_meta("tree", self)  # raycast hits map back to this tree
        add_child(body)
        bodies.append(body)

        # Only the STUMP joint is a hinge; trunk segments are rigidly locked
        # to each other (a real trunk doesn't fold at every branch union).
        var is_stump := prev == null
        var j := _make_hinge(prev if prev != null else anchor, body, is_stump)
        joints.append(j)
        prev = body

    # canopy on the crown segment: makes the tree read as a tree, and rides
    # the top segment down when it falls
    var crown: RigidBody3D = bodies[bodies.size() - 1]
    var canopy := MeshInstance3D.new()
    var cone := CylinderMesh.new()
    cone.top_radius = 0.04
    cone.bottom_radius = base_radius * 4.2
    cone.height = segment_height * 2.6
    canopy.mesh = cone
    var canopy_mat := StandardMaterial3D.new()
    canopy_mat.albedo_color = Color(0.11, 0.32, 0.13)
    canopy_mat.roughness = 1.0
    canopy_mat.albedo_texture = Tex.leaves()
    canopy.material_override = canopy_mat
    canopy.position = Vector3(0, segment_height * 0.9, 0)
    crown.add_child(canopy)

    # Standing trees are FROZEN (not simulated) until cut. Long locked
    # rigid-body chains creep under iterative solvers; freezing standing
    # trees removes the creep AND matches how the real game will do it
    # (hundreds of standing trees must cost zero physics).
    for b in bodies:
        b.freeze = true


func _make_hinge(a: Node3D, b: Node3D, is_stump: bool) -> Generic6DOFJoint3D:
    var j := Generic6DOFJoint3D.new()
    j.node_a = a.get_path()
    j.node_b = b.get_path()
    add_child(j)

    # lock all linear motion (rigid trunk, no stretching)
    for axis in ["x", "y", "z"]:
        _set_axis(j, axis, Generic6DOFJoint3D.Flag.FLAG_ENABLE_LINEAR_LIMIT,
                Generic6DOFJoint3D.Param.PARAM_LINEAR_LOWER_LIMIT, 0.0,
                Generic6DOFJoint3D.Param.PARAM_LINEAR_UPPER_LIMIT, 0.0)
    # lock angular X and Y everywhere
    for axis in ["x", "y"]:
        _set_axis(j, axis, Generic6DOFJoint3D.Flag.FLAG_ENABLE_ANGULAR_LIMIT,
                Generic6DOFJoint3D.Param.PARAM_ANGULAR_LOWER_LIMIT, 0.0,
                Generic6DOFJoint3D.Param.PARAM_ANGULAR_UPPER_LIMIT, 0.0)
    if is_stump:
        # STUMP starts fully RIGID (roots hold the tree upright);
        # cut_fell() unlocks the Z axis later to create the hinge.
        _set_axis(j, "z", Generic6DOFJoint3D.Flag.FLAG_ENABLE_ANGULAR_LIMIT,
                Generic6DOFJoint3D.Param.PARAM_ANGULAR_LOWER_LIMIT, 0.0,
                Generic6DOFJoint3D.Param.PARAM_ANGULAR_UPPER_LIMIT, 0.0)
    else:
        # rigid trunk segment: fully locked angular
        _set_axis(j, "z", Generic6DOFJoint3D.Flag.FLAG_ENABLE_ANGULAR_LIMIT,
                Generic6DOFJoint3D.Param.PARAM_ANGULAR_LOWER_LIMIT, 0.0,
                Generic6DOFJoint3D.Param.PARAM_ANGULAR_UPPER_LIMIT, 0.0)
    j.solver_priority = 2
    return j


func _set_axis(j: Generic6DOFJoint3D, axis: String, flag: int,
        low_param: int, low: float, high_param: int, high: float) -> void:
    match axis:
        "x":
            j.set_flag_x(flag, true)
            j.set_param_x(low_param, low)
            j.set_param_x(high_param, high)
        "y":
            j.set_flag_y(flag, true)
            j.set_param_y(low_param, low)
            j.set_param_y(high_param, high)
        "z":
            j.set_flag_z(flag, true)
            j.set_param_z(low_param, low)
            j.set_param_z(high_param, high)


## Cut the tree. It falls in `fall_dir` — the direction the cutter is facing
## at the moment of the cut (the player's look direction, or the direction a
## machine is traveling when it cuts). The tree always falls AWAY from the
## cutter. The stump hinge frame is rotated to align with this direction, so
## felling works for any horizontal facing.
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
    # Align the hinge frame: rotate this node so its local +X points along d.
    # Godot Y-rotation maps local +X to (cos t, 0, -sin t).
    rotation.y = atan2(-d.z, d.x)
    if bodies.size() > 0:
        _pos_at_cut = bodies[bodies.size() - 1].global_position
    # unfreeze: the trunk becomes dynamic the moment it's cut
    for b in bodies:
        b.freeze = false
    if joints.size() > 0:
        # unlock the stump hinge: allow tipping in the fall direction with a
        # small backstop against tipping back toward the cutter.
        # (Joint-frame sign is empirical: the fall direction corresponds to
        # positive rotation here — verified by the falltest probe.)
        var stump := joints[0]
        stump.set_flag_z(Generic6DOFJoint3D.Flag.FLAG_ENABLE_ANGULAR_LIMIT, true)
        stump.set_param_z(Generic6DOFJoint3D.Param.PARAM_ANGULAR_LOWER_LIMIT, -0.1)
        stump.set_param_z(Generic6DOFJoint3D.Param.PARAM_ANGULAR_UPPER_LIMIT, 1.9)
        joints.remove_at(0)
    if bodies.size() > 0:
        var top := bodies[bodies.size() - 1]
        top.apply_central_impulse(d * fall_impulse * top.mass / trunk_mass)


## Called by the benchmark each tick. Returns true once the crown has clearly
## landed away from where it stood at cut time.
func update_fell_check() -> bool:
    if bodies.size() == 0:
        return false
    var top_pos: Vector3 = bodies[bodies.size() - 1].global_position
    if not cut:
        # track pre-cut drift: a standing tree should barely move
        var drift := Vector2(top_pos.x - _origin.x, top_pos.z - _origin.z).length()
        if drift > pre_cut_drift_max:
            pre_cut_drift_max = drift
        return false
    if not fell:
        var moved := Vector2(top_pos.x - _pos_at_cut.x, top_pos.z - _pos_at_cut.z).length()
        if moved > segment_count * segment_height * 0.45:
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
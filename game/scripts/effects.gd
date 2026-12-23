class_name Effects
extends Node
## Phase 7.4 — the small effects that make the work feel physical: sawdust
## when a tree comes down, mud spray off the drive wheels in the wet, and
## leaves falling through the forest tinted by the season.

const SAWDUST_COLOR := Color(0.82, 0.70, 0.48)
const MUD_COLOR := Color(0.30, 0.22, 0.14)
const LEAF_COLORS := {
    "spring": Color(0.55, 0.75, 0.30),
    "summer": Color(0.35, 0.55, 0.20),
    "fall": Color(0.85, 0.50, 0.15),
    "winter": Color(0.90, 0.90, 0.95),
}

var game: Node3D = null
var sawdust: GPUParticles3D
var mud_spray: GPUParticles3D
var leaves: GPUParticles3D
var _particle_scale := 1.0
var _base_amounts := {}
var _leaf_mat: StandardMaterial3D


func bind(g: Node3D) -> void:
    game = g
    sawdust = _make_burst(SAWDUST_COLOR, 60, 0.6, 3.5, Vector3.UP, 0.35)
    g.add_child(sawdust)
    mud_spray = _make_burst(MUD_COLOR, 40, 0.5, 2.5, Vector3(0, 1, -0.6).normalized(), 0.3)
    g.add_child(mud_spray)
    leaves = _make_burst(LEAF_COLORS["summer"], 80, 5.0, 0.6, Vector3.DOWN, 0.2)
    g.add_child(leaves)
    leaves.position = Vector3(850.0, 60.0, 320.0)   # over the old forest
    _base_amounts[sawdust] = 60
    _base_amounts[mud_spray] = 40
    _base_amounts[leaves] = 80
    var seasons = g.seasons
    if seasons != null and seasons.has_signal("season_changed"):
        seasons.season_changed.connect(_on_season)


func _on_season(s: String) -> void:
    if _leaf_mat != null:
        _leaf_mat.albedo_color = LEAF_COLORS.get(s, LEAF_COLORS["summer"])


## One-shot burst: the sawdust flying when a trunk finally gives way.
func burst_sawdust(pos: Vector3) -> void:
    if sawdust == null:
        return
    sawdust.global_position = pos
    sawdust.restart()


func _make_burst(color: Color, amount: int, lifetime: float,
        speed: float, dir: Vector3, spread: float) -> GPUParticles3D:
    var p := GPUParticles3D.new()
    var pm := ParticleProcessMaterial.new()
    pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
    pm.emission_sphere_radius = 0.3
    pm.direction = dir
    pm.spread = spread * 90.0
    pm.initial_velocity_min = speed * 0.6
    pm.initial_velocity_max = speed
    pm.gravity = Vector3(0, -9.0, 0)
    pm.scale_min = 0.04
    pm.scale_max = 0.10
    p.process_material = pm
    # particles draw a small quad tinted by the material: GPUParticles3D
    # with no mesh draws nothing at all
    var quad := QuadMesh.new()
    quad.size = Vector2(0.12, 0.12)
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.vertex_color_use_as_albedo = false
    quad.material = mat
    p.draw_pass_1 = quad
    if color == LEAF_COLORS["summer"]:
        _leaf_mat = mat
    p.amount = amount
    p.lifetime = lifetime
    p.one_shot = true
    p.emitting = false
    return p


func _physics_process(_delta: float) -> void:
    if game == null:
        return
    # mud spray: drive wheels churning the wet ground
    var tr = game.tractor
    if tr != null and is_instance_valid(tr) and game.terrain != null:
        var wheel: VehicleWheel3D = tr.wheels[2]
        mud_spray.global_position = wheel.global_position + Vector3(0, 0.25, 0)
        mud_spray.emitting = game.driving and game.terrain.wetness > 0.5 \
                and tr.speed_mps > 1.0


## Phase 7.5 — particle density follows the graphics preset.
func set_particle_scale(scale: float) -> void:
    _particle_scale = scale
    for p in _base_amounts:
        p.amount = maxi(4, int(float(_base_amounts[p]) * scale))

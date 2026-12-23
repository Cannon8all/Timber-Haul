class_name Weather
extends Node
## Phase 6.4 — weather on top of the seasons: rain falls around the player,
## soaks the ground toward full mud and dries back out when it clears. The
## season sets the baseline wetness; rain pushes above it. Traction and the
## ground tint read the wetness as usual (M1.6), so weather lands on the
## physics and the look through one number.

signal rain_changed(raining: bool)

const SOAK_RATE := 0.25    ## wetness gained per second while it rains
const DRY_RATE := 0.12    ## wetness recovered per second once clear
const RAIN_SECONDS := 45.0
const CLEAR_SECONDS := 90.0

var terrain: VoxelTerrain = null
## false lets tests (or anything else) drive wetness by hand: the weather
## loop then stands down instead of fighting over the number
var owned := true
var raining := false
var base_wetness := 0.1
var auto_cycle := false
var particles: GPUParticles3D = null

var _t := 0.0


func bind(t: VoxelTerrain) -> void:
    terrain = t


func make_particles() -> GPUParticles3D:
    var p := GPUParticles3D.new()
    var pm := ParticleProcessMaterial.new()
    pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
    pm.emission_box_extents = Vector3(14.0, 1.0, 14.0)
    pm.direction = Vector3(0, -1, 0)
    pm.initial_velocity_min = 14.0
    pm.initial_velocity_max = 18.0
    pm.gravity = Vector3(0, -20.0, 0)
    pm.scale_min = 0.02
    pm.scale_max = 0.05
    # streaks, not dots: a thin falling box per drop (GPUParticles3D draws
    # its draw_pass_1, with no mesh at all it draws nothing)
    var drop := BoxMesh.new()
    drop.size = Vector3(0.02, 0.35, 0.02)
    var drop_mat := StandardMaterial3D.new()
    drop_mat.albedo_color = Color(0.70, 0.80, 0.92, 0.45)
    drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    drop.material = drop_mat
    p.draw_pass_1 = drop
    p.process_material = pm
    p.amount = 240
    p.lifetime = 0.8
    p.emitting = false
    particles = p
    return p


## Hang the rain around the player: the emitter rides the camera so the
## storm always surrounds whoever is looking.
func follow(cam: Node3D) -> void:
    if particles == null or cam == null:
        return
    cam.add_child(particles)
    particles.position = Vector3(0, 12.0, 0)


func set_base_wetness(w: float) -> void:
    base_wetness = w


func set_raining(on: bool) -> void:
    if raining == on:
        return
    raining = on
    if particles:
        particles.emitting = on
    rain_changed.emit(on)


func _physics_process(delta: float) -> void:
    if terrain == null or not owned:
        return
    if auto_cycle:
        _t += delta
        var span := RAIN_SECONDS if raining else CLEAR_SECONDS
        if _t >= span:
            _t = 0.0
            set_raining(not raining)
    var w: float = terrain.wetness
    if raining:
        w = minf(1.0, w + SOAK_RATE * delta)
    else:
        w = maxf(base_wetness, w - DRY_RATE * delta)
    if not is_equal_approx(w, terrain.wetness):
        terrain.set_wetness(w)

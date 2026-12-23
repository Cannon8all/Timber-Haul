class_name LogProp
extends RigidBody3D
const Tex := preload("res://scripts/textures.gd")
## A bucked log — the deliverable unit of the economy. Felled trees yield
## these; the player carries them (up to MAX_CARRY) to the mill and sells.

var value: int = 25
var carrier: Node = null  ## the Player carrying this log, or null
## Phase 4.1 — the sawmill load sheet reads these per log
var species := "pine"
var length_m := 2.2
var _cyl: CylinderShape3D
var _cm: CylinderMesh


func _ready() -> void:
    # logs land on terrain (layer 1), rest on the trailer bed (layer 8),
    # collide with each other and with trunks; never shove player or tractor
    collision_layer = 4
    collision_mask = 1 | 2 | 4 | 8
    can_sleep = true
    # Phase 3.3: slick bark — logs slide and shift on the bed under hard
    # braking and turning instead of gluing to it
    var pm := PhysicsMaterial.new()
    pm.friction = 0.2
    physics_material_override = pm
    var col := CollisionShape3D.new()
    var cyl := CylinderShape3D.new()
    cyl.height = 2.2
    cyl.radius = 0.22
    col.shape = cyl
    col.rotation_degrees = Vector3(90, 0, 0)  # lying on its side
    add_child(col)
    _cyl = cyl
    var mesh := MeshInstance3D.new()  # log visual — bark brown (was default white)
    var cm := CylinderMesh.new()
    cm.height = 2.2
    cm.bottom_radius = 0.22
    cm.top_radius = 0.22
    mesh.mesh = cm
    mesh.rotation_degrees = Vector3(90, 0, 0)
    _cm = cm
    var log_mat := StandardMaterial3D.new()
    log_mat.albedo_color = Color(0.45, 0.30, 0.16)
    log_mat.roughness = 1.0
    log_mat.albedo_texture = Tex.bark()
    mesh.material_override = log_mat
    add_child(mesh)
    add_to_group("logs")


## Phase 2.6 — bucked segments can be any length, not just the 2.2 m default.
func set_length(m: float) -> void:
    _cyl.height = m
    _cm.height = m
    length_m = m
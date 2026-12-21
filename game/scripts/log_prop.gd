class_name LogProp
extends RigidBody3D
## A bucked log — the deliverable unit of the economy. Felled trees yield
## these; the player carries them (up to MAX_CARRY) to the mill and sells.

var value: int = 25
var carrier: Node = null  ## the Player carrying this log, or null


func _ready() -> void:
    # logs land on terrain (layer 1) but don't shove the player or each other
    collision_layer = 4
    collision_mask = 1
    can_sleep = true
    var col := CollisionShape3D.new()
    var cyl := CylinderShape3D.new()
    cyl.height = 2.2
    cyl.radius = 0.22
    col.shape = cyl
    col.rotation_degrees = Vector3(90, 0, 0)  # lying on its side
    add_child(col)
    var mesh := MeshInstance3D.new()  # placeholder visual (brown cylinder)
    var cm := CylinderMesh.new()
    cm.height = 2.2
    cm.bottom_radius = 0.22
    cm.top_radius = 0.22
    mesh.mesh = cm
    mesh.rotation_degrees = Vector3(90, 0, 0)
    add_child(mesh)
    add_to_group("logs")
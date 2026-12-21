extends Node3D
## M2.3 — a jam of logs blocking the river channel. While uncleared it holds
## drifting logs (they wait at the jam). Clearing it — cutting the jam logs
## apart — opens the channel again. Always clearable: no softlock.

signal jam_cleared

@export var jam_logs := 3          ## how many logs are tangled in the jam
var cleared := false
var _remaining := 0


func _ready() -> void:
    add_to_group("river_jams")
    _remaining = jam_logs
    _build_visuals()


func _build_visuals() -> void:
    # a tangle of jam logs piled across the channel
    for i in jam_logs:
        var mesh := MeshInstance3D.new()
        var bm := BoxMesh.new()
        bm.size = Vector3(2.4, 0.42, 0.5)
        mesh.mesh = bm
        var mat := StandardMaterial3D.new()
        mat.albedo_color = Color(0.33, 0.2, 0.09)
        mesh.material_override = mat
        mesh.position = Vector3(0.0, 0.55 + i * 0.4, float(i % 2) * 0.4 - 0.2)
        mesh.rotation_degrees = Vector3(0.0, 0.0, 8.0 - float(i) * 8.0)
        add_child(mesh)


## Cut one jam log loose. When the last one is free the channel opens.
func cut_log() -> void:
    if cleared:
        return
    _remaining -= 1
    if _remaining <= 0:
        cleared = true
        jam_cleared.emit()
        for child in get_children():
            child.queue_free()


## Clear the whole jam at once (tests, or a winch/boat-assisted pull-out).
func clear() -> void:
    var guard := 0
    while not cleared and guard < 64:
        cut_log()
        guard += 1
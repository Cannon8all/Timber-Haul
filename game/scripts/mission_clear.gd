class_name MissionClear
extends Node3D
## M1.5(b) — clear a felled tree that has blocked the road by sawing it into
## removable sections. Always completable (there is no fail state — you can
## always saw), so it can never softlock.

signal completed(reward: int)

const REWARD := 100
const SECTIONS := 3

var terrain: VoxelTerrain
var road_pos := Vector3(21, 0, 22)   ## where the trunk lies across the track
var sections: Array = []             ## MeshInstance3D segments still standing
var done := false


func _ready() -> void:
    var y := terrain.height_at(road_pos.x, road_pos.z)
    road_pos.y = y   # keep the proximity check in game.gd on the ground plane
    # a worn dirt track so the obstacle reads as "blocking the road"
    var road := MeshInstance3D.new()
    var rbox := BoxMesh.new()
    rbox.size = Vector3(6.0, 0.05, 3.0)
    road.mesh = rbox
    var rmat := StandardMaterial3D.new()
    rmat.albedo_color = Color(0.56, 0.33, 0.17)   # warm red dirt track
    rmat.roughness = 1.0
    road.material_override = rmat
    road.position = Vector3(road_pos.x, y + 0.03, road_pos.z)
    add_child(road)
    # the fallen trunk: three log sections lying across the track
    for i in SECTIONS:
        var seg := MeshInstance3D.new()
        var cyl := CylinderMesh.new()
        cyl.height = 1.7
        cyl.bottom_radius = 0.34
        cyl.top_radius = 0.28
        seg.mesh = cyl
        seg.rotation_degrees = Vector3(0, 0, 90)   # lie along X, across the road
        var mat := StandardMaterial3D.new()
        mat.albedo_color = Color(0.4, 0.3, 0.2)
        seg.material_override = mat
        seg.position = road_pos + Vector3(-1.75 + float(i) * 1.75, 0.34, 0)
        add_child(seg)
        sections.append(seg)


## Saw off one section. Call SECTIONS times to clear the road.
func cut_section() -> void:
    if done or sections.is_empty():
        return
    var seg: Node = sections.pop_back()
    if is_instance_valid(seg):
        seg.queue_free()
    if sections.is_empty():
        _complete()


func _complete() -> void:
    done = true
    print("[clear] road cleared — reward $%d" % REWARD)
    completed.emit(REWARD)
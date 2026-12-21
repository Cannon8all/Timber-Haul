extends Node3D
## Tree standing debug: does a locked joint chain actually hold?

var tree: FellingTree
var frames := 0


func _ready() -> void:
    tree = FellingTree.new()
    tree.segment_count = 7
    tree.trunk_mass = 60.0
    add_child(tree)
    tree.build(Vector3(16, 3.5, 16))


func _physics_process(_delta: float) -> void:
    frames += 1
    if frames % 60 == 0:
        var top: Vector3 = tree.bodies[tree.bodies.size() - 1].global_position
        var base: Vector3 = tree.bodies[0].global_position
        print("[treetest] t=%.1f base=(%.2f,%.2f,%.2f) top=(%.2f,%.2f,%.2f)" \
            % [frames / 60.0, base.x, base.y, base.z, top.x, top.y, top.z])
    if frames > 600:
        var top: Vector3 = tree.bodies[tree.bodies.size() - 1].global_position
        var drift := Vector2(top.x - 16, top.z - 16).length()
        print("[treetest] final drift=%.2fm  joints=%d" % [drift, tree.joints.size()])
        get_tree().quit()
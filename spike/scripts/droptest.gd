extends Node3D
## Minimal collision probe: drop a ball and a box on the terrain, print heights.

var terrain: VoxelTerrain
var ball: RigidBody3D
var box: RigidBody3D
var frames := 0


func _ready() -> void:
    terrain = VoxelTerrain.new()
    add_child(terrain)
    print("[drop] terrain shape null? ", terrain.get_child(1).shape == null)

    ball = RigidBody3D.new()
    var cs := CollisionShape3D.new()
    var sph := SphereShape3D.new()
    sph.radius = 0.4
    cs.shape = sph
    ball.add_child(cs)
    ball.position = Vector3(16, 12, 16)
    add_child(ball)

    box = RigidBody3D.new()
    var bs := CollisionShape3D.new()
    var bx := BoxShape3D.new()
    bx.size = Vector3(0.8, 0.8, 0.8)
    bs.shape = bx
    box.add_child(bs)
    box.position = Vector3(20, 12, 20)
    add_child(box)


func _physics_process(_delta: float) -> void:
    frames += 1
    if frames % 30 == 0:
        print("[drop] t=%.1f ball y=%.2f box y=%.2f terrain_h(16,16)=%.2f" \
            % [frames / 60.0, ball.global_position.y, box.global_position.y,
               terrain.height_at(16, 16)])
    if frames > 180:
        var landed := ball.global_position.y > terrain.height_at(16, 16) - 0.5
        print("[drop] verdict: ", "COLLISION OK" if landed else "BALL FELL THROUGH")
        get_tree().quit(0 if landed else 2)
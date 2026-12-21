extends Node3D
## M2.1 headless verification: the valley terrain has a low river channel with
## valley walls rising on both sides, and the lowest ground is the river.
## NOTE: reads the quantized height grid directly (heights[z*gs+x]) — the
## public height_at() helper takes WORLD coords (divides by cell_size), so
## passing grid indices to it would sample the wrong cells.

var terrain: VoxelTerrain
var checks := {}


func _ready() -> void:
    terrain = VoxelTerrain.new()
    terrain.grid_size = 96              # "full valley": bigger than the M1 32 m slice
    terrain.terrain_shape = "valley"
    add_child(terrain)                  # _ready() generates + builds the valley


func _physics_process(_delta: float) -> void:
    _analyze()
    var all_ok := true
    for k in checks:
        if not checks[k]:
            all_ok = false
    print("[valley] === M2.1 verdict: ", "PASS" if all_ok else "FAIL", " ===")
    get_tree().quit(0 if all_ok else 2)


func _analyze() -> void:
    var gs := terrain.grid_size
    var heights := terrain.heights       # quantized, idx = z*gs + x

    # 1) mean ground at the river centreline vs the valley walls (both edges)
    var channel_sum := 0.0
    var n_channel := 0
    var wall_sum := 0.0
    var n_wall := 0
    for x in range(4, gs - 4, 4):
        var rz := gs * 0.5 + sin(float(x) * 0.12) * (gs * 0.12)
        var cz := int(clampf(rz, 2, gs - 3))
        for dz in range(-2, 3):
            channel_sum += heights[(cz + dz) * gs + x]
            n_channel += 1
        wall_sum += heights[2 * gs + x]                # near the z=0 edge
        wall_sum += heights[(gs - 3) * gs + x]         # near the z=max edge
        n_wall += 2
    var channel_avg: float = channel_sum / float(n_channel)
    var wall_avg: float = wall_sum / float(n_wall)
    checks["channel_lower_than_walls"] = channel_avg < wall_avg - 2.0

    # 2) the globally lowest point sits on the river channel
    var min_h := 1e9
    var min_x := 0
    var min_z := 0
    for z in gs:
        for x in gs:
            var h: float = heights[z * gs + x]
            if h < min_h:
                min_h = h
                min_x = x
                min_z = z
    # 2) the globally lowest point sits in the river channel (the channel is
    #    ~±14 cells wide; residual damped hills can offset the exact minimum a
    #    few cells from the centreline, but it must stay well inside the channel
    #    and nowhere near the walls, which are 35+ cells out)
    var rz_at_min := gs * 0.5 + sin(float(min_x) * 0.12) * (gs * 0.12)
    checks["lowest_point_is_river"] = absf(float(min_z) - rz_at_min) < 16.0

    print("[valley] grid=%d  channel_avg=%.2f  wall_avg=%.2f  drop=%.2fm  lowest=(%d,%d) river_z=%.0f" \
        % [gs, channel_avg, wall_avg, wall_avg - channel_avg, min_x, min_z, rz_at_min])
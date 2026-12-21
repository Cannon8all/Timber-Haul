extends Node3D
## Milestone 0 benchmark harness.
##
## Runs a fixed scenario headless or with rendering:
##   - deformable voxel terrain (rut driving under the tractor)
##   - segmented hinge-chain trees that get cut and fall
## Collects timing/stability metrics and prints a JSON report, then exits
## with 0 = all go criteria pass, 2 = at least one failed.
##
## Usage:
##   godot --headless --path downhill-spike            (logic/physics only)
##   godot --path downhill-spike                       (with rendering, on GPU box)

const RUN_SECONDS := 30.0

# --- go/no-go thresholds (see docs/SPIKE_PLAN.md) ---
const AVG_TICK_MS_MAX := 4.0
const MAX_TICK_MS_MAX := 16.0
const AVG_REBUILD_MS_MAX := 6.0
const MAX_REBUILD_MS_MAX := 20.0

var terrain: VoxelTerrain
var trees: Array[FellingTree] = []
var tractor: VehicleBody3D
var wheels: Array[VehicleWheel3D] = []

var waypoints: Array[Vector3] = []
var wp_index := 0
var elapsed := 0.0
var tick_count := 0
var tick_work_total_us := 0
var tick_work_max_us := 0
var deform_calls := 0

# cut schedule: elapsed seconds -> tree index
var cut_schedule := {6.0: 0, 12.0: 1, 18.0: 2}
var cuts_done := {}
var cut_facings := {}  # tree_idx -> Vector3 the cutter faced at cut time

var stability_ok := true
var stability_notes := ""
var finished := false


func _ready() -> void:
    _build_world()
    print("[spike] scenario start: %d trees, grid %dx%d @ %.2fm, run %.0fs" \
        % [trees.size(), terrain.grid_size, terrain.grid_size, terrain.cell_size, RUN_SECONDS])


func _build_world() -> void:
    # terrain
    terrain = VoxelTerrain.new()
    add_child(terrain)

    # trees on the hillside (world spans 0..32m on both axes)
    var tree_specs := [
        {"pos": Vector3(8, 0, 6), "segs": 7, "mass": 60.0},
        {"pos": Vector3(23, 0, 4), "segs": 8, "mass": 75.0},
        {"pos": Vector3(4, 0, 22), "segs": 6, "mass": 45.0},
        {"pos": Vector3(16, 0, 25), "segs": 7, "mass": 60.0},
        {"pos": Vector3(26, 0, 14), "segs": 6, "mass": 45.0},
    ]
    for spec in tree_specs:
        var t := FellingTree.new()
        t.segment_count = spec.segs
        t.trunk_mass = spec.mass
        add_child(t)  # must be in-tree BEFORE build() so joint paths resolve
        var pos: Vector3 = spec.pos
        pos.y = terrain.height_at(pos.x, pos.z)
        t.build(pos)
        trees.append(t)

    # tractor: chassis + 4 wheels
    tractor = VehicleBody3D.new()
    tractor.mass = 1800.0
    tractor.collision_layer = 1
    tractor.collision_mask = 1
    var chassis := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(1.6, 0.7, 2.6)
    chassis.shape = box
    chassis.position = Vector3(0, 0.55, 0)
    tractor.add_child(chassis)

    for i in 4:
        var w := VehicleWheel3D.new()
        w.wheel_radius = 0.45
        w.use_as_traction = i >= 2          # rear wheels drive
        w.use_as_steering = i < 2           # front wheels steer
        w.suspension_travel = 0.35
        w.suspension_stiffness = 40.0
        w.wheel_friction_slip = 0.9
        var wx := -0.85 if i % 2 == 0 else 0.85
        var wz := -1.0 if i < 2 else 1.0
        w.position = Vector3(wx, 0.0, wz)
        tractor.add_child(w)
        wheels.append(w)

    tractor.position = Vector3(16, terrain.height_at(16, 28) + 0.7, 28)
    add_child(tractor)

    # a loop of waypoints around the hill (the "dirt road", inside 0..32m)
    waypoints = [
        Vector3(24, 0, 24), Vector3(8, 0, 24),
        Vector3(8, 0, 8), Vector3(24, 0, 8),
    ]
    for wp in waypoints:
        wp.y = terrain.height_at(wp.x, wp.z) + 1.5

    _build_walls()


## Invisible boundary walls so the tractor can never drive off the map edge.
func _build_walls() -> void:
    var span := terrain.world_size()
    var h := 8.0
    var t := 0.5
    var walls := [
        {"pos": Vector3(span / 2.0, h / 2.0, -t), "size": Vector3(span + 2, h, t)},
        {"pos": Vector3(span / 2.0, h / 2.0, span + t), "size": Vector3(span + 2, h, t)},
        {"pos": Vector3(-t, h / 2.0, span / 2.0), "size": Vector3(t, h, span + 2)},
        {"pos": Vector3(span + t, h / 2.0, span / 2.0), "size": Vector3(t, h, span + 2)},
    ]
    for w in walls:
        var body := StaticBody3D.new()
        body.collision_layer = 1
        body.collision_mask = 1
        var cs := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = w.size
        cs.shape = box
        body.add_child(cs)
        body.position = w.pos
        add_child(body)


func _physics_process(delta: float) -> void:
    if finished:
        return
    var t0 := Time.get_ticks_usec()
    elapsed += delta

    _drive_tractor()
    _handle_cuts()
    _check_stability()

    var work_us := Time.get_ticks_usec() - t0
    tick_count += 1
    tick_work_total_us += work_us
    if work_us > tick_work_max_us:
        tick_work_max_us = work_us

    if tick_count % 300 == 0:
        print("[spike] t=%.1f tractor y=%.2f rebuilds=%d" \
            % [elapsed, tractor.global_position.y, terrain.rebuild_count])

    if elapsed >= RUN_SECONDS:
        _finish()


func _drive_tractor() -> void:
    if waypoints.is_empty():
        return
    var target: Vector3 = waypoints[wp_index]
    var to_target := target - tractor.global_position
    to_target.y = 0.0
    if to_target.length() < 2.5:
        wp_index = (wp_index + 1) % waypoints.size()
        target = waypoints[wp_index]
        to_target = target - tractor.global_position
        to_target.y = 0.0

    var forward := -tractor.global_transform.basis.z
    var cross := forward.cross(to_target).y
    var steer := clampf(-cross * 1.2, -0.5, 0.5)
    tractor.steering = steer

    var speed := tractor.linear_velocity.length()
    tractor.engine_force = 900.0 if speed < 6.0 else -300.0
    tractor.brake = 0.0

    # ruts under each wheel, throttled to every 3rd tick
    deform_calls += 1
    if tick_count % 3 == 0:
        for w in wheels:
            var gp := w.global_position
            terrain.deform(gp + Vector3(0, -0.3, 0), 0.55, 0.012)


func _handle_cuts() -> void:
    for t_key in cut_schedule:
        var t_idx: int = cut_schedule[t_key]
        if elapsed >= float(t_key) and not cuts_done.has(t_key):
            cuts_done[t_key] = true
            if t_idx < trees.size():
                var t: FellingTree = trees[t_idx]
                # The tree falls in the direction the cutter is facing.
                var facing := _cutter_facing(t.position, t_idx)
                cut_facings[t_idx] = facing
                t.cut_fell(facing)
    for t in trees:
        t.update_fell_check()


## Direction the cutter (player or machine) is facing at the moment of the cut.
##
## In the real game this is simply the player's look direction, or the heading
## a machine is traveling when its saw reaches the trunk. For the benchmark we
## simulate a competent operator: standing behind the tree on the uphill side
## and facing it, so the tree falls away from the cutter and runs downhill.
## A per-tree yaw offset shows the fall direction is cutter-driven, not baked
## into the terrain.
func _cutter_facing(tree_pos: Vector3, tree_idx: int) -> Vector3:
    # Terrain gradient -> downhill direction at the trunk.
    var e := 0.75
    var dhdx := terrain.height_at(tree_pos.x + e, tree_pos.z) - terrain.height_at(tree_pos.x - e, tree_pos.z)
    var dhdz := terrain.height_at(tree_pos.x, tree_pos.z + e) - terrain.height_at(tree_pos.x, tree_pos.z - e)
    var downhill := Vector3(-dhdx, 0, -dhdz)
    if downhill.length_squared() < 0.001:
        downhill = Vector3.RIGHT
    downhill = downhill.normalized()
    # Small per-tree yaw so each tree is felled in a slightly different,
    # cutter-chosen direction (still mostly downhill -> clean fall).
    var yaw_offsets := [-0.4, 0.0, 0.45, -0.25, 0.2]
    var off: float = yaw_offsets[tree_idx % yaw_offsets.size()]
    return downhill.rotated(Vector3.UP, off).normalized()


func _check_stability() -> void:
    if not is_finite(tractor.global_position.x) or not is_finite(tractor.global_position.y):
        stability_ok = false
        stability_notes = "tractor position NaN"
        return
    if tractor.global_position.y < -10.0:
        stability_ok = false
        stability_notes = "tractor fell through world"
        return
    for t in trees:
        if not t.is_stable():
            stability_ok = false
            stability_notes = "tree physics unstable (explosion/jitter)"
            return


func _finish() -> void:
    finished = true
    var fell_count := 0
    for t in trees:
        if t.fell:
            fell_count += 1

    var avg_tick_ms := float(tick_work_total_us) / float(maxi(1, tick_count)) / 1000.0
    var max_tick_ms := float(tick_work_max_us) / 1000.0
    var avg_rebuild_ms := 0.0
    if terrain.rebuild_count > 0:
        avg_rebuild_ms = float(terrain.rebuild_time_total_us) / float(terrain.rebuild_count) / 1000.0
    var max_rebuild_ms := float(terrain.rebuild_time_max_us) / 1000.0

    var checks := {
        "avg_tick_under_threshold": avg_tick_ms <= AVG_TICK_MS_MAX,
        "max_tick_under_threshold": max_tick_ms <= MAX_TICK_MS_MAX,
        "avg_rebuild_under_threshold": avg_rebuild_ms <= AVG_REBUILD_MS_MAX,
        "max_rebuild_under_threshold": max_rebuild_ms <= MAX_REBUILD_MS_MAX,
        "all_scheduled_trees_fell": fell_count >= cut_schedule.size(),
        "physics_stable": stability_ok,
    }
    var all_pass := true
    for k in checks:
        if not checks[k]:
            all_pass = false

    var facings_out := {}
    for k in cut_facings:
        var v: Vector3 = cut_facings[k]
        facings_out[str(k)] = [snappedf(v.x, 0.01), snappedf(v.z, 0.01)]

    var report := {
        "scenario": "milestone0_spike",
        "godot_version": Engine.get_version_info()["string"],
        "run_seconds": RUN_SECONDS,
        "grid": [terrain.grid_size, terrain.grid_size],
        "cell_size_m": terrain.cell_size,
        "deform_calls": deform_calls,
        "rebuild_count": terrain.rebuild_count,
        "avg_tick_ms": snappedf(avg_tick_ms, 0.001),
        "max_tick_ms": snappedf(max_tick_ms, 0.001),
        "avg_rebuild_ms": snappedf(avg_rebuild_ms, 0.001),
        "max_rebuild_ms": snappedf(max_rebuild_ms, 0.001),
        "trees_felled": fell_count,
        "trees_scheduled": cut_schedule.size(),
        "felling_times_s": trees.map(func(t): return snappedf(t.cut_elapsed_s, 0.01) if t.fell else null),
        "pre_cut_drift_m": trees.map(func(t): return snappedf(t.pre_cut_drift_max, 0.01)),
        "cut_facings_xz": facings_out,
        "physics_stable": stability_ok,
        "stability_notes": stability_notes,
        "checks": checks,
        "verdict": "GO" if all_pass else "NO-GO",
    }

    var json := JSON.stringify(report, "\t")
    print("[spike] === REPORT ===")
    print(json)
    var path := "user://benchmark_report.json"
    var f := FileAccess.open(path, FileAccess.WRITE)
    if f:
        f.store_string(json)
        f.close()
        print("[spike] report written to ", ProjectSettings.globalize_path(path))
    print("[spike] verdict: ", report.verdict)
    get_tree().quit(0 if all_pass else 2)
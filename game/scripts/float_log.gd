extends RigidBody3D
## M2.2 / Phase 6.3 — a log that floats on the river and is carried
## downstream. Path-based: `path` runs upstream to downstream over the
## water surface; the current advances the log along it, a vertical servo
## keeps it riding just above the water, and an uncleared jam stops it
## short. Beaching is recoverable — the player can always walk out and
## grab the log — so there is no softlock.

const FLOAT_OFFSET := 0.15    ## log centre rides this far above the surface
const CURRENT_SPEED := 1.5    ## downstream drift (m/s)
const LIFT := 6.0             ## vertical servo stiffness (1/s)
const HOLD_RANGE := 3.0       ## stop this close to an uncleared jam
const CHANNEL_SERVO := 4.0    ## how hard the current keeps the log centred

var path: PackedVector3Array = PackedVector3Array()
var seg_t := 0.0              ## metres travelled along the path
var in_water := false
var drifted := 0.0            ## downstream distance travelled while afloat (m)


## Legacy straight drift (standalone valley and its tests): water at 1.0,
## current along +X. The big-map world always supplies a real path.
const LEGACY_WATER_Y := 1.0


func _physics_process(delta: float) -> void:
    var pos := global_position
    if path.size() < 2:
        if pos.y <= LEGACY_WATER_Y + 0.6:
            in_water = true
            var vy0 := clampf((LEGACY_WATER_Y + FLOAT_OFFSET - pos.y) * LIFT, -4.0, 4.0)
            if not _jam_ahead():
                linear_velocity = Vector3(CURRENT_SPEED, vy0, 0.0)
                drifted += CURRENT_SPEED * delta
            else:
                linear_velocity = Vector3(0.0, vy0, 0.0)
        else:
            in_water = false
        return
    var surf := _surface_y()
    if pos.y <= surf + 0.6:
        in_water = true
        if not _jam_ahead():
            seg_t += CURRENT_SPEED * delta
            drifted += CURRENT_SPEED * delta
        var target := _point_at(seg_t) + Vector3(0, FLOAT_OFFSET, 0)
        var vy := clampf((target.y - pos.y) * LIFT, -4.0, 4.0)
        # the current both pushes downstream and steers: a log that beaches
        # on a bend drifts back into the channel instead of sticking
        var vx := clampf((target.x - pos.x) * CHANNEL_SERVO, -3.0, 3.0)
        var vz := clampf((target.z - pos.z) * CHANNEL_SERVO, -3.0, 3.0)
        linear_velocity = Vector3(vx, vy, vz)
    else:
        in_water = false
        # above the surface: gravity + collisions take over (falling / beached)


## True when an uncleared river jam is holding this log (just ahead in the
## current). The log waits at the jam until it is cleared — never a softlock.
func _jam_ahead() -> bool:
    for jam in get_tree().get_nodes_in_group("river_jams"):
        if jam.cleared:
            continue
        if jam.global_position.distance_to(global_position) < HOLD_RANGE:
            return true
    return false


## Water-surface height under the log: interpolated along the path.
func _surface_y() -> float:
    var p := _point_at(seg_t)
    return p.y


## Position along the path at `t` metres from the head, clamped to the tail.
func _point_at(t: float) -> Vector3:
    var left := 0.0
    for i in path.size() - 1:
        var a: Vector3 = path[i]
        var b: Vector3 = path[i + 1]
        var seg: float = a.distance_to(b)
        if t <= left + seg or i == path.size() - 2:
            var f := clampf((t - left) / maxf(seg, 0.001), 0.0, 1.0)
            return a.lerp(b, f)
        left += seg
    return path[path.size() - 1]

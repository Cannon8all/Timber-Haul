extends RigidBody3D
## M2.2 — a log that floats on the river and is carried downstream by the
## current. Vertically it is servoed to ride just above the water surface; the
## current pushes it along +X. Beaching on a bank is possible and recoverable
## (the player can always walk out and grab it) — no softlock.

const WATER_Y := 1.0          ## water surface height (world metres)
const FLOAT_OFFSET := 0.15    ## log centre rides this far above the surface
const CURRENT_SPEED := 1.5    ## downstream drift (m/s)
const LIFT := 6.0             ## vertical servo stiffness (1/s)

var in_water := false
var drifted := 0.0            ## downstream distance travelled while afloat (m)


func _physics_process(delta: float) -> void:
    var pos := global_position
    if pos.y <= WATER_Y + 0.6:
        in_water = true
        # first-order servo toward the floating height (converges, no bounce)
        var target_y := WATER_Y + FLOAT_OFFSET
        var vy := clampf((target_y - pos.y) * LIFT, -4.0, 4.0)
        # the current carries it downstream (+X) — unless a jam is holding us
        var target_vx := CURRENT_SPEED
        if _jam_ahead():
            target_vx = 0.0
        linear_velocity = Vector3(target_vx, vy, 0.0)
        drifted += target_vx * delta
    else:
        in_water = false
        # above the surface: gravity + collisions take over (falling / beached)


## True when an uncleared river jam is holding this log (just ahead in the
## current). The log waits at the jam until it is cleared — never a softlock.
func _jam_ahead() -> bool:
    for jam in get_tree().get_nodes_in_group("river_jams"):
        if jam.cleared:
            continue
        var dx: float = jam.global_position.x - global_position.x
        if dx > -0.5 and dx < 1.2:
            return true
    return false
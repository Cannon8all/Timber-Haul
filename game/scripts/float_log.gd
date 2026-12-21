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
        # the current carries it downstream (+X)
        linear_velocity = Vector3(CURRENT_SPEED, vy, 0.0)
        drifted += CURRENT_SPEED * delta
    else:
        in_water = false
        # above the surface: gravity + collisions take over (falling / beached)
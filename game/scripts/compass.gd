class_name Compass
extends Control
## Phase 6.5 — a compass strip: the bearing of the logger's facing, with
## the cardinal ticks sliding past. North is -Z, the way the map reads.

var game: Node3D = null

const LABELS := ["N", "E", "S", "W"]


func _ready() -> void:
    anchor_left = 0.0
    anchor_right = 1.0
    anchor_top = 0.0
    anchor_bottom = 0.0
    offset_left = 0.0
    offset_top = 6.0
    offset_right = 0.0
    offset_bottom = 30.0
    mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
    queue_redraw()


## Bearing in degrees, 0 = north (-Z), growing clockwise.
func bearing_deg() -> float:
    if game == null or game.player == null:
        return 0.0
    var f: Vector3 = game.player.facing()
    var b := rad_to_deg(atan2(f.x, -f.z))
    return fposmod(b, 360.0)


func bearing_text() -> String:
    var idx := int((bearing_deg() + 45.0) / 90.0) % 4
    return LABELS[idx]


func _draw() -> void:
    var w := size.x
    var h := size.y
    draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.0, 0.0, 0.0, 0.45))
    var b := bearing_deg()
    # ticks every 15 degrees inside a +/-90 degree window
    for deg in range(-90, 91, 15):
        var off := fposmod(deg - b + 180.0, 360.0) - 180.0
        if absf(off) > 90.0:
            continue
        var x := w * 0.5 + off / 90.0 * w * 0.5
        var major := true
        draw_line(Vector2(x, h * 0.2), Vector2(x, h * 0.8),
                Color(1, 1, 1, 0.75), 1.5 if not major else 2.0)
    # cardinals
    for i in 4:
        var abs_deg := float(i) * 90.0
        var off := fposmod(abs_deg - b + 180.0, 360.0) - 180.0
        if absf(off) > 90.0:
            continue
        var x := w * 0.5 + off / 90.0 * w * 0.5
        draw_string(get_theme_default_font(), Vector2(x - 5, h * 0.72),
                LABELS[i], 0, -1.0, 13, Color(0.95, 0.9, 0.6, 0.95))
    # the needle: where the logger looks
    draw_line(Vector2(w * 0.5, h * 0.1), Vector2(w * 0.5, h * 0.9),
            Color(0.95, 0.75, 0.2, 0.95), 2.5)

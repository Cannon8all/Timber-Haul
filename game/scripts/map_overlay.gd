class_name MapOverlay
extends Control
## Phase 6.5 — the MAP.md valley on a screen. Everything drawn here comes
## from the same data the world is built from (MapData), so the map can
## never disagree with the ground: locations, route corridors, the river
## and a marker for the logger, with the view facing the way they walk.

const MAP_METRES := 1000.0   # the map is one kilometre across

var game: Node3D = null
var map_px := 820.0


func _ready() -> void:
    visible = false
    set_anchors_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_IGNORE


func toggle() -> void:
    visible = not visible


func _process(_delta: float) -> void:
    if visible:
        queue_redraw()


## World position -> panel pixels, centred on the panel.
func world_to_map(p: Vector3) -> Vector2:
    var origin := (size - Vector2(map_px, map_px)) * 0.5
    return origin + Vector2(p.x, p.z) * (map_px / MAP_METRES)


func _draw() -> void:
    if game == null:
        return
    var origin := (size - Vector2(map_px, map_px)) * 0.5
    # panel
    draw_rect(Rect2(origin - Vector2(6, 6), Vector2(map_px, map_px) + Vector2(12, 12)),
            Color(0.10, 0.11, 0.12, 0.92))
    draw_rect(Rect2(origin, Vector2(map_px, map_px)), Color(0.16, 0.20, 0.14, 0.95))
    # routes first, then the river over them, then the locations
    for route in MapData.ROUTES:
        var pts := PackedVector2Array()
        for i in route.size():
            pts.append(world_to_map(Vector3(float(route[i][0]), 0, float(route[i][1]))))
        draw_polyline(pts, Color(0.72, 0.66, 0.52, 0.9), 2.0)
    var river := PackedVector2Array()
    for i in MapData.RIVER.size():
        river.append(world_to_map(Vector3(float(MapData.RIVER[i][0]), 0,
                float(MapData.RIVER[i][1]))))
    draw_polyline(river, Color(0.25, 0.52, 0.80, 0.95), 3.0)
    for loc in MapData.LOCATIONS:
        var c := world_to_map(Vector3(float(loc["x"]), 0, float(loc["z"])))
        draw_circle(c, 4.0, Color(0.95, 0.88, 0.55, 0.95))
        draw_string(get_theme_default_font(), Vector2(c.x + 6, c.y + 4),
                String(loc["name"]), 0, -1.0, 11, Color(0.92, 0.92, 0.88, 0.95))
    # the logger: a triangle pointing the way they face
    if game.player != null:
        var p := world_to_map(game.player.global_position)
        var f: Vector3 = game.player.facing()
        var dir := Vector2(f.x, f.z).normalized()
        var side := Vector2(-dir.y, dir.x)
        draw_colored_polygon(PackedVector2Array([
                p + dir * 9.0, p - dir * 5.0 + side * 5.0,
                p - dir * 5.0 - side * 5.0]), Color(0.95, 0.35, 0.25, 0.95))
    draw_rect(Rect2(origin, Vector2(map_px, map_px)), Color(0.9, 0.9, 0.9, 0.6),
            false, 2.0)

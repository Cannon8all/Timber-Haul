class_name TimberHud
extends Node
## Phase 1.1 — heads-up display and the F3 debug overlay, split out of
## game.gd (no behavior change).

var game: TimberGame

var hud_label: Label
var _debug_label: Label                    ## F3 overlay (phase 0.4)
var _debug_overlay := false
var _debug_tick := 0.0
var toast_label: Label                     ## Phase 3.5 service toast
var toast_timer := 0.0


func build() -> void:
    var layer := CanvasLayer.new()
    game.add_child(layer)
    hud_label = Label.new()
    hud_label.position = Vector2(12, 10)
    style_hud_text(hud_label)
    layer.add_child(hud_label)
    # controls panel, bottom-left: the slice used to assume players knew this
    var help := Label.new()
    help.text = ("WASD — walk / drive      Mouse — look  (click to capture, ESC or right-click to free)\n" \
        + "Hold E at a tree — cut it      F — pick up / load a log      Q — drop / unload\n" \
        + "T — get in / out of the tractor      G — winch      F5 — save      F9 — load\n" \
        + "H — hitch / unhitch trailer      R — flip recovery      B — tow home ($30)\n" \
        + "Goal: cut timber, load the trailer, drive it to the mill ($25/log). Missions pay extra.")
    help.anchor_left = 0.0
    help.anchor_top = 1.0
    help.anchor_right = 0.0
    help.anchor_bottom = 1.0
    help.offset_left = 12.0
    help.offset_top = -110.0
    help.offset_right = 760.0
    help.offset_bottom = -12.0
    style_hud_text(help)
    layer.add_child(help)
    # crosshair so aiming at a trunk to cut it is obvious
    var dot := ColorRect.new()
    dot.color = Color(1, 1, 1, 0.85)
    dot.size = Vector2(4, 4)
    var vs := game.get_viewport().get_visible_rect().size
    dot.position = vs / 2.0 - Vector2(2, 2)
    layer.add_child(dot)
    # Phase 0.4 — F3 debug overlay: FPS, loaded chunks, rigid bodies, position
    _debug_label = Label.new()
    _debug_label.anchor_left = 1.0
    _debug_label.anchor_right = 1.0
    _debug_label.offset_left = -380.0
    _debug_label.offset_right = -12.0
    _debug_label.offset_top = 12.0
    _debug_label.offset_bottom = 150.0
    _debug_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    _debug_label.visible = false
    style_hud_text(_debug_label)
    layer.add_child(_debug_label)
    game.economy.money_changed.connect(func(_a: int) -> void: update())
    game.player.logs_changed.connect(func(_c: int) -> void: update())
    # Phase 3.5 — transient service toast (hitch, flip recovery, tow home)
    toast_label = Label.new()
    toast_label.anchor_left = 0.5
    toast_label.anchor_right = 0.5
    toast_label.offset_left = -300.0
    toast_label.offset_right = 300.0
    toast_label.offset_top = 120.0
    toast_label.offset_bottom = 160.0
    toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    toast_label.visible = false
    style_hud_text(toast_label)
    layer.add_child(toast_label)
    update()


func style_hud_text(label: Label) -> void:
    label.add_theme_color_override("font_color", Color(1, 1, 1, 0.96))
    label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
    label.add_theme_constant_override("outline_size", 3)
    label.add_theme_font_size_override("font_size", 16)


func update() -> void:
    if hud_label == null:
        return
    var trailer_n := game.trailer.loaded_logs.size() if game.trailer != null else 0
    var drive_tag := "   [DRIVING — T to exit]" if game.driving else ""
    hud_label.text = "Money: $%d   Carried: %d/%d   Trailer: %d/%d — deliver to the mill%s" % [
        game.money, game.player.carried_logs.size(), Player.MAX_CARRY, trailer_n, Trailer.MAX_LOGS, drive_tag]


## Phase 0.4 — refresh the overlay a few times a second while visible.
## Called from game._physics_process, in the same order as before the split.
func frame(delta: float) -> void:
    if _debug_overlay:
        _debug_tick += delta
        if _debug_tick >= 0.25:
            _debug_tick = 0.0
            _debug_label.text = debug_stats_text()
    if toast_timer > 0.0:
        toast_timer -= delta
        if toast_timer <= 0.0 and toast_label != null:
            toast_label.visible = false


## Phase 3.5 — show a short service message for three seconds.
func toast(text: String) -> void:
    if toast_label == null:
        return
    toast_label.text = text
    toast_label.visible = true
    toast_timer = 3.0


func toggle_debug() -> void:
    _debug_overlay = not _debug_overlay
    if _debug_label != null:
        _debug_label.visible = _debug_overlay
        if _debug_overlay:
            _debug_label.text = debug_stats_text()


## Phase 0.4 — figures for the F3 overlay and the optional stdout stats.
func debug_stats_text() -> String:
    var chunks := game.terrain.loaded_chunks() if game.terrain != null else 0
    var total := game.terrain.chunks_x * game.terrain.chunks_z if game.terrain != null else 0
    var pos := game.player.global_position if game.player != null else Vector3.ZERO
    var bodies := 0
    if get_tree() != null:
        bodies = count_rigid_bodies(get_tree().get_root())
    return "FPS: %d\nChunks loaded: %d / %d\nRigid bodies: %d\nPlayer: %.1f, %.1f, %.1f" % [
        roundi(Engine.get_frames_per_second()), chunks, total, bodies, pos.x, pos.y, pos.z]


func count_rigid_bodies(node: Node) -> int:
    var n := 1 if node is RigidBody3D else 0
    for child in node.get_children():
        n += count_rigid_bodies(child)
    return n


func print_debug_stats() -> void:
    print("[stats] ", debug_stats_text().replace("\n", "  "))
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
var _mill_panel: PanelContainer            ## Phase 4.1 load sheet
var _mill_title: Label
var _mill_rows: Label
var _mill_hint: Label
var _prompt: Label
var _controls: Label
var _tutorial: Label


## Phase 5.3 — context prompt: one line from interaction saying what is
## possible right now; F1 swaps in the full controls table.
func set_prompt(text: String) -> void:
    if _prompt != null and _prompt.text != text:
        _prompt.text = text


## Phase 5.4 — the first-job checklist line, top centre.
func set_tutorial(text: String) -> void:
    if _tutorial != null:
        _tutorial.text = text
        _tutorial.visible = text != ""


func toggle_controls() -> void:
    if _controls != null:
        _controls.visible = not _controls.visible
var _shop_rows: Label


func build() -> void:
    var layer := CanvasLayer.new()
    game.add_child(layer)
    hud_label = Label.new()
    hud_label.position = Vector2(12, 10)
    style_hud_text(hud_label)
    layer.add_child(hud_label)
    # Phase 5.4 — first-job checklist, top centre
    _tutorial = Label.new()
    _tutorial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _tutorial.anchor_left = 0.5
    _tutorial.anchor_right = 0.5
    _tutorial.offset_left = -300.0
    _tutorial.offset_right = 300.0
    _tutorial.offset_top = 44.0
    _tutorial.offset_bottom = 72.0
    style_hud_text(_tutorial)
    _tutorial.visible = false
    layer.add_child(_tutorial)
    # Phase 5.3 — context prompt replaces the static controls block: one
    # line that tells the player the thing they can do right now. The full
    # table still exists behind F1 for anyone who wants it.
    _prompt = Label.new()
    _prompt.anchor_left = 0.0
    _prompt.anchor_top = 1.0
    _prompt.anchor_right = 0.0
    _prompt.anchor_bottom = 1.0
    _prompt.offset_left = 12.0
    _prompt.offset_top = -64.0
    _prompt.offset_right = 760.0
    _prompt.offset_bottom = -40.0
    style_hud_text(_prompt)
    layer.add_child(_prompt)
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
    help.offset_top = -170.0
    help.offset_right = 760.0
    help.offset_bottom = -68.0
    style_hud_text(help)
    help.visible = false
    layer.add_child(help)
    _controls = help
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
    # Phase 4.1 — sawmill load sheet: species, size and price per log
    _mill_panel = PanelContainer.new()
    _mill_panel.anchor_left = 1.0
    _mill_panel.anchor_top = 0.0
    _mill_panel.offset_left = -340.0
    _mill_panel.offset_right = -16.0
    _mill_panel.offset_top = 180.0
    _mill_panel.offset_bottom = 620.0
    var msb := StyleBoxFlat.new()
    msb.bg_color = Color(0.08, 0.07, 0.06, 0.82)
    msb.set_corner_radius_all(6)
    msb.content_margin_left = 12.0
    msb.content_margin_right = 12.0
    msb.content_margin_top = 10.0
    msb.content_margin_bottom = 10.0
    _mill_panel.add_theme_stylebox_override("panel", msb)
    _mill_panel.visible = false
    var mvb := VBoxContainer.new()
    _mill_panel.add_child(mvb)
    _mill_title = Label.new()
    _mill_title.text = "SAWMILL — LOAD SHEET"
    style_hud_text(_mill_title)
    mvb.add_child(_mill_title)
    _mill_rows = Label.new()
    style_hud_text(_mill_rows)
    mvb.add_child(_mill_rows)
    _mill_hint = Label.new()
    _mill_hint.text = "Roll the trailer into the yard to sell."
    style_hud_text(_mill_hint)
    mvb.add_child(_mill_hint)
    _shop_rows = Label.new()
    style_hud_text(_shop_rows)
    mvb.add_child(_shop_rows)
    layer.add_child(_mill_panel)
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
    var tier_tag := ""
    if game.progression != null:
        tier_tag = "   Tier %d  XP %d/%d" % [int(game.progression.tier),
            int(game.progression.xp), int(game.progression.tier) * 500]
    hud_label.text = "Money: $%d   Carried: %d/%d   Trailer: %d/%d — deliver to the mill%s%s" % [
        game.money, game.player.carried_logs.size(), Player.MAX_CARRY, trailer_n, \
        (game.trailer.max_logs if game.trailer != null else 0), drive_tag, tier_tag]


## Phase 0.4 — refresh the overlay a few times a second while visible.
## Called from game._physics_process, in the same order as before the split.
func frame(delta: float) -> void:
    if _debug_overlay:
        _debug_tick += delta
        if _debug_tick >= 0.25:
            _debug_tick = 0.0
            _debug_label.text = debug_stats_text()
    _update_mill_sheet()
    if toast_timer > 0.0:
        toast_timer -= delta
        if toast_timer <= 0.0 and toast_label != null:
            toast_label.visible = false


## Phase 4.1 — the load sheet follows the player into the mill zone and
## lists every log on the trailer or in hand: species, size, price.
func _update_mill_sheet() -> void:
    if game.economy.player_at_mill() or game.economy.trailer_at_mill():
        _mill_panel.visible = true
        _mill_rows.text = _mill_sheet_text()
        _shop_rows.text = _shop_sheet_text()
    else:
        _mill_panel.visible = false


## Phase 4.2 — shop rows under the load sheet: name, price or status.
func _shop_sheet_text() -> String:
    if game.upgrades == null:
        return ""
    var lines := PackedStringArray()
    lines.append("")
    lines.append("SHOP — press 1 / 2 / 3 to buy")
    var i := 0
    for id in game.upgrades.UPGRADES:
        i += 1
        var u: Dictionary = game.upgrades.UPGRADES[id]
        var status := ""
        if game.upgrades.owns(id):
            status = "OWNED"
        elif game.progression != null \
            and int(game.progression.tier) < int(u["tier"]):
            status = "tier %d" % int(u["tier"])
        else:
            status = "$%d" % int(u["cost"])
        lines.append("%d. %-15s %s" % [i, String(u["name"]), status])
    return "\n".join(lines)


func _mill_sheet_text() -> String:
    var lines := PackedStringArray()
    var total := 0
    var logs: Array = []
    if game.trailer != null:
        logs.append_array(game.trailer.loaded_logs)
    if game.player != null:
        logs.append_array(game.player.carried_logs)
    for log in logs:
        if is_instance_valid(log):
            lines.append("%-6s %4.1f m  $%d" % [
                String(log.species).capitalize(), float(log.length_m),
                int(log.value)])
            total += int(log.value)
    if lines.is_empty():
        lines.append("(empty bed — cut and load some timber)")
    lines.append("")
    lines.append("TOTAL  $%d" % total)
    return "\n".join(lines)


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
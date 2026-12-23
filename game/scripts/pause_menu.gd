extends CanvasLayer
## Phase 5.2 — pause menu: resume, volume + mouse sensitivity, graphics
## detail and key rebinding. Lives on PROCESS_MODE_ALWAYS so it keeps
## working while the world sleeps under get_tree().paused.

signal resumed

var menu_state: Node
var root: VBoxContainer
var vol_slider: HSlider
var sens_slider: HSlider
var quality_buttons := {}
var rebind_action := ""
var rebind_rows := {}


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    menu_state = get_node_or_null("/root/MenuState")
    if menu_state != null:
        menu_state.load_cfg()
    layer = 10
    var shade := ColorRect.new()
    shade.color = Color(0, 0, 0, 0.55)
    shade.set_anchors_preset(Control.PRESET_FULL_RECT)
    add_child(shade)
    root = VBoxContainer.new()
    root.position = Vector2(520, 160)
    root.custom_minimum_size = Vector2(420, 0)
    add_child(root)
    var title := Label.new()
    title.text = "PAUSED"
    root.add_child(title)
    _button("Resume", _resume)
    var vt := Label.new()
    vt.text = "Volume"
    root.add_child(vt)
    vol_slider = _slider(0.0, 1.0, menu_state.master_volume if menu_state != null else 1.0,
        func(v: float) -> void:
            if menu_state != null:
                menu_state.master_volume = v
                menu_state.apply_audio())
    var st := Label.new()
    st.text = "Mouse sensitivity"
    root.add_child(st)
    sens_slider = _slider(0.25, 3.0, menu_state.mouse_sensitivity if menu_state != null else 1.0,
        func(v: float) -> void:
            if menu_state != null:
                menu_state.mouse_sensitivity = v
                _apply_sens())
    var qt := Label.new()
    qt.text = "Graphics (distant terrain detail)"
    root.add_child(qt)
    for q in [["Low", "low"], ["Medium", "medium"], ["High", "high"]]:
        var b := Button.new()
        b.text = String(q[0])
        b.pressed.connect(func(lv: String = q[1]) -> void: _set_quality(lv))
        root.add_child(b)
        quality_buttons[String(q[0])] = b
    var kt := Label.new()
    kt.text = "Keys — click to rebind"
    root.add_child(kt)
    for action in ["move_forward", "move_back", "move_left", "move_right",
            "cut", "toggle_vehicle"]:
        _rebind_row(action)
    _button("Save settings", func() -> void:
        if menu_state != null:
            menu_state.save())
    visible = false


func _button(text: String, cb: Callable) -> void:
    var b := Button.new()
    b.text = text
    b.pressed.connect(cb)
    root.add_child(b)


func _slider(lo: float, hi: float, value: float, cb: Callable) -> HSlider:
    var s := HSlider.new()
    s.min_value = lo
    s.max_value = hi
    s.step = 0.05
    s.value = value
    s.custom_minimum_size = Vector2(200, 0)
    s.value_changed.connect(cb)
    root.add_child(s)
    return s


func _rebind_row(action: String) -> void:
    var row := HBoxContainer.new()
    root.add_child(row)
    var l := Label.new()
    l.text = action
    l.custom_minimum_size = Vector2(160, 0)
    row.add_child(l)
    var b := Button.new()
    b.custom_minimum_size = Vector2(120, 0)
    row.add_child(b)
    rebind_rows[action] = b
    _refresh_rebind(action)
    b.pressed.connect(func() -> void: rebind_action = action)


func _refresh_rebind(action: String) -> void:
    var b: Button = rebind_rows.get(action, null)
    if b == null:
        return
    b.text = "press a key…" if rebind_action == action else _key_name(action)


func _key_name(action: String) -> String:
    var evs := InputMap.action_get_events(action)
    for ev in evs:
        if ev is InputEventKey:
            return OS.get_keycode_string((ev as InputEventKey).physical_keycode)
    return "—"


func _unhandled_input(event: InputEvent) -> void:
    if rebind_action != "" and event is InputEventKey and event.pressed and not event.echo:
        for old in InputMap.action_get_events(rebind_action):
            InputMap.action_erase_event(rebind_action, old)
        var ev := InputEventKey.new()
        ev.physical_keycode = event.physical_keycode
        InputMap.action_add_event(rebind_action, ev)
        _refresh_rebind(rebind_action)
        rebind_action = ""
        get_viewport().set_input_as_handled()
        return
    if visible and event.is_action_pressed("ui_cancel"):
        _resume()
        get_viewport().set_input_as_handled()


func _game() -> Node:
    # the pause menu is added as a child of the game node
    var g := get_parent()
    if g != null and g.has_method("buy_upgrade"):
        return g
    return null


func _apply_sens() -> void:
    var g := _game()
    if g != null and g.interaction != null and menu_state != null:
        g.interaction.mouse_sens = 0.0025 * menu_state.mouse_sensitivity


func _set_quality(level: String) -> void:
    # Phase 7.5 — one owner for the whole preset: mesh, shadows, particles
    var g := _game()
    if g != null and g.has_method("set_quality"):
        g.set_quality(level)


func _resume() -> void:
    visible = false
    get_tree().paused = false
    resumed.emit()


func open() -> void:
    visible = true
    get_tree().paused = true
    if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    _apply_sens()


func close() -> void:
    _resume()

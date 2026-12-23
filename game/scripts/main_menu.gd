extends Control
## Phase 5.1 — main menu: new, continue, load, settings, quit.

var menu_state: Node
var settings_box: VBoxContainer
var vol_slider: HSlider
var sens_slider: HSlider


func _ready() -> void:
    menu_state = get_node_or_null("/root/MenuState")
    if menu_state != null:
        menu_state.load_cfg()
    var root := VBoxContainer.new()
    root.position = Vector2(520, 260)
    root.custom_minimum_size = Vector2(260, 0)
    add_child(root)
    _button(root, "New game", _new_game)
    _button(root, "Continue", _continue)
    _button(root, "Load…", _load_dialog)
    _button(root, "Settings", _toggle_settings)
    _button(root, "Quit", func() -> void: get_tree().quit())
    _build_settings(root)
    settings_box.visible = false


func _button(parent: Control, text: String, cb: Callable) -> void:
    var b := Button.new()
    b.text = text
    b.pressed.connect(cb)
    parent.add_child(b)


func _new_game() -> void:
    if menu_state != null:
        menu_state.continue_request = false
    get_tree().change_scene_to_file("res://scenes/game.tscn")


func _continue() -> void:
    if menu_state == null or not menu_state.has_save():
        return   # nothing saved yet: nothing to continue
    menu_state.continue_request = true
    menu_state.load_path = menu_state.SAVE_PATH
    get_tree().change_scene_to_file("res://scenes/game.tscn")


func _load_dialog() -> void:
    var d := EditorFileDialog.new()
    d.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
    d.access = EditorFileDialog.ACCESS_FILESYSTEM
    add_child(d)
    d.file_selected.connect(func(path: String) -> void:
        if menu_state != null:
            menu_state.continue_request = true
            menu_state.load_path = path
        get_tree().change_scene_to_file("res://scenes/game.tscn"))
    d.popup_centered(Vector2i(640, 420))


func _toggle_settings() -> void:
    settings_box.visible = not settings_box.visible


func _build_settings(parent: Control) -> void:
    settings_box = VBoxContainer.new()
    settings_box.custom_minimum_size = Vector2(260, 0)
    parent.add_child(settings_box)
    var vt := Label.new()
    vt.text = "Settings"
    settings_box.add_child(vt)
    vol_slider = _slider(settings_box, "Volume", 0.0, 1.0, 0.05, 1.0,
        func(v: float) -> void:
            if menu_state != null:
                menu_state.master_volume = v
                menu_state.apply_audio())
    sens_slider = _slider(settings_box, "Mouse sensitivity", 0.25, 3.0, 0.05, 1.0,
        func(v: float) -> void:
            if menu_state != null:
                menu_state.mouse_sensitivity = v)
    var save_b := Button.new()
    save_b.text = "Save settings"
    save_b.pressed.connect(func() -> void:
        if menu_state != null:
            menu_state.save())
    settings_box.add_child(save_b)


func _slider(parent: Control, label: String, lo: float, hi: float,
        step: float, value: float, cb: Callable) -> HSlider:
    var row := HBoxContainer.new()
    parent.add_child(row)
    var l := Label.new()
    l.text = label
    l.custom_minimum_size = Vector2(140, 0)
    row.add_child(l)
    var s := HSlider.new()
    s.min_value = lo
    s.max_value = hi
    s.step = step
    s.value = value
    s.custom_minimum_size = Vector2(90, 0)
    s.value_changed.connect(cb)
    row.add_child(s)
    return s

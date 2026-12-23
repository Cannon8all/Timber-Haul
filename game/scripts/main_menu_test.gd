extends Node
## Phase 5.1 headless test: the menu offers the five doors, settings stick
## (and persist), and Continue stays inert until a save exists. The scene
## swap itself is smoke-tested by booting the real main scene headless.

var menu: Control
var checks := {}
var frames := 0
var vbox: VBoxContainer
var finished := false
var save_stashed := ""   # path while renamed, empty if nothing to stash


func _ready() -> void:
	# a save left over from earlier test runs would make Continue swap the
	# scene mid-test: stash it away for the duration and restore after
	var home := OS.get_user_data_dir()
	var save_path := home + "/save.json"
	if FileAccess.file_exists(save_path):
		save_stashed = save_path + ".testbak"
		DirAccess.rename_absolute(save_path, save_stashed)
	menu = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)


func _physics_process(_delta: float) -> void:
	if finished:
		return
	frames += 1
	if frames == 2:
		var buttons := 0
		for c in menu.get_children():
			if c is VBoxContainer:
				vbox = c
				for b in c.get_children():
					if b is Button:
						buttons += 1
		checks["five_buttons"] = buttons == 5
	elif frames == 6:
		for b in vbox.get_children():
			if b is Button and b.text == "Settings":
				b.pressed.emit()
		checks["settings_toggles"] = menu.settings_box.visible
	elif frames == 10:
		menu.vol_slider.value = 0.5
		menu.sens_slider.value = 2.0
		var ms := get_node("/root/MenuState")
		checks["volume_applied"] = absf(ms.master_volume - 0.5) < 0.001
		checks["sens_applied"] = absf(ms.mouse_sensitivity - 2.0) < 0.001
		ms.save()
		checks["settings_persisted"] = FileAccess.file_exists(ms.CFG)
	elif frames == 14:
		# Continue must honour the save slot: inert with no save, armed
		# with one (this machine may have a save from earlier test runs)
		var ms := get_node("/root/MenuState")
		ms.continue_request = false
		for b in vbox.get_children():
			if b is Button and b.text == "Continue":
				b.pressed.emit()
		checks["continue_respects_save"] = ms.continue_request == ms.has_save()
		_finish()
	else:
		return


func _finish() -> void:
	var passed := true
	for k in checks:
		if not checks[k]:
			passed = false
			print("[menu] FAIL: ", k)
	for k in ["five_buttons", "settings_toggles", "volume_applied",
			"sens_applied", "settings_persisted", "continue_respects_save"]:
		if not checks.has(k):
			passed = false
			print("[menu] FAIL: missing ", k)
	print("[menu] === verdict: ", "PASS" if passed else "FAIL", " ===")
	if save_stashed != "":
		DirAccess.rename_absolute(save_stashed,
			OS.get_user_data_dir() + "/save.json")
	finished = true
	var code := 0 if passed else 1
	get_tree().quit(code)

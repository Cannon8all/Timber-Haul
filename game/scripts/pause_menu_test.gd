extends Node
## Phase 5.2 headless test: ESC pauses, the menu keeps working while the
## world sleeps, sliders and quality land, rebinding swaps a key, and
## resume wakes the world up again.

var game: Node3D
var checks := {}
var frames := 0
var phase := 0


func _ready() -> void:
	# the test keeps driving while the world is paused
	process_mode = Node.PROCESS_MODE_ALWAYS
	var packed := load("res://scenes/game.tscn") as PackedScene
	game = packed.instantiate()
	add_child(game)


func _physics_process(_delta: float) -> void:
	frames += 1
	match phase:
		0:
			if frames >= 30:
				phase = 1
				frames = 0
		1:
			# ESC pauses: world sleeps, menu lives
			if frames == 2:
				_press_key(KEY_ESCAPE)
			elif frames == 6:
				checks["paused"] = get_tree().paused
				checks["menu_visible"] = game.pause_menu.visible
				game.pause_menu.vol_slider.value = 0.4
				game.pause_menu.sens_slider.value = 1.75
				var ms := get_node("/root/MenuState")
				checks["volume_set"] = absf(ms.master_volume - 0.4) < 0.001
				checks["sens_set"] = absf(ms.mouse_sensitivity - 1.75) < 0.001
				checks["sens_applied"] = absf(game.interaction.mouse_sens - 0.0025 * 1.75) < 1e-6
			elif frames == 10:
				game.pause_menu._set_quality("low")
				checks["quality_lands"] = game.terrain.far_mesh_divisions == 48
				# rebind move_left to X; parse_input_event dispatches at
				# end of frame, so the map is only checked next frame
				game.pause_menu.rebind_action = "move_left"
				_press_key(KEY_X)
			elif frames == 14:
				var found := false
				for ev in InputMap.action_get_events("move_left"):
					if ev is InputEventKey and ev.physical_keycode == KEY_X:
						found = true
				checks["rebind_swaps_key"] = found
				game.pause_menu.close()
			elif frames == 18:
				checks["resumed"] = not get_tree().paused \
					and not game.pause_menu.visible
				_press_key(KEY_ESCAPE)
			elif frames == 22:
				# ESC again closes it
				checks["esc_toggles_pause"] = get_tree().paused
				game.pause_menu.close()
				_finish()


func _press_key(key: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = true
	Input.parse_input_event(ev)


func _finish() -> void:
	var passed := true
	for k in checks:
		if not checks[k]:
			passed = false
			print("[pause] FAIL: ", k)
	for k in ["paused", "menu_visible", "volume_set", "sens_set",
			"sens_applied", "quality_lands", "rebind_swaps_key", "resumed",
			"esc_toggles_pause"]:
		if not checks.has(k):
			passed = false
			print("[pause] FAIL: missing ", k)
	print("[pause] === verdict: ", "PASS" if passed else "FAIL", " ===")
	get_tree().quit(0 if passed else 1)

extends Node
## Phase 5.3 headless test: the context prompt names the thing to do —
## goal line in the wild, cutting at a trunk, hitching at the trailer,
## shopping at the mill. The static controls block is gone by default.

var game: Node3D
var checks := {}
var frames := 0
var phase := 0


func _ready() -> void:
	var packed := load("res://scenes/game.tscn") as PackedScene
	game = packed.instantiate()
	add_child(game)


func _physics_process(_delta: float) -> void:
	frames += 1
	match phase:
		0:
			if frames >= 30:
				checks["controls_hidden_by_default"] = not game.hud._controls.visible
				checks["prompt_starts_as_goal"] = game.hud._prompt.text.begins_with("Goal:")
				phase = 1
				frames = 0
		1:
			# beside a standing trunk: cutting prompt
			if frames == 2:
				for t in game.trees:
					if not t.fell:
						game.player.global_position = t.global_position + Vector3(1.4, 0, 0)
						break
			elif frames == 6:
				checks["prompt_cut"] = game.hud._prompt.text.contains("Hold E")
				# at the trailer: hitch prompt
				game.player.global_position = game.trailer.global_position + Vector3(1.6, 0, 0)
			elif frames == 10:
				checks["prompt_hitch"] = game.hud._prompt.text.contains("H —")
				# in the mill yard with an empty trailer: shop prompt
				game.player.global_position = Vector3(game.mill_pos.x, 0, game.mill_pos.y)
			elif frames == 14:
				checks["prompt_shop"] = game.hud._prompt.text.contains("1 / 2 / 3")
				# F1 brings the full table back
				_press_key(KEY_F1)
			elif frames == 18:
				checks["f1_shows_controls"] = game.hud._controls.visible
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
			print("[prompt] FAIL: ", k, " got='", game.hud._prompt.text, "'")
	for k in ["controls_hidden_by_default", "prompt_starts_as_goal", "prompt_cut",
			"prompt_hitch", "prompt_shop", "f1_shows_controls"]:
		if not checks.has(k):
			passed = false
			print("[prompt] FAIL: missing ", k)
	print("[prompt] === verdict: ", "PASS" if passed else "FAIL", " ===")
	get_tree().quit(0 if passed else 1)

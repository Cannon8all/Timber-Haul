extends Node
## Phase 4.1 headless test: the sawmill load sheet opens at the mill and
## lists species, size and price per log; it closes when the player leaves.

var game: Node3D
var checks := {}
var frames := 0
var phase := 0
var sheet := ""


func _ready() -> void:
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
			if frames == 2:
				# stand at the mill with one oak and one birch on the bed
				var mp: Vector2 = game.economy.mill_pos
				var h: float = game.terrain.height_at(mp.x, mp.y)
				game.player.global_position = Vector3(mp.x, h + 1.0, mp.y)
				for spec in ["oak", "birch"]:
					var log := LogProp.new()
					log.species = spec
					log.value = WoodSpecies.log_value(spec)
					game.trailer.add_child(log)
					log.set_length(3.0 if spec == "oak" else 2.2)
					game.trailer.loaded_logs.append(log)
			elif frames >= 6:
				sheet = game.hud._mill_rows.text
				checks["sheet_visible_at_mill"] = game.hud._mill_panel.visible
				checks["sheet_lists_oak"] = sheet.contains("Oak")
				checks["sheet_lists_birch"] = sheet.contains("Birch")
				checks["sheet_lists_price"] = sheet.contains("$45")
				checks["sheet_lists_size"] = sheet.contains("3.0 m")
				checks["sheet_totals"] = sheet.contains("TOTAL  $75")
				print("[mill-screen] ", sheet.replace("\n", " | "))
				phase = 2
				frames = 0
		2:
			if frames == 2:
				game.player.global_position = Vector3(10, game.terrain.height_at(10, 10) + 1.0, 10)
			elif frames >= 6:
				checks["sheet_hides_away_from_mill"] = not game.hud._mill_panel.visible
				_finish()


func _finish() -> void:
	var passed := true
	for k in checks:
		if not checks[k]:
			passed = false
			print("[mill-screen] FAIL: ", k)
	print("[mill-screen] === verdict: ", "PASS" if passed else "FAIL", " ===")
	get_tree().quit(0 if passed else 1)

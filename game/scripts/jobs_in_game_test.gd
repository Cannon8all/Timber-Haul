extends Node
## Phase 4.5 headless test: the jobs board only offers jobs the world can
## see, and world objectives complete them for real money: three delivered
## logs finish the haul, mission_clear finishes the creek.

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
				phase = 1
				frames = 0
		1:
			# three pine logs on the bed, then the mill sells them
			if frames == 2:
				checks["haul_offered"] = game.jobs_board.is_offered("haul_timber")
				checks["creek_offered"] = game.jobs_board.is_offered("clear_creek")
				checks["no_objectiveless_jobs"] = not game.jobs_board.is_offered("log_drive")
				for i in 3:
					var log := LogProp.new()
					log.value = 20
					game.trailer.add_child(log)
					# rest it on the bed, not at the trailer origin: the
					# spill watch drops anything under the bed line
					log.global_position = game.trailer.global_position + \
						Vector3(-0.75 + float(i) * 0.75, 0.9, 0.0)
					game.trailer.loaded_logs.append(log)
			elif frames == 8:
				game.economy.sell_trailer_logs()
			elif frames == 14:
				# $60 of logs plus the $120 haul reward
				checks["haul_completed_by_delivery"] = game.economy.money == 180
				checks["haul_off_board_after"] = not game.jobs_board.is_offered("haul_timber")
				print("[jobs-game] money=%d haul_offered=%s" \
					% [game.economy.money, game.jobs_board.is_offered("haul_timber")])
				phase = 2
				frames = 0
		2:
			# the creek mission finishing closes its contract
			if frames == 2:
				game.mission_clear.completed.emit(90)
			elif frames == 8:
				checks["creek_completed_by_mission"] = game.economy.money == 360
				checks["creek_off_board_after"] = not game.jobs_board.is_offered("clear_creek")
				print("[jobs-game] money=%d" % game.economy.money)
				_finish()


func _finish() -> void:
	var passed := true
	for k in checks:
		if not checks[k]:
			passed = false
			print("[jobs-game] FAIL: ", k)
	for k in ["haul_offered", "creek_offered", "no_objectiveless_jobs",
			"haul_completed_by_delivery", "haul_off_board_after",
			"creek_completed_by_mission", "creek_off_board_after"]:
		if not checks.has(k):
			passed = false
			print("[jobs-game] FAIL: missing ", k)
	print("[jobs-game] === verdict: ", "PASS" if passed else "FAIL", " ===")
	get_tree().quit(0 if passed else 1)

extends Node
## Phase 5.4 headless test: the first job walks the player through the
## whole loop — mark, cut, carry, load, drive, sell — and pays the reward
## into the wallet when the last log sells.

var game: Node3D
var checks := {}
var frames := 0
var phase := 0
var money_at_sale := 0
var first_tree: Node3D


func _ready() -> void:
	var packed := load("res://scenes/game.tscn") as PackedScene
	game = packed.instantiate()
	add_child(game)


func _physics_process(_delta: float) -> void:
	frames += 1
	match phase:
		0:
			if frames >= 30:
				checks["tutorial_shows_step1"] = game.hud._tutorial.text.contains("1/6")
				checks["beacon_starts_at_tree"] = game.first_job.beacon.global_position.distance_to(
					(game.first_job.tree as Node3D).global_position + Vector3(0, 6.5, 0)) < 0.1
				first_tree = game.first_job.tree
				phase = 1
				frames = 0
		1:
			# stand at the marked tree: step advances
			if frames == 2:
				game.player.global_position = first_tree.global_position + Vector3(1.5, 0, 0)
			elif frames == 6:
				checks["step2_at_marked_tree"] = game.first_job.step == 1
				(first_tree as FellingTree).fell = true
			elif frames == 10:
				checks["step3_after_cut"] = game.first_job.step == 2
				var log := LogProp.new()
				log.value = 20
				game.player.add_child(log)
				game.player.carried_logs.append(log)
			elif frames == 14:
				checks["step4_after_carry"] = game.first_job.step == 3
				var log2 := LogProp.new()
				log2.value = 20
				game.trailer.add_child(log2)
				log2.global_position = game.trailer.global_position + Vector3(0, 0.9, 0)
				game.trailer.loaded_logs.append(log2)
			elif frames == 18:
				money_at_sale = game.economy.money
				checks["step5_after_load"] = game.first_job.step == 4
				game.driving = true
				game.player.global_position = game.trailer.global_position + Vector3(0, 1, 0)
				game.trailer.global_position = Vector3(game.mill_pos.x,
					game.terrain.height_at(game.mill_pos.x, game.mill_pos.y) + 1.0,
					game.mill_pos.y)
			elif frames == 26:
				checks["step6_at_mill"] = game.first_job.step == 5
				phase = 2
				frames = 0
		2:
			if frames >= 12:
				checks["job_completed"] = game.first_job.done
				checks["tutorial_says_complete"] = game.hud._tutorial.text.contains("complete")
				checks["beacon_hidden"] = not game.first_job.beacon.visible
				# log value ($20) plus the job reward ($50)
				checks["reward_paid"] = game.economy.money == money_at_sale + 70
				print("[job] money=%d (was %d) step=%d" \
					% [game.economy.money, money_at_sale, game.first_job.step])
				_finish()


func _finish() -> void:
	var passed := true
	for k in checks:
		if not checks[k]:
			passed = false
			print("[job] FAIL: ", k)
	for k in ["tutorial_shows_step1", "beacon_starts_at_tree", "step2_at_marked_tree",
			"step3_after_cut", "step4_after_carry", "step5_after_load",
			"step6_at_mill", "job_completed", "tutorial_says_complete",
			"beacon_hidden", "reward_paid"]:
		if not checks.has(k):
			passed = false
			print("[job] FAIL: missing ", k)
	print("[job] === verdict: ", "PASS" if passed else "FAIL", " ===")
	get_tree().quit(0 if passed else 1)

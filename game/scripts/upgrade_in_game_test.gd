extends Node
## Phase 4.2/4.3 headless test: the shop lives in the live game — buying at
## the mill deducts money, widens the bed, speeds the saw and the engine,
## tier gates refuse early buys, and walking away from the mill closes it.

var game: Node3D
var checks := {}
var frames := 0
var phase := 0
var shop_text := ""
var phase_xp0 := 0
var phase_money0 := 0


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
				game.economy.money = 1000
				var mp: Vector2 = game.economy.mill_pos
				var h: float = game.terrain.height_at(mp.x, mp.y)
				game.player.global_position = Vector3(mp.x, h + 1.0, mp.y)
			elif frames == 6:
				checks["trailer_bought"] = game.buy_upgrade("trailer")
				checks["trailer_money"] = game.economy.money == 700
				checks["bed_widened"] = game.trailer.max_logs == 4 \
					and game.trailer.log_slots.size() == 4
				checks["saw_bought"] = game.buy_upgrade("saw")
				checks["saw_faster"] = absf(game.player.cut_seconds - 1.6 / 1.5) < 0.01
				checks["engine_tier_gated"] = not game.buy_upgrade("engine")
				print("[upg] money=%d bed=%d saw=%.2f" \
					% [game.economy.money, game.trailer.max_logs,
					   game.player.cut_seconds])
				phase = 2
				frames = 0
		2:
			# the shop label refreshes one physics tick after the buy
			if frames == 2:
				shop_text = game.hud._shop_rows.text
				checks["shop_lists_trailer_owned"] = shop_text.contains("OWNED")
				checks["shop_lists_engine_tier"] = shop_text.contains("tier 2")
				print("[upg] shop: ", shop_text.replace("\n", " | "))
				game.economy.money = 1000
				game.progression.add_xp(500)
			elif frames == 6:
				phase = 3
				frames = 0
		3:
			# tier 2 reached: the engine becomes buyable
			if frames == 6:
				checks["engine_bought_after_tier"] = game.buy_upgrade("engine")
				checks["engine_power"] = absf(game.tractor.engine_power - 7000.0 * 1.5) < 1.0
				print("[upg] tier=%d engine=%.0f" \
					% [game.progression.tier, game.tractor.engine_power])
				phase = 4
				frames = 0
		4:
			# away from the mill the shop refuses to transact
			if frames == 2:
				game.player.global_position = Vector3(10, game.terrain.height_at(10, 10) + 1.0, 10)
			elif frames == 6:
				var before: int = game.economy.money
				checks["shop_closed_away"] = not game.buy_upgrade("saw") \
					and game.economy.money == before
				checks["panel_hidden_away"] = not game.hud._mill_panel.visible
				phase = 5
				frames = 0
		5:
			# Phase 4.4 — selling at the mill earns XP alongside money
			if frames == 2:
				var mp: Vector2 = game.economy.mill_pos
				var h: float = game.terrain.height_at(mp.x, mp.y)
				game.player.global_position = Vector3(mp.x, h + 1.0, mp.y)
				phase_xp0 = int(game.progression.xp)
				phase_money0 = game.economy.money
				var log := LogProp.new()
				log.species = "oak"
				log.value = 45
				game.trailer.add_child(log)
				game.trailer.loaded_logs.append(log)
			elif frames == 8:
				game.economy.sell_trailer_logs()
			elif frames == 12:
				checks["xp_from_sales"] = int(game.progression.xp) == phase_xp0 + 4
				checks["money_from_sales"] = game.economy.money == phase_money0 + 45
				print("[upg] xp=%d money=%d" \
					% [int(game.progression.xp), game.economy.money])
				_finish()


func _finish() -> void:
	var passed := true
	for k in checks:
		if not checks[k]:
			passed = false
			print("[upg] FAIL: ", k)
	for k in ["trailer_bought", "trailer_money", "bed_widened", "saw_bought",
			"saw_faster", "engine_tier_gated", "shop_lists_trailer_owned",
			"shop_lists_engine_tier", "engine_bought_after_tier",
			"engine_power", "shop_closed_away", "panel_hidden_away",
			"xp_from_sales", "money_from_sales"]:
		if not checks.has(k):
			passed = false
			print("[upg] FAIL: missing ", k)
	print("[upg] === verdict: ", "PASS" if passed else "FAIL", " ===")
	get_tree().quit(0 if passed else 1)

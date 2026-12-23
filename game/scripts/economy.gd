class_name TimberEconomy
extends Node
## Phase 1.1 — the money loop, split out of game.gd (no behavior change).
## Owns money, world logs, the mill zone and every payout path. (Phase 1.2
## makes this the ONLY owner of money in the game.)

const LOG_VALUE := 25                   ## $ per log delivered to the mill

var game: TimberGame

var money := 0
var logs: Array[LogProp] = []           ## world logs (carried ones stay here too)
var mill_zone: Area3D
var mill_pos := Vector2(545, 790)       ## MAP.md: sawmill, lowest ground

signal money_changed(amount: int)


## M1.5 missions pay out through here.
func on_mission_completed(reward: int) -> void:
    money += reward
    money_changed.emit(money)
    # Phase 4.4 — money earned from work is also progression
    if game.progression != null:
        game.progression.earn_money(reward)
    game.hud.update()


## A winch failure (truck slid away) costs a recovery fee — failure always
## has a price, but the mission stays recoverable (GDD: no softlocks).
func on_mission_setback(_reason: String) -> void:
    money -= MissionWinch.RECOVERY_FEE
    money_changed.emit(money)
    game.hud.update()


## Position-based mill check (the trailer is a Node3D now, not a physics body).
func trailer_at_mill() -> bool:
    if game.trailer == null or mill_zone == null:
        return false
    var tp := game.trailer.global_position
    var mp := mill_zone.global_position
    return abs(tp.x - mp.x) < 3.5 and abs(tp.z - mp.z) < 3.5


## Phase 4.1 — the same box check for the player, so the sawmill load
## sheet can open while standing at the mill.
func player_at_mill() -> bool:
    if game.player == null or mill_zone == null:
        return false
    var pp := game.player.global_position
    var mp := mill_zone.global_position
    return abs(pp.x - mp.x) < 3.5 and abs(pp.z - mp.z) < 3.5


## Sell everything on the trailer when it rolls into the mill zone.
func sell_trailer_logs() -> void:
    var count := game.trailer.loaded_logs.size()
    var total := 0
    for log in game.trailer.loaded_logs:
        if is_instance_valid(log):
            total += log.value
            log.queue_free()
    game.trailer.loaded_logs.clear()
    money += total
    money_changed.emit(money)
    # Phase 4.4 — hauling counts toward the next tier
    if game.progression != null:
        game.progression.earn_money(total)
    # Phase 4.5 — delivered logs feed the haul job
    if game.jobs_board != null:
        game.jobs_board.report_logs_delivered(count)
    # Phase 8.1 — in co-op the delivered haul also feeds the shared pool
    if game.coop_active() and count > 0:
        game.coop_haul(count)
    print("[game] trailer delivered %d log(s) for $%d — balance $%d" % [count, total, money])
    game.hud.update()


## Sell everything the player is carrying when they step into the mill zone.
func deliver_carried() -> void:
    var delivered := game.player.carried_logs.size()
    if delivered == 0:
        return
    var total := 0
    for log in game.player.carried_logs:
        if is_instance_valid(log):
            total += log.value
            log.queue_free()  # removes it from the carry point too
    game.player.carried_logs.clear()
    game.player.logs_changed.emit(0)
    money += total
    # Phase 4.4 — carrying timber counts too
    if game.progression != null:
        game.progression.earn_money(total)
    # Phase 4.5 — carried logs count toward the haul job as well
    if game.jobs_board != null:
        game.jobs_board.report_logs_delivered(delivered)
    money_changed.emit(money)
    print("[game] delivered %d log(s) for $%d — balance $%d" % [delivered, total, money])


## Phase 2.6 — logs no longer spawn by themselves: a felled trunk is bucked
## where the player chooses (FellingTree.buck_cut), so this stays empty.
func on_tree_felled(_tree: FellingTree) -> void:
    pass
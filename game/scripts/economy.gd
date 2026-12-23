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
var mill_pos := Vector2(27, 27)         ## valley corner, lowest ground

signal money_changed(amount: int)


## M1.5 missions pay out through here.
func on_mission_completed(reward: int) -> void:
    money += reward
    money_changed.emit(money)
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
    money_changed.emit(money)
    print("[game] delivered %d log(s) for $%d — balance $%d" % [delivered, total, money])


## A felled tree yields 2-3 logs scattered along its fall direction.
func on_tree_felled(tree: FellingTree) -> void:
    var dir := Vector3.ZERO
    if tree.bodies.size() > 0:
        dir = tree.bodies[tree.bodies.size() - 1].global_position - tree.global_position
        dir.y = 0.0
    if dir.length_squared() < 0.01:
        dir = Vector3.FORWARD
    dir = dir.normalized()
    var n := 2 + randi() % 2
    for i in n:
        var log := LogProp.new()
        log.value = LOG_VALUE
        game.add_child(log)
        var along := 1.5 + float(i) * 1.3
        var lateral := randf_range(-0.7, 0.7)
        var p := tree.global_position + dir * along + Vector3(-dir.z, 0, dir.x) * lateral
        p.y = game.terrain.height_at(p.x, p.z) + 0.35
        log.global_position = p
        logs.append(log)
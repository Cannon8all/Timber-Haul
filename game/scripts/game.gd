class_name TimberGame
extends Node3D
## M1 vertical-slice orchestrator: one hill, a stand of trees, the player,
## and the mill sell loop. (Tractor, missions and weather layer on later.)
##
## Phase 1.1: the logic now lives in world.gd (construction), economy.gd
## (money loop), hud.gd (display + F3 overlay), save_system.gd (save/load)
## and interaction.gd (driving, trailer, missions, mouse look). This file
## keeps the shared state, wires the subsystems and delegates, so every
## existing caller (tests, missions, save data) keeps working unchanged.

@export var tree_count := 6

var terrain: VoxelTerrain
var trees: Array[FellingTree] = []
## Phase 2.1 — forest as data: scatter spots, stable tree IDs, regions.
var forest: TimberForest
var player: Player
var camera: Camera3D
var tractor: Tractor
var trailer: Trailer

## Driving (T key): the player hops into the tractor, tows the trailer and
## wrecks the grass into a dirt trail wherever the wheels go.
var driving := false

## M1.5 side missions
var mission_winch: MissionWinch
var mission_clear: MissionClear
var mission_rush: MissionRush

## Phase 1.1 subsystems
var world: TimberWorld
var economy: TimberEconomy
var hud: TimberHud
var save_system: TimberSaveSystem
var interaction: TimberInteraction

## Economy state lives in economy.gd now. Forwarding properties keep the
## old API (game.money, game.logs, game.mill_zone, game.mill_pos,
## game.hud_label, game.LOG_VALUE) working for tests and other scripts.
var money: int:
    get: return economy.money
    set(value): economy.money = value
var logs: Array[LogProp]:
    get: return economy.logs
var mill_zone: Area3D:
    get: return economy.mill_zone
var mill_pos: Vector2:
    get: return economy.mill_pos
var hud_label: Label:
    get: return hud.hud_label
const LOG_VALUE := TimberEconomy.LOG_VALUE
signal money_changed(amount: int)

@export var forest_tree_count := 520    ## (legacy) kept for save-compat; scatter is density-driven now


func _ready() -> void:
    world = TimberWorld.new()
    world.game = self
    add_child(world)
    economy = TimberEconomy.new()
    economy.game = self
    add_child(economy)
    hud = TimberHud.new()
    hud.game = self
    add_child(hud)
    save_system = TimberSaveSystem.new()
    save_system.game = self
    add_child(save_system)
    interaction = TimberInteraction.new()
    interaction.game = self
    add_child(interaction)
    world.build_terrain()
    world.build_environment()
    world.build_walls()
    world.spawn_trees()
    world.spawn_player()
    terrain.streaming_center = player.global_position   # Phase 1.4 streaming focus
    world.spawn_camera()
    world.spawn_tractor_and_trailer()
    world.build_mill()
    world.build_shack()
    world.spawn_forest()
    world.build_backdrop()
    hud.build()
    _spawn_missions()
    for t in trees:
        t.felled.connect(_on_tree_felled)
    # economy is the source of truth for money now; relay it so external
    # listeners keep seeing game.money_changed.
    economy.money_changed.connect(func(amount: int) -> void: money_changed.emit(amount))
    # Phase 0.4 — opt-in stdout stats for perf baselines: TIMBER_DEBUG_STATS=1
    # prints the overlay figures every 2 s during a normal run.
    if OS.get_environment("TIMBER_DEBUG_STATS") == "1":
        var stats_timer := Timer.new()
        stats_timer.wait_time = 2.0
        stats_timer.timeout.connect(hud.print_debug_stats)
        add_child(stats_timer)
        stats_timer.start()


## M1.5: the three side missions. Each is self-contained; they report back
## through `completed(reward)` and the game pays out + refreshes the HUD.
func _spawn_missions() -> void:
    mission_winch = MissionWinch.new()
    mission_winch.terrain = terrain
    add_child(mission_winch)
    mission_clear = MissionClear.new()
    mission_clear.terrain = terrain
    add_child(mission_clear)
    mission_rush = MissionRush.new()
    mission_rush.terrain = terrain
    add_child(mission_rush)
    for m in [mission_winch, mission_clear, mission_rush]:
        m.completed.connect(economy.on_mission_completed)
    mission_winch.setback.connect(economy.on_mission_setback)


# =====================================================================
# Delegators — keep the pre-split API (tests and other scripts call these)
# =====================================================================

func save_game(path: String = TimberSaveSystem.SAVE_PATH) -> bool:
    return save_system.save_game(path)


func load_game(path: String = TimberSaveSystem.SAVE_PATH) -> bool:
    return save_system.load_game(path)


func collect_state() -> Dictionary:
    return save_system.collect_state()


func _on_tree_felled(tree: FellingTree) -> void:
    economy.on_tree_felled(tree)


func _on_mission_completed(reward: int) -> void:
    economy.on_mission_completed(reward)


func _on_mission_setback(reason: String) -> void:
    economy.on_mission_setback(reason)


func _sell_trailer_logs() -> void:
    economy.sell_trailer_logs()


func _deliver_carried() -> void:
    economy.deliver_carried()


func _toggle_driving() -> void:
    interaction.toggle_driving()


func _try_load_trailer() -> bool:
    return interaction.try_load_trailer()


func _try_unload_trailer() -> bool:
    return interaction.try_unload_trailer()


func _wheel_trample() -> void:
    interaction.wheel_trample()


func _update_mission_interactions() -> void:
    interaction.update_mission_interactions()


func _update_trailer_follow(delta: float) -> void:
    interaction.update_trailer_follow(delta)


func _trailer_at_mill() -> bool:
    return economy.trailer_at_mill()


func _update_hud() -> void:
    hud.update()


func _physics_process(delta: float) -> void:
    # Phase 1.4/3.1 — chunk streaming follows the player AND the tractor
    # (two focus centers) so the rig never parks or drives onto collision-less
    # chunks; terrain._process does the load/unload against these.
    if terrain != null and player != null:
        terrain.streaming_center = player.global_position
        terrain.streaming_center_b = tractor.global_position \
            if tractor != null else Vector3.INF
    world.update_tree_swaps()
    interaction.frame(delta)
    hud.frame(delta)


## Mouse look + save/load hotkeys. Mouse handling lives in interaction.gd;
## this router keeps the original event order.
func _unhandled_input(event: InputEvent) -> void:
    interaction.look_input(event)
    if event.is_action_pressed("save_game"):
        save_game()
    elif event.is_action_pressed("load_game"):
        load_game()
    elif event is InputEventKey and event.pressed and event.keycode == KEY_F3:
        hud.toggle_debug()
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
var seasons: Node          # Phase 6.4 — season baseline for the weather
var weather: Weather       # Phase 6.4 — rain, soak and dry-out
var map_overlay: MapOverlay   # Phase 6.5 — the valley on a screen (M)
var compass: Compass           # Phase 6.5 — bearing strip at the top
var sounds: Sounds              # Phase 7.3 — synthesised sound, no files
var effects: Effects            # Phase 7.4 — sawdust, mud spray, leaves
var sun: DirectionalLight3D     # Phase 7.5 — the presets switch its shadows
# Phase 8.1 — co-op: the host owns the session, joiners dial in
var coop_peer: ENetMultiplayerPeer = null
var coop_session: Node = null
var coop_peer_to_coop := {}
var coop_client_ip := ""
var shared_wood_total := 0
var _coop_retry := 0.0
var remote_marks := {}            # co-op pid -> marker node (Phase 8.2)
var coop_my_pid := 0
var _coop_send := 0.0
var trees: Array[FellingTree] = []
## Phase 2.1 — forest as data: scatter spots, stable tree IDs, regions.
var forest: TimberForest
var player: Player
var camera: Camera3D
var tractor: Tractor
var trailer: Trailer
## Phase 3.2/3.5 — the hinge between tractor and trailer; null while
## unhitched. Recreated by make_hitch() once both bodies are in place.
var hitch: HingeJoint3D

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
## Phase 4.2 — the economy trio, live in the main game (valley_world_test
## proved the wiring; game.gd owns it now).
var progression: Node
var upgrades: Node
var jobs_board: Node
## Phase 5.2 — pause menu overlay (PROCESS_MODE_ALWAYS, see pause_menu.gd)
var pause_menu: CanvasLayer
## Phase 5.4 — the guided first job (see first_job.gd)
var first_job: Node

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
    progression = Node.new()
    progression.set_script(load("res://scripts/progression.gd"))
    upgrades = Node.new()
    upgrades.set_script(load("res://scripts/upgrades.gd"))
    upgrades.bind_wallet(economy)
    jobs_board = Node.new()
    jobs_board.set_script(load("res://scripts/jobs_board.gd"))
    jobs_board.bind_progression(progression)
    add_child(progression)
    add_child(upgrades)
    add_child(jobs_board)
    pause_menu = load("res://scripts/pause_menu.gd").new()
    add_child(pause_menu)
    first_job = load("res://scripts/first_job.gd").new()
    first_job.game = self
    add_child(first_job)
    world.build_terrain()
    world.build_river_water()   # Phase 6.3: water, floating log, jam
    world.build_environment()
    world.build_walls()
    world.spawn_trees()
    world.spawn_player()
    terrain.streaming_center = player.global_position   # Phase 1.4 streaming focus
    world.spawn_camera()
    # Phase 6.4 — seasons set the wetness baseline, weather pushes above it
    seasons = Node.new()
    seasons.set_script(load("res://scripts/seasons.gd"))
    add_child(seasons)
    seasons.bind(terrain)
    weather = Weather.new()
    add_child(weather)
    weather.bind(terrain)
    weather.make_particles()
    weather.follow(camera)
    var season_script: GDScript = load("res://scripts/seasons.gd")
    weather.set_base_wetness(season_script.SEASON_WETNESS[seasons.season])
    seasons.season_changed.connect(func(s: String) -> void:
            weather.set_base_wetness(season_script.SEASON_WETNESS[s]))
    weather.auto_cycle = true
    world.spawn_tractor_and_trailer()
    # Phase 7.3 — sound last: the engine note rides the tractor, the thud
    # rides the trailer, the creak and crash ride the player's cut
    sounds = Sounds.new()
    add_child(sounds)
    sounds.bind(self)
    if trailer != null:
        trailer.log_loaded.connect(func(_l) -> void: sounds.thud_play())
    # Phase 7.4 — the effects bed: sawdust, mud spray, falling leaves
    effects = Effects.new()
    add_child(effects)
    effects.bind(self)
    # Phase 8.1 — co-op, after everything a co-op peer could ask about
    _coop_setup()
    world.build_mill()
    world.build_shack()
    world.spawn_forest()
    world.build_backdrop()
    hud.build()
    # Phase 6.5 — the map and the compass, both reading the live world
    map_overlay = MapOverlay.new()
    map_overlay.game = self
    add_child(map_overlay)
    compass = Compass.new()
    compass.game = self
    add_child(compass)
    _spawn_missions()
    for t in trees:
        t.felled.connect(_on_tree_felled)
    # economy is the source of truth for money now; relay it so external
    # listeners keep seeing game.money_changed.
    economy.money_changed.connect(func(amount: int) -> void: money_changed.emit(amount))
    # Phase 5.1 — the menu hands over settings and a continue request;
    # this runs last so the world, player and interaction all exist before
    # a save overwrites them.
    var menu_state := get_node_or_null("/root/MenuState")
    if menu_state != null:
        menu_state.load_cfg()
        menu_state.apply_audio()
        if interaction != null:
            interaction.mouse_sens = 0.0025 * menu_state.mouse_sensitivity
        if menu_state.continue_request:
            menu_state.continue_request = false
            save_system.load_game(menu_state.load_path)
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
    # Phase 4.5 — the jobs board pays through the wallet, and its two
    # world objectives report back: the creek from mission_clear, the
    # haul from the mill's delivered-log count (economy reports those).
    jobs_board.objective_completed.connect(
        func(_id: String, reward: int) -> void: economy.on_mission_completed(reward))
    mission_clear.completed.connect(func(_r: int) -> void:
        jobs_board.report_creek_cleared())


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
    if sounds != null:
        sounds.crash_play()   # Phase 7.3: the crash ends the fall
    if effects != null and tree != null:
        effects.burst_sawdust(tree.global_position + Vector3(0, 2.0, 0))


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
    _coop_reconnect(delta)   # Phase 8.4 — retry a dropped connection
    _coop_send_position(delta)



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


## Phase 8.2 — presence first: every 0.2 s the local logger sends where it
## stands; clients ask the host to relay, the host tells everyone.
func _coop_send_position(delta: float) -> void:
    if not coop_active() or multiplayer.multiplayer_peer == null:
        return
    if multiplayer.multiplayer_peer.get_connection_status() \
            != MultiplayerPeer.CONNECTION_CONNECTED:
        return
    _coop_send += delta
    if _coop_send < 0.2 or player == null:
        return
    _coop_send = 0.0
    var p := player.global_position
    if coop_session != null:
        for peer_id in coop_peer_to_coop:
            if int(peer_id) != 1:
                coop_player_show.rpc_id(int(peer_id), coop_my_pid, p.x, p.y, p.z)
    elif coop_client_ip != "":
        coop_player_pos.rpc_id(1, p.x, p.y, p.z)


@rpc("any_peer")
func coop_player_pos(x: float, y: float, z: float) -> void:
    var sender := multiplayer.get_remote_sender_id()
    if not coop_peer_to_coop.has(sender):
        return
    var pid := int(coop_peer_to_coop[sender])
    _coop_show(pid, x, y, z)
    for peer_id in coop_peer_to_coop:
        # skip the sender (it knows where it is) and ourselves (we already
        # show locally, and an RPC to yourself is not allowed)
        if int(peer_id) != sender and int(peer_id) != 1:
            coop_player_show.rpc_id(int(peer_id), pid, x, y, z)


@rpc("any_peer")
func coop_player_show(pid: int, x: float, y: float, z: float) -> void:
    _coop_show(pid, x, y, z)


## A remote logger: one flat-shaded box, because a co-op partner you can
## see is worth more than a name in a list.
func _coop_show(pid: int, x: float, y: float, z: float) -> void:
    if not remote_marks.has(pid):
        var mark := MeshInstance3D.new()
        var bm := BoxMesh.new()
        bm.size = Vector3(0.5, 1.6, 0.35)
        mark.mesh = bm
        var mat := StandardMaterial3D.new()
        mat.albedo_color = Color(0.85, 0.30, 0.25)
        mat.roughness = 0.9
        mark.material_override = mat
        add_child(mark)
        remote_marks[pid] = mark
        print("[coop] mark for pid=", pid, " on peer ", multiplayer.get_unique_id())
    remote_marks[pid].global_position = Vector3(x, y + 0.9, z)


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
    elif event is InputEventKey and event.pressed and not event.echo:
        match event.keycode:
            KEY_H:
                toggle_hitch()
            KEY_R:
                flip_recover()
            KEY_B:
                tow_home()
            KEY_1:
                buy_upgrade("trailer")
            KEY_2:
                buy_upgrade("engine")
            KEY_3:
                buy_upgrade("saw")
            KEY_F1:
                if hud != null:
                    hud.toggle_controls()
            KEY_M:
                if map_overlay != null and pause_menu != null \
                        and not pause_menu.visible:
                    map_overlay.toggle()
            KEY_ESCAPE:
                if pause_menu != null:
                    if pause_menu.visible:
                        pause_menu.close()
                    else:
                        pause_menu.open()


## Phase 4.2 — the shop only lives at the mill: keys 1/2/3 buy the rows
## the load sheet shows (trailer, engine, saw).
func buy_upgrade(id: String) -> bool:
    if upgrades == null or not economy.player_at_mill():
        return false
    if not upgrades.can_buy(id):
        hud.toast("Can't buy that yet — check the tier and the wallet.")
        return false
    upgrades.buy(id)
    hud.toast("Bought %s." % String(upgrades.UPGRADES[id]["name"]))
    apply_upgrade(id)
    return true


## Phase 4.3 — push a purchased upgrade into the live rig.
func apply_upgrade(id: String) -> void:
    match id:
        "trailer":
            if trailer != null:
                trailer.max_logs = upgrades.trailer_capacity()
                trailer.resize_slots()
        "engine":
            if tractor != null:
                tractor.engine_power = Tractor.BASE_ENGINE_POWER \
                    * upgrades.tractor_power()
        "saw":
            if player != null:
                player.cut_seconds = Player.BASE_CUT_SECONDS \
                    / upgrades.saw_speed()


## Phase 3.5 — (re)create the hinge between tractor and trailer. The anchor
## is world-space at creation, so this only makes sense once both bodies
## sit where they should.
func make_hitch() -> void:
    if hitch != null and is_instance_valid(hitch):
        return
    hitch = HingeJoint3D.new()
    hitch.node_a = tractor.get_path()
    hitch.node_b = trailer.get_path()
    hitch.position = (tractor.global_position + trailer.global_position) * 0.5 \
        + Vector3(0, 0.35, 0)
    hitch.rotation_degrees = Vector3(-90, 0, 0)
    hitch.set("angular_limit/enable", true)
    hitch.set("angular_limit/lower", -0.8)
    hitch.set("angular_limit/upper", 0.8)
    add_child(hitch)


## Phase 3.5 — H: connect or disconnect the trailer at the hitch.
func toggle_hitch() -> void:
    if trailer == null:
        return
    if player.global_position.distance_to(trailer.global_position) > 4.0:
        hud.toast("Walk closer to the trailer to work the hitch.")
        return
    if hitch != null and is_instance_valid(hitch):
        remove_child(hitch)
        hitch.free()
        hitch = null
        hud.toast("Trailer unhitched.")
        print("[game] trailer unhitched")
    else:
        make_hitch()
        hud.toast("Trailer hitched.")
        print("[game] trailer hitched")


## Phase 3.5 — R: free manual flip recovery. Rotates the rig's up axis back
## to world up with a pure torque couple; the hinge drags a hitched trailer
## along, so only the tractor needs the impulse while hitched.
func flip_recover() -> void:
    var fixed := _right_up(tractor)
    if hitch == null or not is_instance_valid(hitch):
        _right_up(trailer)
    hud.toast("Rig righted." if fixed else "Already upright.")


func _right_up(body: RigidBody3D) -> bool:
    if body == null or not is_instance_valid(body):
        return false
    var up: Vector3 = body.global_transform.basis.y
    if up.dot(Vector3.UP) > 0.95:
        return false
    body.angular_velocity = Vector3.ZERO
    body.linear_velocity = Vector3.ZERO
    # rotate the whole basis about the world axis that maps the current up
    # onto world up; a plain cross product degenerates when the rig is
    # exactly on its roof, so fall back to the body's own right axis
    var axis := up.cross(Vector3.UP)
    if axis.length() < 0.05:
        axis = body.global_transform.basis.x.cross(Vector3.UP)
    if axis.length() < 0.05:
        axis = Vector3.RIGHT
    axis = axis.normalized()
    var angle := up.angle_to(Vector3.UP)
    var rot := Basis(axis, angle) * body.global_transform.basis
    var pos := body.global_position
    pos.y += 0.2   # clear the roof it was resting on
    body.global_transform = Transform3D(rot, pos)
    return true


## Phase 3.5 — B: paid tow home. The rig and its load are placed upright at
## the mill yard for $30; a hitched trailer stays hitched, an unhitched one
## gets re-hooked on arrival.
const TOW_FEE := 30


func tow_home() -> void:
    if economy.money < TOW_FEE:
        hud.toast("Not enough cash for the tow home ($%d)." % TOW_FEE)
        return
    economy.money -= TOW_FEE
    var h: float = terrain.height_at(economy.mill_pos.x, economy.mill_pos.y)
    var before: Vector3 = trailer.global_position
    var yaw := tractor.global_rotation.y
    tractor.global_position = Vector3(economy.mill_pos.x, h + 0.7, economy.mill_pos.y)
    tractor.global_rotation = Vector3(0, yaw, 0)
    tractor.linear_velocity = Vector3.ZERO
    tractor.angular_velocity = Vector3.ZERO
    var fwd := -tractor.global_transform.basis.z
    trailer.global_position = tractor.global_position - fwd * 3.15
    trailer.global_position.y = h + 0.7
    trailer.global_rotation = Vector3(0, yaw, 0)
    trailer.linear_velocity = Vector3.ZERO
    trailer.angular_velocity = Vector3.ZERO
    var delta: Vector3 = trailer.global_position - before
    for log in trailer.loaded_logs:
        if is_instance_valid(log):
            log.global_position += delta
    if hitch == null or not is_instance_valid(hitch):
        make_hitch()
    hud.toast("Towed home for $%d." % TOW_FEE)
    print("[game] tow home for $%d" % TOW_FEE)

## Phase 7.5 — the graphics presets move the far mesh, the shadows and the
## particle density together, so "low" really is cheap everywhere.
func set_quality(level: String) -> void:
    var divisions := 80
    var shadows := true
    var particles := 1.0
    match level:
        "low":
            divisions = 48
            shadows = false
            particles = 0.4
        "medium":
            divisions = 80
        "high":
            divisions = 125
    if terrain != null:
        terrain.far_mesh_divisions = divisions
        terrain.rebuild_far()
    if sun != null:
        sun.shadow_enabled = shadows
    if effects != null:
        effects.set_particle_scale(particles)


## Phase 8.1 — pick the co-op mode: the TIMBER_COOP env var for tests and
## servers, the menu's choice for players.
func _coop_setup() -> void:
    var mode := OS.get_environment("TIMBER_COOP")
    if mode == "":
        var mm := load("res://scripts/main_menu.gd")
        if mm.coop_host:
            mode = "host"
        elif String(mm.coop_join) != "":
            mode = "join:" + String(mm.coop_join)
    if mode == "host":
        _coop_host()
    elif mode.begins_with("join:"):
        _coop_client(mode.substr(5))


func _coop_host() -> void:
    coop_peer = ENetMultiplayerPeer.new()
    var err := coop_peer.create_server(7777)
    if err != OK:
        print("[coop] HOST failed err=", err)
        return
    multiplayer.multiplayer_peer = coop_peer
    coop_session = Node.new()
    coop_session.set_script(load("res://scripts/coop_session.gd"))
    add_child(coop_session)
    coop_my_pid = int(coop_session.join("Host"))
    coop_peer_to_coop[1] = coop_my_pid
    multiplayer.peer_disconnected.connect(_coop_peer_left)
    print("[coop] HOST_LISTENING port=7777")


func _coop_client(ip: String) -> void:
    coop_client_ip = ip
    _coop_connect()


func _coop_connect() -> void:
    coop_peer = ENetMultiplayerPeer.new()
    var err := coop_peer.create_client(coop_client_ip, 7777)
    if err != OK:
        print("[coop] CLIENT connect failed err=", err)
        return
    multiplayer.multiplayer_peer = coop_peer
    multiplayer.connected_to_server.connect(_coop_joined, CONNECT_ONE_SHOT)


func _coop_joined() -> void:
    coop_request_join.rpc_id(1, "Hauler")
    print("[coop] CLIENT joined host at ", coop_client_ip)
    # test hook: haul once right after joining so the shared total flows
    var haul := OS.get_environment("TIMBER_COOP_HAUL")
    if haul != "":
        coop_haul(int(haul))


## Phase 8.4 — a dropped connection retries on its own, no menu diving.
func _coop_reconnect(delta: float) -> void:
    if coop_client_ip == "" or coop_client_ip == null:
        return
    var online := coop_peer != null and coop_peer.get_connection_status() \
            == MultiplayerPeer.CONNECTION_CONNECTED
    if online:
        _coop_retry = 0.0
        return
    _coop_retry += delta
    if _coop_retry > 3.0:
        _coop_retry = 0.0
        print("[coop] CLIENT reconnecting")
        _coop_connect()




## True when this game is playing in a co-op session, host or client.
func coop_active() -> bool:
    if coop_session != null:
        return true
    return coop_client_ip != ""


## One haul into the shared pool: the host applies it and pushes the new
## total, a client asks the host to apply it.
func coop_haul(amount: int) -> void:
    if coop_session != null:
        var pid := int(coop_session.player_count())
        if coop_session.players.has(1):
            pid = 1
        coop_session.haul_wood(pid, amount)
        coop_wood_sync.rpc(int(coop_session.shared_wood))
    elif coop_client_ip != "":
        coop_request_haul.rpc_id(1, amount)


@rpc("any_peer")
func coop_request_join(player_name: String) -> void:
    var sender := multiplayer.get_remote_sender_id()
    var pid := int(coop_session.join(player_name))
    coop_peer_to_coop[sender] = pid
    print("[coop] HOST join sender=", sender, " name=", player_name, \
            " roster=", int(coop_session.player_count()))


@rpc("any_peer")
func coop_request_haul(amount: int) -> void:
    var sender := multiplayer.get_remote_sender_id()
    if not coop_peer_to_coop.has(sender):
        print("[coop] HOST haul rejected sender=", sender)
        return
    coop_session.haul_wood(int(coop_peer_to_coop[sender]), amount)
    var total := int(coop_session.shared_wood)
    print("[coop] HOST haul sender=", sender, " total=", total)
    coop_wood_sync.rpc(total)


@rpc("any_peer")
func coop_wood_sync(total: int) -> void:
    shared_wood_total = total
    print("[coop] WOOD total=", total)


## Phase 8.4 — a client dropping leaves the roster cleanly; the shared
## goal survives, as the plan demands (no softlock).
func _coop_peer_left(id: int) -> void:
    if coop_peer_to_coop.has(id):
        var pid := int(coop_peer_to_coop[id])
        coop_peer_to_coop.erase(id)
        coop_session.leave(pid)
        print("[coop] HOST left roster=", int(coop_session.player_count()), \
                " shared_wood_persists=", int(coop_session.shared_wood))

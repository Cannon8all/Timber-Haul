class_name TimberInteraction
extends Node
## Phase 1.1 — player/vehicle/mission interaction, split out of game.gd
## (no behavior change). Driving toggle, trailer follow and load/unload,
## wheel trample, mission hooks, mouse look. Frame order matches the old
## single _physics_process in game.gd exactly.

const MOUSE_SENS := 0.0025              ## radians per pixel of mouse motion

var game: TimberGame
var _camera_pitch := 0.0


## Called from game._physics_process. Order preserved from the old single
## _physics_process: trailer follow first, deliveries last.
func frame(delta: float) -> void:
    update_trailer_follow(delta)
    # Context actions live here (game knows about the trailer; the player
    # only knows about logs).
    if InputMap.has_action("pickup_log") and Input.is_action_just_pressed("pickup_log"):
        if not try_load_trailer():
            game.player.try_pickup_log()
    if InputMap.has_action("drop_log") and Input.is_action_just_pressed("drop_log"):
        if not game.player.carried_logs.is_empty():
            game.player.drop_log()
        else:
            try_unload_trailer()
    # T — hop in / out of the tractor (only when standing beside it)
    if InputMap.has_action("toggle_vehicle") and Input.is_action_just_pressed("toggle_vehicle") \
            and game.player != null:
        toggle_driving()
    # While driving, the rear wheels chew the ground into dirt ruts + trample.
    if game.driving and game.tractor != null and game.tractor.speed_mps > 0.4:
        wheel_trample()
    # M1.5 mission interactions (winch hook + saw the blocked trunk)
    update_mission_interactions()
    # Mill delivery: walk into the zone while carrying and the logs sell.
    if game.player != null and game.economy.mill_zone != null and game.economy.mill_zone.overlaps_body(game.player):
        # the rush load delivers first (pulled from the carry so it isn't
        # also sold as a $0 log)
        if game.mission_rush != null:
            game.mission_rush.try_deliver(game.player)
        if not game.player.carried_logs.is_empty():
            game.economy.deliver_carried()
    # Trailer delivery: position-based (the trailer is a Node3D now).
    if game.trailer != null and not game.trailer.loaded_logs.is_empty() and game.economy.trailer_at_mill():
        game.economy.sell_trailer_logs()


## Scripted trailer follow: lerp the trailer toward a point behind the
## tractor and yaw it to face the tractor. Reliable (no joint to blow up).
const TRAILER_HITCH_DIST := 3.15
const TRAILER_FOLLOW_SPEED := 8.0  # lerp rate per second


func update_trailer_follow(delta: float) -> void:
    if game.tractor == null or game.trailer == null:
        return
    var fwd := -game.tractor.global_transform.basis.z
    fwd.y = 0.0
    if fwd.length() < 0.1:
        return
    fwd = fwd.normalized()
    var target := game.tractor.global_position - fwd * TRAILER_HITCH_DIST
    target.y = game.terrain.height_at(target.x, target.z) + game.trailer.rest_height
    var alpha := clampf(TRAILER_FOLLOW_SPEED * delta, 0.0, 1.0)
    game.trailer.global_position = game.trailer.global_position.lerp(target, alpha)
    var to_tractor := game.tractor.global_position - game.trailer.global_position
    to_tractor.y = 0.0
    if to_tractor.length() > 0.2:
        var target_yaw := atan2(-to_tractor.x, -to_tractor.z)
        game.trailer.rotation.y = lerp_angle(game.trailer.rotation.y, target_yaw, alpha)


## T — hop in / out of the tractor. While driving, WASD steers (the tractor
## reads the input itself via `driver`), the player is lifted out of physics
## so the rig never shoves them, and the camera becomes a chase cam.
func toggle_driving() -> void:
    if game.tractor == null or game.player == null:
        return
    if not game.driving:
        if game.player.global_position.distance_to(game.tractor.global_position) > 4.0:
            return   # must be standing beside it
        game.driving = true
        game.tractor.driver = game.player
        game.player.collision_layer = 0          # the rig must not shove the player
        game.player.set_physics_process(false)
        game.camera.get_parent().remove_child(game.camera)   # add_child won't reparent
        game.tractor.add_child(game.camera)
        game.camera.position = Vector3(0, 3.1, 6.4)
        game.camera.rotation = Vector3(-0.18, 0, 0)
        print("[game] got in the tractor — WASD to drive, T to step out")
    else:
        game.driving = false
        game.tractor.driver = null
        game.tractor.throttle = 0.0
        game.tractor.steer_input = 0.0
        game.tractor.engine_force = 0.0
        game.tractor.brake = 3.0
        var side := game.tractor.global_transform.basis.x * 2.7
        game.player.global_position = game.tractor.global_position + side
        game.player.global_position.y = game.terrain.height_at(game.player.global_position.x, game.player.global_position.z) + 0.2
        game.player.collision_layer = 1
        game.player.set_physics_process(true)
        game.camera.get_parent().remove_child(game.camera)
        game.player.add_child(game.camera)
        game.camera.position = Vector3(0, 1.6, 0)
        game.camera.rotation = Vector3(_camera_pitch, 0, 0)
        print("[game] stepped out of the tractor")
    game.hud.update()


## Rear-wheel ground contact: wear a dirt trail wherever the tractor drives.
func wheel_trample() -> void:
    if game.terrain == null:
        return
    for i in [2, 3]:   # rear drive wheels
        var w: VehicleWheel3D = game.tractor.wheels[i]
        game.terrain.trample(w.global_position, 0.85, 0.5)


func update_mission_interactions() -> void:
    if game.player == null:
        return
    # (a) Winch: beside the stranded truck, hook it with the winch key.
    if game.mission_winch != null and not game.mission_winch.done \
            and game.mission_winch.truck != null and is_instance_valid(game.mission_winch.truck) \
            and InputMap.has_action("winch") \
            and Input.is_action_just_pressed("winch") \
            and game.player.global_position.distance_to(game.mission_winch.truck.global_position) < 4.5:
        game.mission_winch.try_winch()
    # (b) Clear: beside the fallen trunk, one saw stroke per cut press.
    if game.mission_clear != null and not game.mission_clear.done \
            and game.player.global_position.distance_to(game.mission_clear.road_pos) < 3.5 \
            and InputMap.has_action("cut") \
            and Input.is_action_just_pressed("cut"):
        game.mission_clear.cut_section()


## Load one carried log onto the trailer (player must be near it).
func try_load_trailer() -> bool:
    if game.trailer == null or game.player.carried_logs.is_empty():
        return false
    if game.player.global_position.distance_to(game.trailer.global_position) > 4.0:
        return false
    var log: LogProp = game.player.carried_logs.back()
    if game.trailer.try_load(log):
        game.player.carried_logs.pop_back()
        game.player.logs_changed.emit(game.player.carried_logs.size())
        game.hud.update()
        return true
    return false


## Unload one log from the trailer into the world (player must be near it).
func try_unload_trailer() -> bool:
    if game.trailer == null or game.trailer.loaded_logs.is_empty():
        return false
    if game.player.global_position.distance_to(game.trailer.global_position) > 4.0:
        return false
    var drop := game.player.global_position + game.player.facing() * 2.0
    drop.y = game.terrain.height_at(drop.x, drop.z) + 0.35
    var log := game.trailer.try_unload(game, drop)
    if log != null:
        game.hud.update()
        return true
    return false


## Mouse look. The player has no yaw control of its own (tests and save data
## set look_yaw directly), so the game owns mouse input: click captures the
## pointer, mouse motion turns the player (yaw) and pitches the camera,
## ESC/right-click frees it.
func look_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion:
        if game.driving:
            return   # chase cam is fixed while driving; no free-look
        if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and game.player != null:
            game.player.look_yaw -= event.relative.x * MOUSE_SENS
            _camera_pitch = clampf(_camera_pitch - event.relative.y * MOUSE_SENS, -1.15, 1.15)
            if game.camera != null:
                game.camera.rotation.x = _camera_pitch
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_LEFT:
            Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
        elif event.button_index == MOUSE_BUTTON_RIGHT:
            Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
class_name Sounds
extends Node
## Phase 7.3 — sound, synthesised at startup: no audio files anywhere (see
## CREDITS.md). The engine note pitches with speed and load, the saw runs
## while the cut is running, a creak precedes the fall and a crash ends
## it, thuds mark logs changing hands, and rain loops while it rains.

const RATE := 22050

var game: Node3D = null

var engine_player: AudioStreamPlayer3D
var saw_player: AudioStreamPlayer
var creak_player: AudioStreamPlayer
var crash_player: AudioStreamPlayer
var thud_player: AudioStreamPlayer
var rain_player: AudioStreamPlayer

var _saw_stream: AudioStreamWAV
var _rain_stream: AudioStreamWAV


func bind(g: Node3D) -> void:
    game = g
    engine_player = AudioStreamPlayer3D.new()
    engine_player.stream = _engine_stream()
    g.add_child(engine_player)
    saw_player = AudioStreamPlayer.new()
    saw_player.stream = _saw_loop()
    add_child(saw_player)
    creak_player = AudioStreamPlayer.new()
    creak_player.stream = _tone(0.6, func(t: float) -> float:
            return sin(TAU * (300.0 - 180.0 * t) * t) * (1.0 - t) * 0.6)
    add_child(creak_player)
    crash_player = AudioStreamPlayer.new()
    crash_player.stream = _noise_burst(0.8, 0.5)
    add_child(crash_player)
    thud_player = AudioStreamPlayer.new()
    thud_player.stream = _tone(0.25, func(t: float) -> float:
            return sin(TAU * 70.0 * t) * exp(-t * 12.0) * 0.9)
    add_child(thud_player)
    rain_player = AudioStreamPlayer.new()
    rain_player.stream = _rain_loop()
    add_child(rain_player)
    if g.player != null:
        # a creak precedes the fall: the notch locks the direction
        g.player.notch_cut.connect(func(_t, _d) -> void: creak_player.play())


func _physics_process(_delta: float) -> void:
    if game == null:
        return
    # the saw runs exactly while a cut is running
    var cutting := game.player != null and game.player.cut_target != null
    if cutting and not saw_player.playing:
        saw_player.play()
    elif not cutting and saw_player.playing:
        saw_player.stop()
    # the engine note: speed and load lift the pitch
    var tr = game.tractor
    if tr != null and is_instance_valid(tr):
        engine_player.global_position = tr.global_position + Vector3(0, 1.2, 0)
        var load := 0.0
        if game.trailer != null and is_instance_valid(game.trailer):
            load = clampf(float(game.trailer.loaded_logs.size()) / 4.0, 0.0, 1.0)
        engine_player.pitch_scale = 0.7 + tr.speed_mps / 6.0 * 0.8 + load * 0.25
        engine_player.volume_db = -80.0 if tr.speed_mps < 0.2 \
                else -8.0 + clampf(tr.speed_mps / 6.0, 0.0, 1.0) * 6.0
    # rain loops while the weather says it rains
    if game.weather != null:
        if game.weather.raining:
            rain_player.volume_db = -6.0
            if not rain_player.playing:
                rain_player.play()
        elif rain_player.playing:
            rain_player.stop()


## Low square-ish hum that reads as a diesel at a distance.
func _engine_stream() -> AudioStreamWAV:
    return _tone(1.0, func(t: float) -> float:
            var f := 55.0
            var v := sin(TAU * f * t) * 0.5 + sin(TAU * f * 2.0 * t) * 0.25 \
                    + sin(TAU * f * 3.0 * t) * 0.12
            return v * 0.5)


## Buzzy saw-tooth grind for the cut.
func _saw_loop() -> AudioStreamWAV:
    var rng := RandomNumberGenerator.new()
    rng.seed = 777
    return _tone(0.5, func(t: float) -> float:
            var v := sin(TAU * 140.0 * t) * 0.35 + (rng.randf() * 2.0 - 1.0) * 0.25
            return v * 0.5)


## Soft rain: noise smoothed by a one-tap low pass.
func _rain_loop() -> AudioStreamWAV:
    var rng := RandomNumberGenerator.new()
    rng.seed = 4242
    var n := int(RATE * 1.5)
    var samples := PackedFloat32Array()
    samples.resize(n)
    var prev := 0.0
    for i in n:
        var raw := rng.randf() * 2.0 - 1.0
        prev = prev * 0.92 + raw * 0.08
        samples[i] = prev * 1.6
    return _wav(samples)


func _noise_burst(seconds: float, gain: float) -> AudioStreamWAV:
    var rng := RandomNumberGenerator.new()
    rng.seed = 99
    var n := int(RATE * seconds)
    var samples := PackedFloat32Array()
    samples.resize(n)
    for i in n:
        var t := float(i) / n
        samples[i] = (rng.randf() * 2.0 - 1.0) * exp(-t * 6.0) * gain
    return _wav(samples)


func _tone(seconds: float, fn: Callable) -> AudioStreamWAV:
    var n := int(RATE * seconds)
    var samples := PackedFloat32Array()
    samples.resize(n)
    for i in n:
        samples[i] = fn.call(float(i) / RATE)
    return _wav(samples)


func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
    var stream := AudioStreamWAV.new()
    stream.format = AudioStreamWAV.FORMAT_8_BITS
    stream.mix_rate = RATE
    var bytes := PackedByteArray()
    bytes.resize(samples.size())
    for i in samples.size():
        bytes[i] = clampi(int(128.0 + samples[i] * 120.0), 0, 255)
    stream.data = bytes
    return stream


## The crash ends the fall: called by the game when a tree comes down.
func crash_play() -> void:
    crash_player.play()


## A thud when a log changes hands onto the bed.
func thud_play() -> void:
    thud_player.play()

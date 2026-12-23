extends Node
## Phase 3.4 headless test: the rig, the load and the forest all collide
## with each other the way the plan asks for. Runs on the spawn pose only
## (no teleports — the hinge anchor is world-space at creation).

var game: Node3D
var terrain: Node3D
var tractor: RigidBody3D
var trailer: Node3D
var checks := {}
var frames := 0
var phase := 0
var log_prop: RigidBody3D
var trunk: Node3D
var trunk2: Node3D
var trunk2_z := 0.0
var log_start_z := 0.0
var trunk_z := 0.0
var log_pushed := false
var rig_reversed := false


func _ready() -> void:
	print("[collision] start")
	var scene: Node3D = load("res://scenes/game.tscn").instantiate()
	game = scene
	add_child(game)
	terrain = game.terrain
	tractor = game.tractor
	trailer = game.trailer
	phase = 0
	frames = 0


func _settled() -> void:
	phase = 1
	frames = 0
	# find a flat patch along the rig's forward axis: a sloped patch just
	# rolls the log away and invalidates the push probe
	var basis: Basis = tractor.global_transform.basis
	var fwd: Vector3 = -basis.z
	var right: Vector3 = basis.x
	var org: Vector3 = tractor.global_position
	var px := org + fwd * 5.0
	var found := false
	for d in [4.0, 5.0, 6.0, 7.0, 8.0]:
		for lx in [0.0]:
			var a: Vector3 = org + fwd * d + right * lx
			var b: Vector3 = org + fwd * (d + 6.0) + right * lx
			if absf(terrain.height_at(b.x, b.z) \
				- terrain.height_at(a.x, a.z)) < 0.1:
				px = a
				found = true
				break
		if found:
			break
	if not found:
		px = org + fwd * 5.0
	# a loose log straight ahead of the rig and a standing trunk beyond it
	var h: float = terrain.height_at(px.x, px.z)
	log_prop = LogProp.new()
	log_prop.global_position = Vector3(px.x, h + 0.25, px.z)
	game.add_child(log_prop)
	log_start_z = log_prop.global_position.z
	var th: float = terrain.height_at(px.x, (org + fwd * 11.0).z)
	trunk = FellingTree.new()
	trunk.build(Vector3(px.x, th, (org + fwd * 11.0).z))
	game.add_child(trunk)
	trunk_z = trunk.global_position.z
	# a second trunk BEHIND the rig for the reverse probe
	var back: Vector3 = org - fwd * 9.0
	var th2: float = terrain.height_at(back.x, back.z)
	trunk2 = FellingTree.new()
	trunk2.build(Vector3(back.x, th2, back.z))
	game.add_child(trunk2)
	trunk2_z = trunk2.global_position.z
	print("[collision] log at z=%.1f trunk at z=%.1f trunk2 at z=%.1f" \
		% [log_start_z, trunk_z, trunk2_z])


func _physics_process(_delta: float) -> void:
	frames += 1
	match phase:
		0:
			if frames >= 90:
				var ok: bool = tractor.global_position.y > 1.0 \
					and is_finite(tractor.global_position.x)
				checks["rig_settled"] = ok
				if not ok:
					_finish()
				else:
					_settled()
		1:
			# drive into the log: it must be shoved, then stopped by the trunk
			tractor.throttle = 1.0
			if frames % 60 == 0:
				print("[tel] f=", frames, " trz=%.2f logz=%.2f logv=%.2f" 					% [tractor.global_position.z, log_prop.global_position.z,
					   log_prop.linear_velocity.length()])
			if frames >= 240:
				tractor.throttle = 0.0
				var moved: float = log_start_z - log_prop.global_position.z
				log_pushed = moved > 1.0
				checks["tractor_pushes_logs"] = log_pushed
				# the trunk must have caught the log before it reached it
				checks["logs_blocked_by_trunks"] = \
					log_prop.global_position.z > trunk_z + 0.6
				print("[collision] log_pushed(%.2fm): %s  trunk_blocks: %s" \
					% [moved, log_pushed, checks["logs_blocked_by_trunks"]])
				rig_reversed = false
				phase = 2
		2:
			# reverse into the trunk: the rig must stop, not pass through
			tractor.throttle = -1.0
			var vz: float = tractor.linear_velocity.z
			if vz > 0.3:
				rig_reversed = true
			if frames >= 420:
				tractor.throttle = 0.0
				var gap: float = trunk2_z - trailer.global_position.z
				checks["trailer_blocked_by_trunks"] = gap > 0.8
				checks["reverse_moved"] = rig_reversed
				checks["all_finite"] = is_finite(trailer.global_position.x) \
					and is_finite(log_prop.global_position.x)
				print("[collision] trailer_gap_to_trunk(%.2fm): %s  moved: %s  finite: %s" \
					% [gap, checks["trailer_blocked_by_trunks"],
					   checks["reverse_moved"], checks["all_finite"]])
				_finish()


func _finish() -> void:
	var passed: bool = true
	for key in checks:
		if not checks[key]:
			passed = false
			print("[collision] FAIL: %s" % key)
	for key in ["rig_settled", "tractor_pushes_logs", "logs_blocked_by_trunks",
			"trailer_blocked_by_trunks", "reverse_moved", "all_finite"]:
		if not checks.has(key):
			passed = false
			print("[collision] FAIL: missing %s" % key)
	print("[collision] === verdict: %s ===" % ("PASS" if passed else "FAIL"))
	get_tree().quit(0 if passed else 1)
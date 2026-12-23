extends Node
## Phase 6.1 headless test: MAP.md build order step 1 — every route is
## driveable by a loaded tractor (slopes inside its climbing ability) and
## the river bed stays under the water line along its whole length.

const MAX_GRAD_DEG := 14.0   ## loaded tractor climbs steeper than this

var checks := {}


func _ready() -> void:
	# heights come from the terrain data alone: no world needed
	var data := VoxelTerrain.new()
	data.terrain_shape = "bigmap"
	data.grid_size = 2000
	data.chunk_size = 16
	add_child(data)
	for route in MapData.ROUTES:
		# sample the corridor every metre, then judge the SUSTAINED grade
		# over a 4 m window: a 1 m spike at a pad edge is a bump, not a
		# climb, and the tractor's question is the climb
		var hs: PackedFloat32Array = PackedFloat32Array()
		for i in route.size() - 1:
			var a: Array = route[i]
			var b: Array = route[i + 1]
			var ax := float(a[0]); var az := float(a[1])
			var bx := float(b[0]); var bz := float(b[1])
			var seg_len := Vector2(bx - ax, bz - az).length()
			var steps := int(seg_len)
			for s in steps:
				var t := float(s) / float(steps)
				hs.append(data.raw_at(ax + (bx - ax) * t, az + (bz - az) * t))
		var worst := 0.0
		var win := 4
		for i in hs.size() - win:
			var grad := rad_to_deg(atan2(abs(hs[i + win] - hs[i]), float(win)))
			worst = maxf(worst, grad)
		var name_i := MapData.ROUTES.find(route)
		checks["route_%d_climbable" % name_i] = worst < MAX_GRAD_DEG
		print("[route] route %d worst sustained grade %.1f deg" % [name_i, worst])
	# the river: bed below the water line everywhere, stepping down south
	var prev_bed := 1e9
	for pt in MapData.RIVER:
		var bed: float = float(pt[2])
		checks["river_bed_under_water_%d" % MapData.RIVER.find(pt)] = bed < MapData.WATER_LEVEL
		checks["river_steps_down_%d" % MapData.RIVER.find(pt)] = bed <= prev_bed + 0.001
		prev_bed = bed
		# sample the bed off-road: where a route crosses, the road wins
		# and the deck sits above the channel
		var mid := Vector2.ZERO
		if MapData.RIVER.find(pt) < MapData.RIVER.size() - 1:
			var nb: Array = MapData.RIVER[MapData.RIVER.find(pt) + 1]
			mid = Vector2((float(pt[0]) + float(nb[0])) * 0.5,
				(float(pt[1]) + float(nb[1])) * 0.5)
		else:
			mid = Vector2(float(pt[0]), float(pt[1]))
		var carved: float = data.raw_at(mid.x, mid.y)
		checks["river_carved_%d" % MapData.RIVER.find(pt)] = carved < bed + 0.05
	# and the road corridors really are flat on the pad heights
	checks["farm_pad_flat"] = abs(data.height_at(180, 184) - 30.0) < 1.0
	checks["mill_pad_flat"] = abs(data.height_at(545, 790) - 3.0) < 1.0
	checks["ridge_pad_flat"] = abs(data.height_at(500, 190) - 40.0) < 1.0
	var passed := true
	for k in checks:
		if not checks[k]:
			passed = false
			print("[route] FAIL: ", k)
	print("[route] === verdict: ", "PASS" if passed else "FAIL", " ===")
	get_tree().quit(0 if passed else 1)

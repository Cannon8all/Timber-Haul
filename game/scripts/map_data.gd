extends RefCounted
class_name MapData
## Phase 6.1 — MAP.md as data: locations, routes, river, and the shaping
## they impose on the terrain. Everything geometric lives here so the
## layout can be edited without touching code (MAP.md technical notes).

const WATER_LEVEL := 0.6

## Location pads: the terrain eases toward each place's height inside a
## radius, so landmarks sit on flat ground the routes can reach.
const LOCATIONS := [
    {"name": "farm", "x": 180.0, "z": 180.0, "h": 30.0, "r": 40.0},
    {"name": "pine_ridge", "x": 500.0, "z": 190.0, "h": 40.0, "r": 70.0},
    {"name": "birch_wood", "x": 240.0, "z": 610.0, "h": 18.0, "r": 60.0},
    {"name": "old_forest", "x": 850.0, "z": 320.0, "h": 35.0, "r": 80.0},
    {"name": "sawmill", "x": 545.0, "z": 790.0, "h": 3.0, "r": 35.0},
    {"name": "old_bridge", "x": 690.0, "z": 500.0, "h": 6.0, "r": 25.0},
    {"name": "mud_flats", "x": 440.0, "z": 830.0, "h": 4.0, "r": 45.0},
    {"name": "log_landing", "x": 720.0, "z": 140.0, "h": 12.0, "r": 30.0},
    {"name": "jam_bend", "x": 610.0, "z": 670.0, "h": 4.0, "r": 30.0},
    {"name": "crossroads", "x": 500.0, "z": 520.0, "h": 14.0, "r": 25.0},
]

## Routes as waypoint chains (MAP.md routes); consecutive entries are
## segments the terrain is flattened into a corridor for.
const ROUTES := [
    # farm -> pine ridge: gravel, short, climbing (the tutorial haul)
    [[180.0, 180.0], [300.0, 186.0], [420.0, 189.0], [500.0, 190.0]],
    # pine ridge -> crossroads: steep dirt short cut (explicit heights:
    # MAP.md build order step 2 tunes these so a loaded rig climbs them)
    [[500.0, 190.0, 40.0], [501.0, 260.0, 34.0], [501.0, 330.0, 28.0],
        [500.0, 400.0, 22.0], [500.0, 460.0, 17.0], [500.0, 520.0, 14.0]],
    # farm -> crossroads -> sawmill: gravel, long and safe
    [[180.0, 180.0], [320.0, 320.0], [500.0, 520.0], [522.0, 650.0], [545.0, 790.0]],
    # birch wood -> sawmill by mud flats: shorter, bogs down when wet
    [[240.0, 610.0], [330.0, 700.0], [440.0, 830.0], [545.0, 790.0]],
    # old forest -> bridge -> crossroads (the bridge carries the road
    # over the river at 690,500)
    [[850.0, 320.0, 35.0], [790.0, 390.0, 26.0], [740.0, 445.0, 16.0],
        [690.0, 500.0, 8.0], [620.0, 510.0, 6.0], [550.0, 515.0, 10.0],
        [500.0, 520.0, 14.0]],
]

## River polyline stepping down towards the south; [x, z, bed] with the
## bed carved below WATER_LEVEL along the whole length (MAP.md).
const RIVER := [
    [760.0, 40.0, 0.4],
    [720.0, 140.0, 0.2],
    [690.0, 500.0, 0.0],   # under the old bridge
    [660.0, 380.0, -0.2],
    [610.0, 670.0, -0.6],
    [560.0, 860.0, -1.0],
]

const ROAD_HALF := 3.0        ## firm gravel half-width
const ROAD_SHOULDER := 2.5   ## blend into the surrounding ground
const RIVER_HALF := 4.0      ## channel half-width at the bed
const RIVER_BANK := 5.0      ## blend from bed to banks


## The shaping pass: location pads, then road corridors, then the river
## channel. Pure function of position — the lazy per-cell generator calls
## it so chunks, saves and streaming all agree.
static func shape(wx: float, wz: float, h: float) -> float:
    # location pads
    for loc in LOCATIONS:
        var dx: float = abs(wx - float(loc["x"]))
        var dz: float = abs(wz - float(loc["z"]))
        var r := float(loc["r"])
        if dx > r or dz > r:
            continue
        var d := sqrt(dx * dx + dz * dz)
        var w := 1.0 - smoothstep(r * 0.45, r, d)
        if w > 0.0:
            h = lerp(h, float(loc["h"]), w)
    # river channel — carved before the roads so a road crossing the
    # river becomes the bridge deck instead of a dip into the bed
    for i in RIVER.size() - 1:
        var a: Array = RIVER[i]
        var b: Array = RIVER[i + 1]
        var ax := float(a[0]); var az := float(a[1])
        var bx := float(b[0]); var bz := float(b[1])
        var reach := RIVER_HALF + RIVER_BANK + 1.0
        if wx < minf(ax, bx) - reach or wx > maxf(ax, bx) + reach:
            continue
        if wz < minf(az, bz) - reach or wz > maxf(az, bz) + reach:
            continue
        var d := dist_to_segment(wx, wz, ax, az, bx, bz)
        if d > RIVER_HALF + RIVER_BANK:
            continue
        var seg_len2 := (bx - ax) * (bx - ax) + (bz - az) * (bz - az)
        var t := 0.0
        if seg_len2 > 0.0:
            t = clampf(((wx - ax) * (bx - ax) + (wz - az) * (bz - az)) / seg_len2, 0.0, 1.0)
        var bed := lerpf(float(a[2]), float(b[2]), t)
        var w := 1.0 - smoothstep(RIVER_HALF, RIVER_HALF + RIVER_BANK, d)
        if w > 0.0:
            h = lerpf(h, bed, w)
    # road corridors
    for route in ROUTES:
        for i in route.size() - 1:
            var a: Array = route[i]
            var b: Array = route[i + 1]
            var ax := float(a[0]); var az := float(a[1])
            var bx := float(b[0]); var bz := float(b[1])
            var lo_x := minf(ax, bx) - ROAD_HALF - ROAD_SHOULDER
            var hi_x := maxf(ax, bx) + ROAD_HALF + ROAD_SHOULDER
            if wx < lo_x or wx > hi_x:
                continue
            var lo_z := minf(az, bz) - ROAD_HALF - ROAD_SHOULDER
            var hi_z := maxf(az, bz) + ROAD_HALF + ROAD_SHOULDER
            if wz < lo_z or wz > hi_z:
                continue
            var d := dist_to_segment(wx, wz, ax, az, bx, bz)
            if d > ROAD_HALF + ROAD_SHOULDER:
                continue
            var seg_len2 := (bx - ax) * (bx - ax) + (bz - az) * (bz - az)
            var t := 0.0
            if seg_len2 > 0.0:
                t = clampf(((wx - ax) * (bx - ax) + (wz - az) * (bz - az)) / seg_len2, 0.0, 1.0)
            var rh := lerpf(float(a[2]) if a.size() > 2 else float(loc_h(ax, az)),
                float(b[2]) if b.size() > 2 else float(loc_h(bx, bz)), t)
            var w := 1.0 - smoothstep(ROAD_HALF, ROAD_HALF + ROAD_SHOULDER, d)
            if w > 0.0:
                h = lerp(h, rh, w)
    return h


## Height of a road waypoint: explicit third element, else the nearest
## location's height so corridors join the pads cleanly.
static func loc_h(x: float, z: float) -> float:
    var best := 1e18
    var h := 3.5
    for loc in LOCATIONS:
        var dx: float = x - float(loc["x"])
        var dz: float = z - float(loc["z"])
        var d := dx * dx + dz * dz
        if d < best:
            best = d
            h = float(loc["h"])
    return h


static func dist_to_segment(px: float, pz: float, ax: float, az: float,
        bx: float, bz: float) -> float:
    var abx := bx - ax
    var abz := bz - az
    var len2 := abx * abx + abz * abz
    if len2 <= 0.0:
        return sqrt((px - ax) * (px - ax) + (pz - az) * (pz - az))
    var t := clampf(((px - ax) * abx + (pz - az) * abz) / len2, 0.0, 1.0)
    var cx := ax + abx * t
    var cz := az + abz * t
    return sqrt((px - cx) * (px - cx) + (pz - cz) * (pz - cz))


## Species by MAP.md region: ridge pines, wood birch, old forest oak;
## anything else keeps the hash-based default from WoodSpecies.
static func species_at(x: float, z: float) -> String:
    for entry in [["pine_ridge", "pine"], ["birch_wood", "birch"],
            ["old_forest", "oak"]]:
        for loc in LOCATIONS:
            if String(loc["name"]) != String(entry[0]):
                continue
            var dx: float = x - float(loc["x"])
            var dz: float = z - float(loc["z"])
            if dx * dx + dz * dz < float(loc["r"]) * float(loc["r"]):
                return String(entry[1])
    return ""


## Interactive tree stands: deterministic scatter inside each wood region
## (MAP.md build order: forests move out of the 32 m corner).
static func tree_spots() -> Array[Vector2]:
    var spots: Array[Vector2] = []
    var regions := [["pine_ridge", 26], ["birch_wood", 16], ["old_forest", 12]]
    for entry in regions:
        var cx := 0.0
        var cz := 0.0
        var rad := 0.0
        var count := int(entry[1])
        for loc in LOCATIONS:
            if String(loc["name"]) == String(entry[0]):
                cx = float(loc["x"])
                cz = float(loc["z"])
                rad = float(loc["r"]) * 0.8
        var rng := RandomNumberGenerator.new()
        rng.seed = 730000 + count * 17
        var placed := 0
        var guard := 0
        while placed < count and guard < 400:
            guard += 1
            var ang := rng.randf() * TAU
            var dist := sqrt(rng.randf()) * rad
            var p := Vector2(cx + cos(ang) * dist, cz + sin(ang) * dist)
            var clash := false
            for q in spots:
                if q.distance_to(p) < 5.0:
                    clash = true
                    break
            if clash:
                continue
            spots.append(p)
            placed += 1
    return spots


## Phase 6.2 — how firm the ground is here: 1 on a road corridor, 0 off it.
## Roads shed water and take no ruts; off-road turns to mud when wet.
static func road_weight(wx: float, wz: float) -> float:
    var best := 0.0
    for route in ROUTES:
        for i in route.size() - 1:
            var a: Array = route[i]
            var b: Array = route[i + 1]
            var ax := float(a[0]); var az := float(a[1])
            var bx := float(b[0]); var bz := float(b[1])
            if wx < minf(ax, bx) - ROAD_HALF - ROAD_SHOULDER \
                    or wx > maxf(ax, bx) + ROAD_HALF + ROAD_SHOULDER \
                    or wz < minf(az, bz) - ROAD_HALF - ROAD_SHOULDER \
                    or wz > maxf(az, bz) + ROAD_HALF + ROAD_SHOULDER:
                continue
            var d := dist_to_segment(wx, wz, ax, az, bx, bz)
            if d > ROAD_HALF + ROAD_SHOULDER:
                continue
            var w := 1.0 - smoothstep(ROAD_HALF, ROAD_HALF + ROAD_SHOULDER, d)
            best = maxf(best, w)
    return best

## Phase 6.3 — the water surface above each river waypoint: a constant
## depth above the bed so the channel stays wet along its whole length.
const WATER_DEPTH := 0.9


static func water_point(i: int) -> Vector3:
    var pt: Array = RIVER[i]
    return Vector3(float(pt[0]), float(pt[2]) + WATER_DEPTH, float(pt[1]))

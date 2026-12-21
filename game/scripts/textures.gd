extends RefCounted
## Procedural texture factory — small ImageTextures baked at startup from
## FastNoiseLite sampling. No asset files, fully deterministic, and every
## surface in the game (ground detail, bark, planks, foliage) reads as
## "textured" instead of flat plastic like the reference art asks for.


static var _cache: Dictionary = {}


static func _bake(key: String, w: int, h: int, sampler: Callable) -> ImageTexture:
    if _cache.has(key):
        return _cache[key]
    var img := Image.create(w, h, false, Image.FORMAT_RGB8)
    for y in h:
        for x in w:
            img.set_pixel(x, y, sampler.call(float(x), float(y)))
    img.generate_mipmaps()
    var t := ImageTexture.create_from_image(img)
    _cache[key] = t
    return t


## Fine mottling multiplied into the ground albedo (tile covers 4 m via the
## chunk UVs at 0.25/m). Slight warm/cool drift so grass never looks flat.
static func ground() -> ImageTexture:
    return _bake("ground", 256, 256, func(x: float, y: float) -> Color:
        var n := _g_noise().get_noise_2d(x * 4.0 / 256.0 * 1.15, y * 4.0 / 256.0 * 1.15)
        var n2 := _g_noise().get_noise_2d(x * 4.0 / 256.0 * 0.31 + 40.0, y * 4.0 / 256.0 * 0.31)
        var b := 0.97 + n * 0.13
        return Color(clampf(b + n2 * 0.03, 0, 1), clampf(b, 0, 1), clampf(b - n2 * 0.045, 0, 1)))


## Vertical bark grooves for trunks and logs (cylinder UVs: u around, v up).
static func bark() -> ImageTexture:
    return _bake("bark", 128, 128, func(x: float, y: float) -> Color:
        var n := _b_noise().get_noise_2d(x * 0.055, y * 0.011)
        var n2 := _b_noise().get_noise_2d(x * 0.21 + 9.0, y * 0.05)
        var t := n * 0.5 + 0.5
        var groove := smoothstep(-0.25, 0.45, n2)          # dark fissures
        var b := (0.55 + t * 0.6) * (0.72 + groove * 0.28)
        return Color(clampf(0.36 * b + 0.05, 0, 1), clampf(0.225 * b, 0, 1), clampf(0.13 * b, 0, 1)))


## Horizontal wooden planks with seams and grain — shack, mill, trailer bed.
static func planks() -> ImageTexture:
    return _bake("planks", 128, 128, func(x: float, y: float) -> Color:
        var plank := int(y / 16.0)
        var py := y - plank * 16.0
        if py < 1.5:                                       # dark seam between planks
            return Color(0.16, 0.11, 0.075)
        var rnd := float((plank * 2654435761) % 97) / 97.0  # per-plank tone
        var grain := _p_noise().get_noise_2d(x * 0.045, y * 0.6 + plank * 13.0) * 0.5 + 0.5
        var b := (0.78 + rnd * 0.35) * (0.82 + grain * 0.30)
        return Color(clampf(0.47 * b, 0, 1), clampf(0.33 * b, 0, 1), clampf(0.20 * b, 0, 1)))


## Clumpy foliage mottling multiplied into canopy greens.
static func leaves() -> ImageTexture:
    return _bake("leaves", 128, 128, func(x: float, y: float) -> Color:
        var n := _l_noise().get_noise_2d(x * 0.09, y * 0.09)
        var n2 := _l_noise().get_noise_2d(x * 0.33 + 17.0, y * 0.33)
        var b := 0.92 + n * 0.20 + n2 * 0.08
        return Color(clampf(b, 0, 1), clampf(b * 1.02, 0, 1), clampf(b * 0.94, 0, 1)))


static func _g_noise() -> FastNoiseLite:
    if _cache.has("_n_ground"):
        return _cache["_n_ground"]
    var fn := FastNoiseLite.new()
    fn.seed = 4242
    fn.fractal_type = FastNoiseLite.FRACTAL_FBM
    fn.fractal_octaves = 3
    fn.frequency = 1.0
    _cache["_n_ground"] = fn
    return fn


static func _b_noise() -> FastNoiseLite:
    if _cache.has("_n_bark"):
        return _cache["_n_bark"]
    var fn := FastNoiseLite.new()
    fn.seed = 777
    fn.fractal_type = FastNoiseLite.FRACTAL_FBM
    fn.fractal_octaves = 3
    fn.frequency = 1.0
    _cache["_n_bark"] = fn
    return fn


static func _p_noise() -> FastNoiseLite:
    if _cache.has("_n_planks"):
        return _cache["_n_planks"]
    var fn := FastNoiseLite.new()
    fn.seed = 31337
    fn.fractal_type = FastNoiseLite.FRACTAL_FBM
    fn.fractal_octaves = 2
    fn.frequency = 1.0
    _cache["_n_planks"] = fn
    return fn


static func _l_noise() -> FastNoiseLite:
    if _cache.has("_n_leaves"):
        return _cache["_n_leaves"]
    var fn := FastNoiseLite.new()
    fn.seed = 555
    fn.fractal_type = FastNoiseLite.FRACTAL_FBM
    fn.fractal_octaves = 2
    fn.frequency = 1.0
    _cache["_n_leaves"] = fn
    return fn
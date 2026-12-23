# Timber Haul — bug list

Phase 0.1 playtest, 2026-12-23, ~15 minutes in `game.tscn`
(Godot 4.8 stable, Vulkan / RTX 3080, Wayland).

The game log for the session is clean — no script errors. Everything below
is behavioural, seen at the keyboard and mouse.

Tags: **broken** = something that exists does not work.
**missing** = planned content that is not on the main map yet.

## 1. Tractor undrivable — sinks in the ground — fixed in 3.1, needs re-playtest
Getting in works (T), but the tractor does not drive and sinks into the
terrain instead of rolling. Phase 3.1 (tuning) and 3.4 (collisions) cover
the fix; the sinking suggests a collision-shape or physics problem, not
just tuning.

Update (2026-12-23, Phase 3.1): the headless suite stayed green while the
playtest sank, so two causes were hunted down. (a) Chunk collision only
streams around ONE focus point: a tractor driven or parked beyond the
player's 100 m load radius sat on the collision-less far mesh and sank —
streaming now carries two centers (player AND tractor). (b) 0.45 m wheels
against 0.5 m voxel steps: the wheels drop into the gaps and the chassis
rides the ground, which reads as "sinks and won't drive" — wheels are now
0.5 m with softer, longer travel. Brake was also a whisper (value 3 ≈
1.3 m/s²): brakes rescaled (60 ≈ 2 m/s² from 5 m/s), idle brake raised,
and reverse is now a capped gear that brakes first when moving forward.
tractor_test gained accel / coast-stop / reverse probes on the flat field.
Needs a keyboard re-test to confirm.

## 2. Can pick up a tree but cannot load it on the trailer — broken
Pickup (F) works, but loading onto the trailer does not take the log.
Check the trailer load path (`trailer.gd`, `loaded_logs`, capacity 3) and
where the carried log is placed.

## 3. Floating trees — broken
Some trees hover above the ground. Likely the tree base Y versus terrain
height at spawn; see also step 1.7 (mesh uses averaged vertex heights,
collision uses raw cell heights, so anything placed from one can float or
sink relative to the other).

## 4. Map too cramped — missing / design
The main map is 256 m x 256 m (512 cells at 0.5 m). Phase 1.9 grows it to
1 km x 1 km per `MAP.md`.

## 5. No river — missing
The river systems exist (`valley_world.gd`, `float_log.gd`,
`river_jam.gd`, with their own test scenes) but are not on the main game
map. Phase 6.3 ports them to the large map.

## 6. No mud or roads / dirt roads — missing
The terrain supports wetness and mud traction and `mud_test.tscn` exists,
but the main map has no mud zones and no road surfaces. Phase 6.2 adds
firm roads and muddy off-road.

## Test baseline (Phase 0.2)

2026-12-23, Godot 4.8-stable, headless.

- Single-process suite: **17/17 PASS** — slice, mill, tractor, save,
  mission, mud, playthrough, valley, river, jam, season, progression,
  upgrade, jobs_board, valley_world, coop_session, wood_species.
- Two-process multiplayer: **3/3 PASS** — mp_join_test, mp_econ_test,
  mp_disconnect_test.

Note: the suite is green while the playtest bugs above are real. The
headless tests exercise scripted code paths, not keyboard-and-mouse
play — tractor drive feel, loading a log from the player's hand and
tree grounding are not covered. This is the safety net the plan warns
about, not proof a step is done.

## Baseline performance (Phase 0.4)

2026-12-23, 256 m x 256 m map (1024 chunks), Jolt physics, Vulkan on
RTX 3080, idle at spawn, measured with `TIMBER_DEBUG_STATS=1`:

- FPS: **131–132** (uncapped) — the headroom figure to beat when the
  map grows to 1 km in Phase 1.9 and streaming lands in 1.4.
- Chunks loaded: 1024 / 1024 — everything is built up front; there is
  no streaming yet.
- Rigid bodies: 44.

In-game, **F3** toggles the overlay (FPS, loaded chunks, rigid bodies,
player position).
## 1 km map frame rate (Phase 1.9, open)

2026-12-23, RTX 3080, Vulkan Forward+, 1 km x 1 km map (15,625 chunks),
198 chunks loaded at spawn, measured with `TIMBER_DEBUG_STATS=1`:

- Windowed Vulkan: **38 FPS**; OpenGL3: 27; dummy driver (no GPU work):
  145; headless: 145. Same build at the old 512 grid: 132 windowed.
- Hiding the whole terrain node (meshes + far mesh + skirt) does NOT
  recover the frame rate (still 38), and the CPU-side per-frame loops
  profile at microseconds (`_update_streaming` 66 us/frame, bounded to
  the load-radius box; interaction 3 us; HUD 0 us). Rebuild/deform
  counters stay at zero after startup.
- Conclusion so far: the cost is in the windowed present/GPU path and
  scales with grid size, but is not attributable to any scene node we
  own or to GDScript. Candidate suspects left: driver/compositor
  interaction with the larger world bounds, or something in the engine's
  per-frame GPU state. Needs a proper profiler pass (Nsight / Godot
  monitor) before a fix; tracked here so the 1 km map ships with the
  regression on record.
- What Phase 1.9 did fix on the way: chunk nodes are now created on
  first load and freed on unload (15,625 node triplets up front cost
  FPS even unloaded), the streaming scan is bounded to the load-radius
  box, and distant ground is ONE low-detail mesh (single draw call)
  instead of per-chunk LOD meshes.

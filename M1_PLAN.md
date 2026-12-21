# Milestone 1 — Vertical Slice Plan

Goal (GDD §9): 1 hill, farm shack, chainsaw + tractor + trailer, sell at mill,
1 weather state (mud), 3 side missions, save/load.

Strategy: same as Milestone 0 — every increment lands with a **headless
verifiable check** before moving on. The M0 spike code is the foundation:
`voxel_terrain.gd` and `felling_tree.gd` are ported as-is (with F1–F8 fixes
already in). New game project lives in `game/` (repo: `game/` beside `spike/`).

## Increments

### M1.1 — Core felling loop  ✅ VERIFIED (headless PASS)
Player walks on deformable terrain, approaches a standing tree, holds cut →
tree falls **in the direction the player faces** (M0 rule, F5).
- `player.gd` — CharacterBody3D: walk/run, gravity, terrain collision,
  scripted-input hook for headless tests (`move_direction`, `look_yaw`).
- `interaction.gd` — forward raycast finds FellingTree within reach; hold to
  cut accumulates progress; on complete → `tree.cut_fell(player_facing)`.
- Check (headless): scripted player walks to tree, faces it, cuts →
  `tree.fell == true`, crown displacement dot ≥ 0.7 vs facing; player can
  still move after (no softlock); terrain under player holds (no fall-through).

### M1.2 — Mill sell loop + HUD  ✅ VERIFIED (headless PASS)
Felled tree yields log props; player picks up, carries, delivers to mill.
- Log props (RigidBody cylinders), grab/carry/drop with E.
- Mill zone (Area3D) at valley floor by water: logs delivered → money.
- HUD (CanvasLayer): money, carried logs, interaction prompt.
- Check (headless): scripted pickup → deliver → money increases by log value;
  HUD label updates; no logs lost (count invariant).

### M1.3 — Tractor + trailer  ✅ VERIFIED (headless PASS)
Drivable tractor (port M0 vehicle), trailer attach, load logs, haul to mill.
- Check (headless): tractor drives loop without NaN/fall-through; trailer
  follows; loaded logs stay on trailer over bumps; unload at mill → money.
- Result: `tractor_test.tscn` PASS — covered 23.6 m, 2/4 waypoints, trailer
  held 2.76–3.94 m, 2 logs loaded → stayed on over the drive → mill paid $50.
- Lessons (all probe-verified, kept in code comments):
  - `engine_force` POSITIVE drives this VehicleBody toward local **+Z**
    (backward vs the −Z forward convention) → forward throttle needs a
    NEGATIVE force. Sign was the #1 time sink.
  - POSITIVE `steering` turns the tractor **RIGHT** (matches keyboard
    move_right→+steer→right); the scripted waypoint controller must negate
    the cross product.
  - Generic6DOFJoint3D hitch between two VehicleBody3D bodies is
    **unreliable under load** (free-fell on a spawn-height mismatch, drifted
    16 m in the drive test). Replaced with a **scripted follower**: game.gd
    lerps the trailer toward a point behind the tractor each tick (same
    explicit pinning the carried logs use). Rock-solid; trailer is a Node3D.
  - Angular X/Z locks on a tow joint fight slope-induced pitch and freeze the
    rig; a real trailer pitches/rolls on its own wheels.
  - 0.45 m wheels beat 0.6 m on the 0.5 m voxel steps (21 m vs 5 m covered —
    the taller rig tips/loses contact). 4000 N out-muscles the slopes; 5500 N
    wheeled/oscillated.
  - Tractor + trailer must spawn clear of the player's walking path (the
    first spot (16,28) sat on the M1.1 walk line and broke it) and the
    trailer at the tractor's own height.

### M1.4 — Farm shack + save/load  ✅ VERIFIED (headless PASS)
Shack = home base/spawn. Full-state save/load: terrain deformation, tree
states (standing/felled/processed), money, player/vehicle positions.
- Check (headless): save → mutate (cut tree, spend money) → load → state
  matches save exactly (terrain heights hash, money, tree states).
- Result: `save_test.tscn` PASS — save (96 KB) → mutate (fell tree 0, money
  $0→$777, moved player + logs) → load → terrain hash identical
  (116486485), money back to $0, tree 0 restored standing, player + both
  world logs back in place. M1.1–M1.3 still PASS (no regressions).
- Notes:
  - Full state in one JSON file (`user://save.json`, F5 save / F9 load):
    terrain `heights` + `raw_heights`, per-tree cut/fell + origin + fall_dir,
    money, player/tractor/trailer transforms, and every log tagged
    world / carried / trailer.
  - Terrain round-trips **bit-exact** by serialising with
    `JSON.stringify(..., full_precision=true)` — the height hash matches
    exactly, so deformation (ruts) survives a load.
  - Load tears down + rebuilds the dynamic parts: trees are freed and
    re-`build()`n (felled ones re-`cut_fell`), logs are freed and re-spawned
    into the right holder; terrain is restored via
    `VoxelTerrain.restore_saved_heights()` + full chunk rebuild.
  - Farm shack: placeholder wooden cabin + prism roof with solid collision,
    placed south of spawn as the home landmark.

### M1.5 — Side missions ×3  ✅ VERIFIED (headless PASS)
(a) Winch a stranded car off the downslope (rope/winch force, no death —
    failure costs time/money). (b) Clear a felled tree blocking the road.
    (c) Deliver a special load before the rain window closes.
- Check (headless): each mission completes via scripted actions; failure
  paths recoverable (no softlock — GDD rule).
- Result: `mission_test.tscn` PASS — all three missions complete and both
  failure paths recover; final money $380 (= -$20 winch recovery fee, +$150
  winch, +$100 clear, +$150 rush retry). M1.1–M1.4 still PASS (no regressions).
- Notes:
  - **Winch** (`MissionWinch`): stranded truck = frozen RigidBody3D (stuck in
    place until hooked); the winch reels it toward the recovery anchor at a
    constant 3 m/s along the ground — deterministic, never stalls. A slid-away
    truck (out-of-bounds) is winched back to the start for a $20 fee
    (`setback`) and re-hooked, so failure costs money but is always recoverable.
  - **Clear** (`MissionClear`): felled trunk = 3 cylinder sections blocking a
    dirt track; saw each (`cut_section`) → all gone = done ($100). No fail
    state (always completable).
  - **Rush** (`MissionRush`): special load = value-0 log + glowing marker; the
    ~90 s rain window opens on pickup; deliver to the mill in time = $250. If
    the window closes a new one opens and the reward drops to $150 (retryable —
    never a softlock).
  - Lesson (physics): force-based towing (`apply_central_force`) stalls on the
    stepped voxel slope — the truck crept ~1.7 m in 7 s. Replaced with
    constant-speed positional reeling.
  - Lesson (reparenting): pickup must remove a log from its **actual** parent
    (a mission-spawned log is not under the player's parent).
  - Lesson (tree order): set `global_position` only **after** `add_child` — a
    node not yet in the tree returns an empty transform.

### M1.6 — Weather: mud  ✅ VERIFIED (headless PASS)
Rain state softens terrain: deeper ruts, less traction, visual tint.
- Check (headless): rut depth under identical wheel passes, dry vs wet,
  wet ≥ 1.5× dry; traction loss observable in accel test.
- Result: `mud_test.tscn` PASS — rut-depth ratio wet/dry = **2.00** (need
  ≥ 1.5); traction accel dry **1.37 m/s** vs wet **0.21 m/s** on the test
  slope. M1.1–M1.5 still PASS (no regressions). **All six M1 headless
  checks are now green.**
- Notes:
  - `VoxelTerrain.wetness` (0..1) is the single weather knob: `set_wetness()`
    tints every chunk material toward dark mud and scales rut depth in
    `deform()` by `(1 + wetness × MUD_DEPTH_BONUS)` (fully wet = 2× deeper).
  - `Tractor` reads `terrain.wetness`: grip scales all wheel frictions by
    `(1 − wetness × 0.45)` and cuts drive force by the same factor — mud robs
    traction and the rig bogs down (clear, attributable accel loss).
  - Rut depth is measured on undisturbed ground (dry and wet passes in
    separate areas) so the raw-height accumulation can't bleed between runs.
  - Follow-up: wetness is currently a settable state (no rain cycle / drying
    yet) — adding weather cycling keeps mud from being a permanent condition.

## Carried architecture rules (from M0 findings F1–F8)
- Chunked dirty-queue rebuilds with per-frame budget (F1); raw-float rut
  accumulation (F2); backface collision on trimeshes (F3); standing trees
  frozen until cut (F4); felling direction = cutter facing, hinge frame
  rotated to match, empirical joint-sign probes (F5/F8); no HeightMap
  off-center traps (F6); headless = logic/physics validation only (F7).
- No deaths, no softlocks (GDD open-question resolution): every failure
  costs money/time/parts and is always recoverable.

## Definition of done (M1)
All six checks above pass headless; windowed run holds 60 fps on the slice
hill with player + tractor + 10 standing trees + mill; a full playthrough
(shack → fell → load → mill → mission → save → load) completes without
manual file editing.
- Status: the **six headless checks PASS** (M1.1–M1.6, each via its own test
  scene, no regressions), plus the **capstone playthrough** —
  `playthrough_test.tscn` runs shack → fell → load → mill → mission → save →
  mutate → load as one continuous session (money $0 → $25 mill → $125 mission
  → saved → mutated to $902 → loaded back to $125, player restored). Still
  open: the windowed 60 fps run (needs a display).
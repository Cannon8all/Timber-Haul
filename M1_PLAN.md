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

### M1.3 — Tractor + trailer
Drivable tractor (port M0 vehicle), trailer attach, load logs, haul to mill.
- Check (headless): tractor drives loop without NaN/fall-through; trailer
  follows; loaded logs stay on trailer over bumps; unload at mill → money.

### M1.4 — Farm shack + save/load
Shack = home base/spawn. Full-state save/load: terrain deformation, tree
states (standing/felled/processed), money, player/vehicle positions.
- Check (headless): save → mutate (cut tree, spend money) → load → state
  matches save exactly (terrain heights hash, money, tree states).

### M1.5 — Side missions ×3
(a) Winch a stranded car off the downlope (rope/winch force, no death —
    failure costs time/money). (b) Clear a felled tree blocking the road.
    (c) Deliver a special load before the rain window closes.
- Check (headless): each mission completes via scripted actions; failure
  paths recoverable (no softlock — GDD rule).

### M1.6 — Weather: mud
Rain state softens terrain: deeper ruts, less traction, visual tint.
- Check (headless): rut depth under identical wheel passes, dry vs wet,
  wet ≥ 1.5× dry; traction loss observable in accel test.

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
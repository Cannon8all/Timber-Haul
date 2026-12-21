# Milestone 0 Spike Plan & Results — "Downhill" logging game

**Status: COMPLETE — VERDICT: GO** (headless physics/logic pass; rendering pass pending on a GPU box)
**Date:** 2026-12-21
**Engine:** Godot 4.8-stable (installed at `~/tools/godot/Godot_v4.8-stable_linux.x86_64`)
**Project:** `downhill-spike/` in the workspace

---

## 1. Goal

Validate the three riskiest systems of the game concept **before** committing
to Milestone 1, per GDD §9:

1. **Deformable voxel terrain** — can a tractor leave persistent ruts at 60 fps?
2. **Destructible/fellable trees** — can segmented trunk physics fell, land,
   and stay stable?
3. **Combined stress** — all of it at once, without explosions or hitches.

## 2. Go/No-Go criteria (as defined before running)

| Check | Threshold | Result |
|---|---|---|
| Avg physics-tick work (logic+script) | < 4 ms | **0.06 ms** ✅ |
| Max physics-tick work | < 16 ms | **0.42 ms** ✅ |
| Avg terrain rebuild | < 6 ms | **0.52 ms** ✅ |
| Max terrain rebuild | < 20 ms | **1.07 ms** ✅ |
| All scheduled trees fall after cut | 3/3 | **3/3** (3.05s / 1.97s / 0.85s) ✅ |
| Standing trees don't move before cut | drift < 0.1 m | **0.00 m** ✅ |
| Physics stability (no NaN/explosions/tunneling) | clean | **clean** ✅ |

Exit code 0 = all pass. The harness prints a JSON report and writes it to
`user://benchmark_report.json`.

## 3. How to run

```bash
# Full benchmark (headless, ~30 s): exits 0 on GO, 2 on NO-GO
~/tools/godot/Godot_v4.8-stable_linux.x86_64 --headless --path downhill-spike

# Smoke tests
... --headless --path downhill-spike res://scenes/droptest.tscn   # terrain collision
... --headless --path downhill-spike res://scenes/treetest.tscn   # tree standing stability

# Rendering/FPS pass (needs a GPU box with a display):
godot --path downhill-spike
```

## 4. What the harness simulates

- 64×64 heightfield @ 0.5 m cells (32×32 m hill), voxel-quantized to 0.25 m.
- A `VehicleBody3D` tractor (1.8 t, 4 wheels) loops a dirt-road circuit,
  deforming terrain under each wheel (rut accumulation via raw-height buffer).
- 5 segmented trees (6–8 rigid-body trunk segments, hinge joints).
- 3 trees are "cut" at t=6/12/18 s: stump joint unlocks, impulse applied,
  fall direction follows the terrain gradient (downhill).
- Boundary walls keep the tractor on the map.

## 5. Findings (the valuable part)

### F1 — Chunked rebuild is mandatory; full-grid rebuild is too slow in GDScript
A full 64×64 mesh+trimesh rebuild costs **~20 ms** in GDScript (a guaranteed
frame hitch). With **8×8-cell chunks rebuilt only when quantized heights
actually change**, the same work costs **0.2–1.1 ms** per rebuild and the
tractor drives smoothly. → Confirms GDD §8: hot paths stay chunked; consider
C#/GDExtension if chunk counts grow.

### F2 — Rut accumulation needs a raw float buffer
Quantizing every deform call meant thin ruts never accumulated (each 0.012 m
rut rounded back to the same 0.25 m step). Fix: accumulate in `raw_heights`,
quantize into `heights`, rebuild only when the quantized value changes.
Bonus: this gate cut rebuilds from 601 → 231 per run.

### F3 — ConcavePolygonShape3D is single-sided by default
Balls/tractors fell straight through terrain until
`shape.set_backface_collision_enabled(true)` was set. **Trap worth remembering
for every terrain/trimesh in this project.** (Raycasts miss backfaces too.)

### F4 — Standing trees must not be simulated as free rigid chains
A chain of locked rigid bodies **creeps/collapses under gravity** (observed
drift up to 7 m over 30 s) even with all joints locked — iterative solvers
don't hold long chains perfectly. Fix: **freeze standing trees** (zero physics
cost, zero drift) and unfreeze on cut. This is also how the real game must do
it: hundreds of standing trees cost nothing until felled.

### F5 — Fall direction is cutter-driven, not terrain-driven
Design rule (confirmed): **the tree falls in the direction the cutter is facing
at the moment of the cut** — the player's look direction, or a machine's heading
when its saw reaches the trunk. The tree always falls away from the cutter, so
positioning selects the fall line. Implementation: `cut_fell(fall_dir)` rotates
the tree node so the stump hinge frame aligns with the requested direction,
then impulses the crown along it. Verified by probe: 6 facings (4 cardinal +
2 diagonal) all landed with dot=1.00 against the requested direction.
Terrain still matters for the *run*: an impulse toward uphill made the tree
wobble back upright, so uphill fells stall/kick back — a skill/risk element.

### F6 — HeightMapShape3D is centered on the node origin
Easy off-by-half-map bug when placing trees/vehicles relative to it. Trimesh
per chunk avoids the issue entirely (and deforms cleanly).

### F7 — Headless validates physics/logic only
Frame-time numbers here measure script+physics work. The rendering pass
(chunk mesh draw calls, shadow cost, 6-player sync) still needs a GPU run —
that's the one remaining Milestone 0 item.

### F8 — Two silent jams killed every fall before direction was trusted
1. **Stump anchor collision:** the trunk's bottom corners clip the anchor
   cylinder as the tree tips, jamming the fall at ~6°. Fix: the anchor is a
   joint mount only — `collision_layer = 0`.
2. **Hinge limit sign:** the fall direction corresponds to *positive* rotation
   in the joint frame; the original limits (-1.9..0.1) stopped the tree at the
   +0.1 backstop (~5.7° ≈ 0.8 m crown travel). Fix: limits (-0.1..1.9) with
   the backstop on the cutter side. Lesson: verify joint sign conventions
   empirically with a probe scene, don't trust the math's sign.

## 6. Verdict & next steps

**GO.** All mechanics hold together with large headroom (tick work is 60×
under budget). Next:

1. **GPU rendering pass** on a real display: run the same benchmark windowed,
   verify 60 fps with 6 players' worth of chunk meshes (stretch: duplicate
   terrain instances).
2. Milestone 1 vertical slice per GDD §9: farm shack, chainsaw interaction,
   mill selling loop, save/load.
3. Carry F1–F6 into Milestone 1 architecture notes (chunking, raw-buffer
   deformation, frozen standing trees, backface flag).

## 7. File map

```
downhill-spike/
├── project.godot
├── scenes/
│   ├── benchmark.tscn    # main stress scenario (harness)
│   ├── droptest.tscn     # smoke: terrain collision
│   └── treetest.tscn     # smoke: tree standing stability
└── scripts/
    ├── benchmark.gd      # orchestrator: tractor, cuts, metrics, JSON report
    ├── voxel_terrain.gd  # chunked deformable heightfield (F1/F2/F3 fixes)
    ├── felling_tree.gd   # segmented trunk, frozen-until-cut (F4/F5 fixes)
    ├── droptest.gd
    └── treetest.gd
```
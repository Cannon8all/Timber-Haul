# Timber-Haul

A multiplayer voxel logging sim: cut trees on a deformable hillside, haul them
with hand-me-down gear, and float the timber down the river to the sawmill.
Built toward **Godot 4.x**.

## Repository map

| Path | What it is |
|---|---|
| `GDD.md` | The full Game Design Document (v0.1): concept, pillars, core loop, world, equipment/progression, multiplayer, art/audio, technical notes, roadmap. |
| `SPIKE_PLAN.md` | Milestone 0 spike plan, go/no-go criteria, measured results (**verdict: GO**), and the engineering findings. |
| `spike/` | The working Godot 4.8 project: deformable chunked terrain, segmented felling trees, tractor ruts, and the benchmark harness. |

## Running the spike

```bash
# Full benchmark (headless, ~30 s): exits 0 on GO, 2 on NO-GO
godot --headless --path spike

# Smoke tests
godot --headless --path spike res://scenes/droptest.tscn   # terrain collision
godot --headless --path spike res://scenes/treetest.tscn   # tree standing stability

# Windowed (needs a GPU box with a display)
godot --path spike
```

The benchmark prints a JSON report and writes it to `user://benchmark_report.json`.

## Status

- [x] GDD v0.1
- [x] Milestone 0 spike — GO (physics/logic, headless)
- [ ] Milestone 0 rendering pass (60 fps with rendering, on GPU)
- [ ] Milestone 1 vertical slice
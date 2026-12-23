# Timber Haul

A voxel logging sim built toward **Godot 4.8**: fell trees on deformable,
season-soaked terrain, haul them with a hand-me-down chainsaw and tractor,
float the timber down a river past log jams, and sell it at the valley sawmill
— alone or in 1–6-player co-op. Every failure costs money or time and is
recoverable: **no deaths, no softlocks.**

## Status

| Milestone | Scope | State |
|---|---|---|
| M0 | Physics/logic spike | **GO** — measured results in `SPIKE_PLAN.md` |
| M1 | Solo vertical slice (fell → haul → mill → missions → save) | **Done** — `M1_PLAN.md` |
| M2 | World & economy (valley, river, seasons, progression, upgrades, jobs) | **Done** — `M2_PLAN.md` |
| M3 | Multiplayer co-op (ENet session, shared economy, drop-safe) | **Core done** — `M3_PLAN.md` |
| M4 | Content & polish (wood species + consolidation) | **Headless scope done** — `M4_PLAN.md` |

The full headless suite is green: **17/17 single-process tests + 3/3
two-process multiplayer tests.**

## Repository map

| Path | What it is |
|---|---|
| `GDD.md` | Game Design Document (v0.1): concept, pillars, core loop, world, equipment/progression, multiplayer, roadmap. |
| `M1_PLAN.md` … `M4_PLAN.md` | Per-milestone increment plans, headless checks, and definitions of done. |
| `SPIKE_PLAN.md`, `spike/` | Milestone 0 spike: plan, measured results (**GO**), and the benchmark project. |
| `PLAYABLE_PLAN.md` | Build plan from M4 onward: phases 0–9 to a playable, shippable game. |
| `MAP.md`, `timber_haul_map.png` | 1 km x 1 km world map: locations, routes, build order. |
| `game/` | The Godot 4.8 game project (main scene `res://scenes/game.tscn`). |

## The game (`game/`)

Open `game/project.godot` in the Godot 4.8 editor, or run headless:

```bash
godot --headless --path game        # imports the project
godot --path game                   # windowed play (needs a display)
```

Key systems, each with a headless test:

- **Terrain** — deformable heightfield in hill *and* valley shapes, with
  mud/wetness that changes traction.
- **Felling** — segmented rigid-body trees on hinge joints that tip and land.
- **River** — water, buoyant logs that drift, and log jams you must clear.
- **Seasons** — a cycle that drives ground wetness and visuals.
- **Economy** — progression tiers, purchasable farm upgrades, a jobs board,
  and wood species with distinct market values.
- **Multiplayer** — an ENet co-op session with a shared wood pool that survives
  a player dropping.

## Testing

Everything runs headless. Put `godot` (4.8) on PATH or set `GODOT`.

### Single-process suite — 17 tests

```bash
cd game
for t in slice mill tractor save mission mud playthrough \
         valley river jam season progression upgrade jobs_board \
         valley_world coop_session wood_species; do
  godot --headless --path . res://scenes/${t}_test.tscn
done
```

Each prints `=== … verdict: PASS ===` and exits 0 (2 on failure).

### Two-process multiplayer tests — 3 tests

These spawn a real ENet server **and** client as separate processes over
localhost, so they exercise actual networking, not a simulation:

```bash
cd game
GODOT=godot ./tests/mp_join_test.sh         # a client joins the session
GODOT=godot ./tests/mp_econ_test.sh         # haul wood -> shared pool -> broadcast back
GODOT=godot ./tests/mp_disconnect_test.sh   # a dropped player never softlocks the session
```

`tests/mp_server.tscn` / `mp_client.tscn` are the host/join scenes; the server
is authoritative for the roster and the shared wood pool.

## Manual-polish backlog (needs a display)

Handed off for windowed playtesting — not verifiable headless:

- Per-species tree/log visuals, foliage, seasonal colour grading.
- Audio: chainsaw, felling thud, river, mill, UI.
- HUD: wood / money / season / tier readouts; an on-screen jobs board.
- Camera & control feel; a performance pass with many standing trees.
- The M1 "60 fps with rendering" check (needs a GPU box).
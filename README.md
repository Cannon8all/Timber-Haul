# Timber Haul

A voxel logging sim built toward **Godot 4.8**: fell trees on deformable,
season-soaked terrain, haul them with a hand-me-down chainsaw and tractor,
float the timber down a river past log jams, and sell it at the valley sawmill
— alone or in co-op. Every failure costs money or time and is
recoverable: **no deaths, no softlocks.**

## Status

| Milestone | Scope | State |
|---|---|---|
| M0 | Physics/logic spike | **GO** — measured results in `SPIKE_PLAN.md` |
| M1 | Solo vertical slice (fell → haul → mill → missions → save) | **Done** — `M1_PLAN.md` |
| M2 | World & economy (valley, river, seasons, progression, upgrades, jobs) | **Done** — `M2_PLAN.md` |
| M3 | Multiplayer co-op (ENet session, shared economy, drop-safe) | **Core done** — `M3_PLAN.md` |
| M4 | Content & polish (wood species + consolidation) | **Headless scope done** — `M4_PLAN.md` |
| P1–8 | `PLAYABLE_PLAN.md`: playable valley, roads, river, weather, map & compass, art & sound, co-op | **Done** |
| P9 | Release: exports, five-player playtest, docs | **In progress** — Linux build ships (`game/build/linux/TimberHaul.x86_64`, smoke-tested); Windows waits on an editor with Windows export support; playtest needs humans |

The full headless suite is green: **36 single-process tests + 4 two-process
multiplayer tests** (`mp_coop_game_test` runs two whole game scenes, host and
client, over localhost).

## Repository map

| Path | What it is |
|---|---|
| `GDD.md` | Game Design Document (v0.1): concept, pillars, core loop, world, equipment/progression, multiplayer, roadmap. |
| `M1_PLAN.md` … `M4_PLAN.md` | Per-milestone increment plans, headless checks, and definitions of done. |
| `SPIKE_PLAN.md`, `spike/` | Milestone 0 spike: plan, measured results (**GO**), and the benchmark project. |
| `PLAYABLE_PLAN.md` | Build plan from M4 onward: phases 0–9 to a playable, shippable game. |
| `MAP.md`, `timber_haul_map.png` | 1 km x 1 km world map: locations, routes, build order. |
| `CREDITS.md` | The one style (flat-shaded low-poly), the fact that every asset is generated in code, and each asset family's license. |
| `BUGS.md` | Playtest findings, each with its fix or the reason it waits. |
| `game/` | The Godot 4.8 game project (main scene `res://scenes/game.tscn`). |

## The game (`game/`)

Open `game/project.godot` in the Godot 4.8 editor, or run headless:

```bash
godot --headless --path game        # imports the project
godot --path game                   # windowed play (needs a display)
```

### Controls

| Input | Action |
|---|---|
| W A S D | walk / drive |
| Mouse | look / steer |
| E | cut, carry, load, unload, deliver |
| Left mouse / F | saw (hold near a trunk) |
| V | tractor seat |
| M | valley map overlay |
| Esc | pause, save, quality presets |

Key systems, each with a headless test:

- **Terrain** — deformable heightfield on the 1 km valley of `MAP.md`, with
  mud/wetness that changes traction and firm gravel roads that take no ruts.
- **Felling** — segmented rigid-body trees on hinge joints that tip and land,
  with notches, wedges and a three-tier conifer silhouette.
- **River** — carved channel, buoyant logs that drift on the real path, log
  jams you must clear, and a bridge deck over the crossing.
- **Seasons & weather** — a cycle that drives wetness, frost tint and rain.
- **Economy** — progression tiers, purchasable farm upgrades, a jobs board,
  and wood species with distinct market values.
- **Sound & effects** — every sound synthesised at startup (engine note that
  pitches with speed and load, saw, creak, crash, thud, rain); sawdust, mud
  spray and season-tinted leaves; low/medium/high presets move mesh, shadows
  and particles together.
- **Multiplayer** — host or join from the menu; the host owns the session,
  partners appear as markers, delivered hauls feed a shared pool, and a drop
  is cleaned without softlocking the goal.

## Testing

Everything runs headless. Put `godot` (4.8) on PATH or set `GODOT`.

### Single-process suite — 36 tests

```bash
cd game
ls scenes/*_test.tscn | sed 's|scenes/||;s|\.tscn||' | while read t; do
  godot --headless --path . res://scenes/${t}.tscn
done
```

Each prints `=== … verdict: PASS ===` and exits 0 (1 on failure).

### Two-process multiplayer tests — 4 tests

These spawn real ENet peers as separate processes over localhost, so they
exercise actual networking, not a simulation:

```bash
cd game
GODOT=godot ./tests/mp_join_test.sh         # a client joins the session
GODOT=godot ./tests/mp_econ_test.sh         # haul wood -> shared pool -> broadcast back
GODOT=godot ./tests/mp_disconnect_test.sh   # a dropped player never softlocks the session
GODOT=godot ./tests/mp_coop_game_test.sh    # two whole game scenes: join, haul, see each other, drop
```

`tests/mp_server.tscn` / `mp_client.tscn` are the session host/join scenes;
the server is authoritative for the roster and the shared wood pool.

## What still needs a human (or a second machine)

Headless tests cannot prove feel or hardware truth. Open items, tracked in
`BUGS.md`:

- Windowed FPS regression on the 1 km map (perf pass with a display).
- Playtest bug #2: logs occasionally refuse to load onto the trailer bed.
- Tractor-sinking re-playtest after the 3.1 rescue fix.
- `PLAYABLE_PLAN.md` 8.2 beyond presence: partner *markers* sync, but
  vehicles, trees, logs and terrain ruts are still simulated per machine;
  full authoritative world sync is the next co-op increment.
- `PLAYABLE_PLAN.md` 8.5: co-op on two real computers with simulated lag.
- `PLAYABLE_PLAN.md` 9.2: five new players play it; fix what stops them.
- Windows export: `game/export_presets.cfg` carries a ready Windows preset,
  but this headless Linux editor build discards Windows-platform presets at
  detection time (Linux and Android presets are accepted), so the .exe must
  be built from a machine whose editor supports it. The Linux build above
  was found to ship an editor-only class in the menu script and that trap
  is fixed; re-run the smoke test after any export.
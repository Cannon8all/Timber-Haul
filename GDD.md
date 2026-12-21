# GDD — "Downhill" (working title)

**Genre:** Multiplayer voxel logging sim / sandbox with progression
**Engine:** Godot 4.x
**Scope:** Small/indie team
**Players:** 1–6 (co-op focused), online multiplayer
**Version:** 0.1 — design draft

---

## 1. High Concept

You inherit a struggling hillside farm and a rusted, hand-me-down chainsaw.
The only resource that matters is timber — and the only way off this mountain
is to cut it, drag it, and float it down the river to the sawmill in the valley.

A grounded, physics-heavy logging game in a fully voxel world where the terrain
deforms under your machines and every tree falls exactly where you make it fall.
Solo play is a story of scraping by and building an operation from junk;
multiplayer turns that struggle into a shared, chaotic logging camp.

**Elevator pitch:** *"MudRunner meets Minecraft, with a chainsaw."*

---

## 2. Design Pillars

1. **Weight & consequence** — Machines are heavy, trees are heavy, mistakes are
   visible. Terrain dents, tractors bog down, felled trees block roads you cut
   through. Every action costs fuel, time, or repair money.

2. **The mountain fights back** — The world itself is the main challenge.
   Steep hills, soft dirt roads, mud, and rivers that punish careless planning.
   Reading the terrain *is* the gameplay.

3. **From junk to empire** — You start with a hand-me-down chainsaw and an
   ancient tractor. Every upgrade is earned. The farm and your gear bank are
   the persistent progress bar.

4. **A living valley, not just a map** — Villagers, haulers, and rivals around
   the mill and the farm give you side jobs and small stories. The world feels
   inhabited even in single-player.

5. **Shared struggle (multiplayer)** — Co-op is not optional garnish; rope
   chains, two-man fells, and hauling convoys are designed for multiple players
   to coordinate — or fail spectacularly together.

---

## 3. Core Loop

### Minute-to-minute loop
1. **Read the slope** — Scout a stand of trees, plan felling direction and
   skid paths around the terrain.
2. **Cut** — Wedge, notch, fell. Watch the tree fall (voxel fracture, debris,
   terrain dent on impact).
3. **Delimb & buck** — Strip branches, cut to transport length.
4. **Skid/hook** — Attach logs to tractor (chain, boom, or trailer). Drag or
   tow to the road.
5. **Load & haul** — Load trailer, drive down the deformable dirt roads to the
   valley — or to a river access point.
6. **Float or sell** — Drop logs in the river, they float downstream to the
   mill (free but slow/lossy: logs can snag on rocks). Or drive to the mill and
   sell directly (fast but fuel and road wear).
7. **Spend** — Sell timber → pay fuel, repairs, farm upkeep → buy better gear.

### Session loop (30–90 min)
- Check the farm board (contracts, side missions, weather forecast).
- Pick a work site based on distance, slope, tree value, and your gear's limits.
- Work the site, manage fuel and fatigue, haul out before weather turns.
- Evening: sell/score at the mill, upgrade, accept next day's jobs.

### Long-term loop (campaign / season)
- Pay off the farm debt → buy land and better stands → buy modern equipment
  (harvester, forwarder, loader) → unlock the far side of the valley →
  industrial-scale operation with convoys and river booms.

---

## 4. The World

### 4.1 Map layout (one shared world)

```
        [NORTH RIDGE]        high, rocky, sparse valuable trees
             |
   [WEST BENCHES] — the main hills where you start cutting
             |
 [FARM homestead] — your property: barn, shed, repair bench, fuel barrel
             |
   [MIDDLE VALLEY] — dirt roads, creek crossings, the village, the mill road
             |
 [RIVER + SAWMILL] — south, low ground, water, docks, floating log boom
             |
        [SOUTH FLATS] — late-game land, rival company, deep river
```

- **Scale target (indie):** ~2×2 km of playable hill-and-valley. Dense enough
  that slopes matter, small enough for a small team to hand-craft landmarks.
- **Key landmarks (hand-authored):** the homestead farm, the muddy switchback
  road, a bog that traps unloaded trailers, the old rope bridge, the mill town,
  the river rapids.

### 4.2 Voxel terrain & deformation

- **Voxel resolution:** 0.25 m voxels (fine enough for tree stumps and ruts,
  coarse enough for perf). Chunked 32³ or 64³ voxel grids.
- **Deformation model:** digging, blasting (none — keep it simple), and
  vehicle weight displace voxel columns. Tires/ruts leave persistent
  heightmap scars on dirt roads; mud layers (soft voxels) deform further
  when wet. Rain raises mud state and reduces traction.
- **Physics:** voxel terrain is visual + collision source; vehicles and logs
  use rigid-body physics against it. Avoid full voxel rigid-body destruction
  (perf trap for an indie team) — deform the heightfield/surface layer
  instead of chunk-wide voxel collapse.
- **Persistence:** deformation is saved per chunk. Roads improve or worsen
  across sessions; multiplayer sessions share the same world state.

### 4.3 Destructible trees

- **Tree structure:** trunk = stack of segments (voxel-ish cylinders), each
  with wood type, diameter, and mass. Branches are lightweight props.
- **Felling:** player cuts at chosen height. Cut depth and wedge usage affect
  hinge integrity. **Fall direction = the direction the cutter is facing at the
  moment of the cut** — the player's look direction with a saw, or the heading
  a machine is traveling when its saw reaches the trunk. The tree always falls
  away from the cutter, so positioning behind it selects the fall line; notch
  angle trims it slightly and slope influences how the tree runs once the hinge
  breaks (an uphill-facing fell can stall or kick back — a skill/risk element,
  never a death). On impact: trunk bounces, rolls downhill, branches shear, and
  the ground dents where the crown lands.
- **Processing state:** standing → felled → delimbed → bucked → loaded →
  delivered. Each state has different value, weight, and handling.
- **Stumps** remain and can be pulled (later-game winch/tractor upgrade).

### 4.4 Rivers & floating

- Logs dropped into the river gain buoyancy and current flow. They collide
  with each other and with rocks — **log jams are a feature** (both a hazard
  and a multiplayer puzzle: clear the jam with a rope/boat).
- Mill accepts floating deliveries at a discount (float time = fuel saved);
  direct mill delivery pays full price.
- Seasonal flow: spring melt = fast water (easy floats, jam risk), summer =
  low water (logs beach on sandbars).

---

## 5. Player, Equipment & Progression

### 5.1 The starting kit (hand-me-downs)

| Item | State | Notes |
|---|---|---|
| Chainsaw "Old Bess" | Underpowered, stalls on hard wood | Fuel-hungry, needs tuning (mini-game optional) |
| Small tractor | Weak winch, no PTO attachments | Your only hauling power at start |
| Trailer (2-log) | Rusted, occasionally breaks a chain | Free with the farm |
| Hand tools | Axe, wedge kit, peavey | Felling finesse, clearing |

### 5.2 Progression tree

```
Tier 0: Hand-me-downs          Tier 2: Used pro gear
  chainsaw, small tractor,       mid-size saw, 4x4 skidder,
  2-log trailer                  8-log trailer, winch upgrade

Tier 1: First upgrades         Tier 3: Modern operation
  tuned chainsaw, chain         forwarder, loader, harvester
  upgrade, fuel canister,        (unlockable via contracts),
  better rope                   radio dispatch board

Tier 1.5: Farm investments (spend at the farm, not on yourself)
  bigger barn (trailer parking), sawbench (buck faster),
  fuel storage, dog (finds lost logs), farm hand (NPC auto-collector,
  late-game convenience)
```

- **Money sinks:** fuel, repairs (wear is per-part: engine, chains, tires,
  winch), insurance for risky hauls, farm upkeep, land purchases.
- **No levels/XP** — progression is purely economic + equipment. Skills stay
  with the player.

### 5.3 Story-driven side missions (light narrative layer)

Characters around the valley post jobs on the farm board / mill board. Each
is a small scripted scenario built from existing systems (no new game modes):

- **The stranded car** — A farmer's truck slid off a downed slope. The only
  way in is felling a leaning tree that blocks the path; then winch the car
  out without tipping your tractor.
- **The schoolbus load** — One perfect, huge tree for a town beam. Must be
  delivered whole and undamaged (no bucking allowed).
- **Rival sawyer** — An NPC company camps on your best stand; contracts race
  you for the same timber (single-player: NPC AI crew; MP: rival players).
- **Spring jam** — The mill's intake is blocked by last year's jam; clear it
  with rope and torque before the delivery season.
- **Storm warnings** — Weather system: before a storm, certain slopes are
  "unsafe"; finishing a job before the storm pays a bonus, ignoring it risks
  a washed-out road.

These missions are **optional, repeatable variants** of core mechanics — cheap
for a small team, and they teach the player to use equipment creatively.

---

## 6. Multiplayer Design

### 6.1 Model

- **Drop-in co-op, 1–6 players**, peer-hosted or small dedicated server
  (Godot ENet high-level multiplayer; keep sim authoritative on host).
- Persistent shared world: terrain deformation, trees cut, and river logs are
  shared state. Player farms/earnings are per-player (shared farm optional
  toggle for "family logging crews").

### 6.2 Designed-for-co-op mechanics

- **Two-person felling:** one saws, one wedges/holds rope — faster, safer.
- **Roping:** logs can be chained to each other and pulled as a team; a
  team can yank a stuck log (or a stuck car) out of a ditch.
- **Convoy hauling:** multiple trailers + tractor(s) on the mountain road;
  slower but far more profit per trip — invites a lead driver and a spotter.
- **River crews:** one player floats logs, one clears jams from a punt.
- **Chat/radio:** short-range radio with proximity chat (fits the theme,
  cheap to implement, great emergent comedy).

### 6.3 Anti-griefing / fairness

- Money and equipment are per-player; no stealing.
- Shared world edits only ever *improve or degrade* the map (deform), never
  destroy player-owned structures (farms, sheds are protected volumes).
- Host migration fallback: if host leaves mid-session, session becomes
  invite-only single-player save.

---

## 7. Art & Audio Direction

### 7.1 Visual style

- **Stylized voxel**, not Minecraft-purist: chunky terrain voxels with
  smooth-shaded normals; trees as voxel-fractal models (procedural per-species);
  vehicles as low-poly/voxel-mix with real physics rigs.
- **Palette:** muted pine greens, wet brown dirt, grey stone, warm farmhouse
  light. Seasons tint the whole world (autumn = amber hills; winter = frozen
  mud, best traction).
- Camera: first-person + smooth orbit for hauling; a binocular "scout" zoom
  for planning fells.

### 7.2 Audio

- The signature is **weight**: chainsaw pitch loading up in thick wood, the
  crack and *long* creak of a falling crown, the boom of impact, tractor
  gears whining on a hill. Minimal music; ambient wind, river, distant
  birds. Sound = feedback for physics.

---

## 8. Technical Notes (Godot 4.x)

| Area | Approach |
|---|---|
| Voxel engine | Custom chunk system: greedy meshing, surface + deformation layers. Evaluate **Zylann's voxel tools** or a hand-rolled chunk mesher; budget 1 dev-week spike before committing. |
| Terrain physics | Terrain as `ConcaveSDFCollider`-style or heightfield collision; vehicles as `VehicleBody3D` with raycast suspension (proven, cheap). |
| Trees | `RigidBody3D` trunk segments with breakable joints; procedural species via seed. LOD: full physics only near player. |
| Deformation | Modify voxel column heights + rebuild chunk mesh (dirty-chunk queue); avoid full rigid-body voxel collapse. |
| Water/floats | Godot's `FluidRigidBody3D`-style buoyancy or simple per-log buoyancy raycasts; river as a flow field for current forces. |
| Multiplayer | High-level MP with RPCs for jobs, vehicles (low-freq state sync), and world edits; deterministic-enough felling on host with client prediction for saw audio/anim only. |
| Perf targets | 60 fps @ 1080p, 6 players, 4 concurrent physics-heavy scenes (felling + haul + river). |
| Risks | Voxel deformation perf (biggest risk — spike first); tree physics jitter with many segments; MP + physics determinism. Mitigate with aggressive LOD and "physics only near players." |

### 8.1 Engine fit assessment — is Godot right for this game?

**Verdict: yes, with two commitments — Jolt physics and native code for hot paths.**

What Godot 4 does well for this project:
- **Vehicle physics:** `VehicleBody3D` + the **godot-jolt** physics plugin is
  a proven, cheap base for tractors/trailers with raycast suspension. Jolt is
  also far more stable than the default Godot physics for the heavy,
  stacked-body scenes (logs, rope pulls) this game needs.
- **Multiplayer at this scale:** high-level ENet MP with RPCs is comfortable
  for 1–6 players in co-op; a full-blown netcode stack would be overkill.
- **Iteration speed:** fast editor, easy tooling for a small team — huge for
  an indie scope.
- **Rendering:** Forward+/Mobile renderers handle chunked voxel meshes fine
  at our scale; deformation = dirty-chunk remeshing, which is a solved pattern.

Where Godot is *not* turnkey (and the cost):
- **No built-in voxel engine.** Terrain chunks, greedy meshing, and the
  deformation layer must be built or adapted (Zylann's voxel tools, or
  hand-rolled). This is the main "custom engine" tax — budgeted in
  Milestone 0.
- **GDScript is too slow for per-voxel work.** Commit early: meshing,
  deformation, and river flow fields go in **C# or GDExtension (C++/Rust)**.
  Keep GDScript for game logic/UI only.
- **Tree physics with dozens of breakable segments** can jitter — mitigated
  by simulating full physics only near players (already in the plan).

Honest alternatives comparison:
- **Unity:** more off-the-shelf voxel examples and a bigger asset ecosystem —
  but licensing friction and slower iteration; nothing in this design *needs*
  Unity.
- **Unreal:** best-in-class physics (Chaos) out of the box, but heavy for a
  small team and its voxel story is equally custom.

Conclusion: Godot 4 + Jolt + native-code hot paths is the right call for a
small team; the risk is concentrated and testable in the Milestone 0 spike
rather than spread across the project.

---

## 9. MVP / Roadmap

### Milestone 0 — Spike (2–3 weeks)
- One chunk of deformable terrain + a tractor that leaves ruts.
- One tree that can be cut and falls with hinge physics.
- **Kill criterion:** if felling + deformation can't hold 60 fps, rethink
  resolution before anything else.

### Milestone 1 — Solo vertical slice (3–4 months)
- 1 hill, farm shack, chainsaw + tractor + trailer, sell at mill.
- 1 weather state (mud), 3 side missions, save/load.

### Milestone 2 — World & economy (3 months)
- Full valley, seasons, river floating + jams, progression tiers,
  farm upgrades, story board.

### Milestone 3 — Multiplayer (2–3 months)
- Co-op session, shared world edits, rope/convoy mechanics, proximity radio.

### Milestone 4 — Content & polish
- More species, more missions, rival NPC company, QoL (radio dispatch, map
  planner), audio pass.

---

## 10. Open Questions (next design pass)

1. ~~Death/failure stakes~~ — **RESOLVED: no death.** The player never dies.
   A bad fell, a rollover, or a failed mission costs money, time, or a
   broken part — never a life. Worst case: the tractor rolls; you walk home,
   lose the day's haul, and try again smarter. (Design implication: failure
   must always leave a *recoverable* path — no softlocks, ever.)
2. How punishing should mud/bog be? (Recommend: recoverable with rope/winches
   and a buddy — never a hard softlock.)
3. Does the NPC rival company ever become a *multiplayer faction*? (Late-game
   decision.)
4. Real-world logging accuracy vs. gamey fun — where's the line? (Current
   answer: real physics feel, gamey economy pacing.)
5. Name: "Downhill" is a placeholder. Alt candidates: *Heartwood*, *Old Bess*,
   *The Long Haul*, *Timber & Traction*, *Greased Wheel*.

---

*End of GDD v0.1 — next step: review, then a Milestone 0 spike plan.*
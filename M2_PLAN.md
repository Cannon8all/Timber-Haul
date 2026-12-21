# Milestone 2 Plan — World & Economy

GDD Milestone 2: *"Full valley, seasons, river floating + jams, progression
tiers, farm upgrades, story board."* Built the same way as M1: each increment
is implemented against the real systems, then proven by a dedicated headless
test scene before it is committed. **No deaths, no softlocks** still holds —
every failure/obstacle costs money/time and is recoverable.

Standing rules carried from M1: chunked dirty-queue terrain rebuilds, raw-float
rut accumulation, frozen-until-cut trees, headless = logic/physics validation,
push at every `.1` interval once headless-verified.

Regression guard: the M1 vertical slice (`game.tscn`, dome hill) stays intact so
`slice/mill/tractor/save/mission/mud/playthrough` tests keep passing. M2's valley
is a `VoxelTerrain` shape (`terrain_shape = "valley"`) built and verified in its
own scenes; folding the valley into the main world is a later integration step.

---

### M2.1 — Valley terrain
A larger world shaped as a river valley: a meandering low channel (the river)
with valley walls rising on both sides, plus gentle rolling hills.
- Check (headless): `valley_test.tscn` — generate a valley; the mean ground
  height at the river centerline is clearly lower than at the walls (channel
  < banks by a wide margin), the lowest band tracks the meander, and the world
  is valley-shaped (height rises monotonically-ish away from the channel).

### M2.2 — River water + log floating
Water surface in the channel; a log placed on the river floats and drifts
downstream (buoyancy + current), recoverable if it beaches.
- Check (headless): drop a log in the river; it stays near the surface and its
  downstream progress over N seconds is clearly positive (current carries it);
  a log on dry land does not drift.

### M2.3 — River jam
A jam of logs blocks the channel; flow/passage is stopped until the jam is
cleared (cut/rope it apart). Clearing restores passage — no softlock.
- Check (headless): a log floating toward the jam is stopped/held by it; after
  the jam is cleared the log passes through; clearing is always possible.

### M2.4 — Seasons
A season state (e.g. spring/summer/fall/winter or wet/dry) that changes terrain
behaviour (wetness/traction like M1.6) and a visual tint, cycling or settable.
- Check (headless): setting the season changes `wetness`/traction and the tint
  accordingly; switching back restores the dry baseline.

### M2.5 — Progression tiers
Work (logs delivered / money earned) advances a tier/level that unlocks
content; shown to the player.
- Check (headless): delivering/selling advances XP; crossing a threshold raises
  the tier and unlocks the next thing; tier never regresses below earned.

### M2.6 — Farm upgrades
Purchasable upgrades at the farm (e.g. tractor power, trailer capacity, saw
speed) that measurably change the sim.
- Check (headless): buying an upgrade deducts money and its effect is observable
  (e.g. trailer capacity increases, tractor accel/power changes); can't buy
  without funds (no softlock — just wait/earn).

### M2.7 — Story / jobs board
A board near the shack listing available jobs (the side missions + future
contracts); accepting/handing in updates it.
- Check (headless): the board lists jobs; completing one removes/updates it;
  the board always offers at least one job (no dead end).

---

## Definition of done (M2) — ACHIEVED
All seven increments pass their headless checks with no regressions in the M1
suite (full suite **14/14 green**). The integrated valley world
(`valley_world.gd`) wires terrain + river (water / float / jam) + seasons +
economy (progression → upgrades & jobs) together, verified by
`valley_world_test.tscn` (9/9 wiring checks). Multiplayer (M3) and
content/polish (M4) follow.
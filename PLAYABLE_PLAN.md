# Timber Haul: build plan

## Goal
A new player can start the game, fell a tree, cut it into logs, haul them,
sell them and buy an upgrade, and wants to do it again. Target map: 1 km x 1 km.

## Rules for every step
- One step per session. Commit before starting the next.
- A step is done only when it works in `game.tscn` with keyboard and mouse.
- Headless tests are a safety net, not proof that a step is done.
- State which files will change and wait for approval.
- Finish with exact in-game instructions for checking the work.
- Don't add features that aren't in the current step.

## Phase 0: Baseline
0.1 Play the current game for 15 minutes. Write every bug in `BUGS.md`.
0.2 Run the existing tests and record which pass.
0.3 Switch 3D physics to Jolt. Retest driving and felling, since joint behavior
    may change.
0.4 Add an F3 overlay: FPS, loaded chunks, rigid body count, player position.
- Done when: you have a bug list, a test result and FPS figures to compare against.

## Phase 1: Code and world foundation
1.1 Split `game.gd` into `world.gd`, `economy.gd`, `hud.gd`, `save_system.gd`
    and `interaction.gd`. No behavior changes.
1.2 Make one economy object the only owner of money. `game.gd` and
    `upgrades.gd` currently each keep their own.
1.3 Separate terrain data (heights, ruts) from chunk nodes (mesh, collision).
1.4 Stream chunks: load within 100 m, free beyond 130 m, limit builds per frame.
1.5 Build chunk data on worker threads; add nodes on the main thread.
1.6 Add a low-detail mesh for distant ground, without collision.
1.7 Make the visible ground and collision use the same vertex heights
    (`_rebuild_chunk` averages them for the mesh but not for collision).
1.8 Save only changed chunks, with a new save version number.
1.9 Grow the map to 1 km.
- Done when: you can drive corner to corner without falling through or long
  stutters, and ruts survive leaving, saving and loading.

## Phase 2: Felling
2.1 Split the forest into regions with stable tree IDs.
2.2 When the player is near, swap a scenery tree for a cuttable one.
2.3 Use one rigid body per trunk instead of a chain of jointed segments.
2.4 Make standing trees solid to the player and tractor.
2.5 Add a notch cut to aim the fall, then a back cut.
2.6 Buck the fallen trunk where the player chooses (no random log spawning).
2.7 Use `wood_species.gd` for tree looks and prices.
2.8 Save felled tree IDs, stumps and logs.
- Done when: any nearby tree can be cut, falls where aimed, and stays cut.

## Phase 3: Tractor and trailer
3.1 Tune the tractor: acceleration, braking, reverse, steering at speed.
3.2 Replace the follower trailer with a physics body and a hitch. The old joint
    was unreliable, so prototype this first and tune it under Jolt.
3.3 Let logs rest on the bed under gravity, with stakes, so bad driving spills.
3.4 Add collisions between logs, trailer, tractor and trees.
3.5 Add hitch/unhitch, a manual flip-recovery key and a tow-home fee.
3.6 Make mud affect the trailer as well as the tractor.
- Done when: a full load can be hauled over hills, and careless driving has
  a visible consequence. If this isn't fun, stop and fix it here.

## Phase 4: The money loop
4.1 A sawmill screen showing each log's species, size and price.
4.2 A shop using `upgrades.gd`: trailer, engine, saw.
4.3 Apply each upgrade's effect in play. Settle trailer capacity first:
    `Trailer.MAX_LOGS` is 3, while `upgrades.gd` says 2, or 4 upgraded.
4.4 Connect `progression.gd`: XP, tiers and unlocks.
4.5 Connect `jobs_board.gd`. Each job needs a real objective in the world;
    offer only the ones that have one.
4.6 Balance: first upgrade after about 15 minutes.
- Done when: a fresh save can earn, buy, feel the improvement and take a job.
  Then have another person play it.

## Phase 5: Interface and onboarding
5.1 Main menu: new, continue, load, settings, quit.
5.2 Pause menu; mouse sensitivity, volume, graphics and key rebinding.
5.3 Context prompts ("Hold E to cut") in place of the permanent controls text.
5.4 A short first job that teaches the whole loop.
- Done when: a new player needs no explanation from you.

## Phase 6: World content
6.1 Build the map in `MAP.md`, following its build order.
6.2 Build roads with a firm surface; off-road gets muddy.
6.3 Add the river and log floating from `valley_world.gd`, `float_log.gd`
    and `river_jam.gd`, fitted to the large map.
6.4 Add seasons and weather with visible effects on ground and traction.
6.5 Add a map and compass.
- Done when: choosing a route and a logging site is a real decision.

## Phase 7: Looks and sound
7.1 Pick one low-poly style and record asset licenses in `CREDITS.md`.
7.2 Replace the player tools, trees, tractor, trailer and buildings.
7.3 Sounds: saw, engine pitch with load, tree creak and crash, logs, weather.
7.4 Effects: sawdust, mud spray, falling leaves.
7.5 Profile and set low, medium and high presets.
- Done when: it holds 60 FPS on your target computer.

## Phase 8: Co-op
8.1 Host and join from the menu. The host decides all world changes.
8.2 Sync players, then vehicles, then trees and logs, then terrain ruts.
8.3 Shared money, jobs and saves, using `coop_session.gd` where it fits.
8.4 Late join, disconnect and reconnect.
8.5 Test with two real computers and with simulated lag.
- Done when: two people finish a haul together with no visible disagreement.
- From Phase 1 on, route every world change through a single function so it
  can be synced later.

## Phase 9: Release
9.1 Export builds for Linux and Windows and test on a clean machine.
9.2 Have five new players try it; fix what stops them.
9.3 Update the README so "done" means playable.

## Later, not now
Fuel, repairs, farm upkeep, winching as a general mechanic, more vehicles,
villagers, buying land.

## Prompt for each session
    Read PLAYABLE_PLAN.md and the files relevant to step X.Y.
    Do step X.Y only. First list the files you'll change and your approach,
    then wait for my OK. When finished, tell me how to check it in-game.
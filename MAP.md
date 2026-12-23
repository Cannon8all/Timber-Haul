# Timber Haul: world map

Size 1000 m x 1000 m. Coordinates are (x east, z south) in metres from the
north-west corner. Layout drawing: `timber_haul_map.png`.
Heights and distances are starting values to tune by driving.

## Locations
| # | Name | Position | Height | What happens there | Unlock |
|---|---|---|---|---|---|
| 1 | Farm | 180, 180 | 30 m | Start, save, upgrades, jobs board | Start |
| 2 | Pine Ridge | 500, 190 | 40 m | Small pines, steep, first jobs | Start |
| 3 | Birch Wood | 240, 610 | 18 m | Mid-value wood, gentle but soft ground | Tier 2 |
| 4 | Old Forest | 850, 320 | 35 m | Big, valuable trees across the river | Tier 3 |
| 5 | Sawmill | 545, 790 | 3 m | Sell logs, fuel and repairs later | Start |
| 6 | Old Bridge | 690, 500 | 6 m | Repair job, the only way to Old Forest | Tier 2 |
| 7 | Mud Flats | 440, 830 | 4 m | Short cut to the mill that can trap you | Start |
| 8 | Log Landing | 720, 140 | 12 m | Put logs in the river | Tier 2 |
| 9 | Jam Bend | 610, 670 | 4 m | Logs jam here and must be freed | Tier 2 |
| 10 | Crossroads | 500, 520 | 14 m | Landmark where the roads meet | Start |

## Routes
- Farm to Pine Ridge: gravel, short, climbing. The tutorial haul.
- Pine Ridge to Crossroads: steep dirt short cut.
- Farm to Sawmill by the Crossroads: gravel, long and safe.
- Birch Wood to Sawmill by Mud Flats: shorter, bogs down when wet.
- Old Forest to Sawmill: over the bridge to the Crossroads, then south.
- River: free transport from Log Landing to the Sawmill, with losses at Jam Bend.

## Build order
1. Flat grey-box terrain at these heights, with roads and river. Drive every route.
2. Tune slopes so a loaded tractor can climb every gravel road.
3. Add Farm, Sawmill and Pine Ridge and finish the money loop there.
4. Add Birch Wood and Mud Flats.
5. Add the river, Log Landing and Jam Bend.
6. Add the bridge and Old Forest.
7. Add scenery, landmarks and the in-game map (M key).

## Technical notes
- Build the terrain from a saved heightmap image plus a mask image for road,
  mud and forest, so the layout can be edited without changing code.
- The current farm, mill and test trees sit in one 32 m corner of the map.
  Move them to the positions above and update the tests that rely on them.
- Keep the river bed below the water level along its whole length, stepping
  down towards the south.
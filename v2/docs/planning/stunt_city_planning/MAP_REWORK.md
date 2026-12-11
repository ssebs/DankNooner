# StuntCity Map Rework

Design + todo for the new StuntCity. Brainstorm history: [HANDOFF_MAP_REWORK.md](./HANDOFF_MAP_REWORK.md)
(describes v7, now superseded by v8.1 below).

## Why

Playtesters ride stunt races checkpoint to checkpoint and skip tricks: the current map is a flat
traffic grid with ramps as detours. The new map is **planned around the races**, SSX Tricky style:
air, rails and risky shortcuts sit on the racing line. Demo: Next Fest, Feb '27.

**Goals**
- 5 stunt/time-attack races, 60-90 s each, every one with branches (shortcut + boost line) and
  set pieces on the main line.
- Districts with identity: Island, Docks, Heights, Canals, Downtown, ring road.
- Layout stays editable: one generator owns it, re-running rebuilds Blender + Godot.
- Existing props reused as-is (32 m tile footprints, 0/90° rotations).

**Non-goals:** the 4 km Highside Island; new building art; level streaming.

**Anti-goals:** branches that are pure detours (nobody takes them); generated geometry nobody can
hand-tweak; hand edits in Godot that the next regeneration wipes.

## Decisions

| Decision | By |
|---|---|
| Rebuild terrain + roads in Blender, roads part of the terrain mesh; drop road-generator | user |
| Keep the marker-based `TrafficNetwork` (traffic reads only that, not `RoadManager`) | user, verified in `npc_traffic_manager.gd` |
| Pipeline A: generator is the source of truth → Blender build + Godot import | user |
| Layout v8.1: grid in Downtown/Canals/Docks, curves only for ring, hill roads, spillway, island track | user ("better") |
| Water: pond + dam on the hill, spillway with low-flow channel, waterfall into pool, canal to the sea | user |
| Shallow water = lowside crash; deep water = instant crash, sink through the floor; respawn at last checkpoint | user |
| Shortcuts allowed (risky) alongside boost lines; `StuntRaceGamemode.md` updated | user |
| Build a vertical slice (Heights + Spillway race) before the rest | user |
| Downtown is a straight grid (was "warped grid"): props need 90° | Claude, unchallenged |
| One waterway (second canal dropped); hill 48 m; max road grade 18% | Claude, unchallenged |
| Old map becomes WheelieTown, new map takes the StuntCity name | user |
| Keep from the old map: cable bridge, bridge over road, island track, long runways into the corkscrews; rebuilt by the generator, not copied as road-generator nodes | user |
| Terrain on a grid like the old map (vertices only move up/down, heights snapped), finer than 32 m; curved roads higher res | user |
| Roads, decks, spillway, bowl are separate meshes at exact heights; terrain held just under them | Claude, from "go for it" |
| Road layout + hills are fine; fix the road meshes, add buildings and events instead of redoing the layout | user |
| Every road gets a curb + sidewalk, then a grass bank down/up to the terrain (no vertical lip) | user |
| More buildings: fill the island, taller Downtown, fill the Canals gaps | user |
| Events: Island Track / Bowl / Summit Launch, more set pieces on the race lines, free-roam stunt spots | user |
| Light white glow lines (like the bikes' neon edges, not too bright): curb top edges, solid centre divider, dashed lane lines | user |
| Every lot fronts a road and faces it; block interiors are backyards. The island gets its own streets so its houses front one | user |
| Arrow walls left out of the set pieces: their arrows are world-triplanar, direction unverified without Godot | Claude |
| Corkscrew runways moved onto the new race lines (same feature: long straight into a dead-end corkscrew) | Claude, from "go for it" |
| Canal bridges are jumps: peaked humps (`CANAL_HUMP`), no flat deck, exempt from the road grade limit | user |
| Tweaks: generated nodes are named by a stable id; `overrides.py` deletes / moves them; new props go under `HandPlaced` | user |
| The bowl is replaced by `stunt_battle_arena`: floor + ramps always there, walls only during the trick battle | user |
| Summit Launch wall stays event-only (it already is: event props are hidden outside their event) | user |
| Every surface uses the old map's repeating grid textures, triplanar | user |
| Spillway head: the Crescent stays at grade over the dam; pond lowered under it; water leaves through the dam face into the drop-in; riders roll off the road's downstream edge down a concrete drop-in | user |
| Spillway head built: the Crescent runs straight across a level dam, the spillway leaves it square, Ridge Road Ts in east of the drop-in. The pond sits well below the dam (its rim is low), so no intake channel: the water appears where the drop-in's bed falls to pond level | Claude, from "just make something" |
| Auto kickers become gentle full-width humps in the road profile (traffic drives over them) | user |
| Guard rails: hill-road sides where the ground falls away steeply, and canal banks | user |
| Flyover deleted (and the road-layer machinery only it used) | user |
| The quay jogs onto col 32 so it meets ring-bay at col32-n's junction: one crossroads, not two | user |
| Canal-bank guard rails are grind-rail chains; hill guard rails are a non-grindable mesh (a curved mesh can't grind: grinding keys off box rails on layer 9) | Claude |
| Street trees on the grass verge past the sidewalk (trees only grow on grass); lights on both sides of the ring | Claude, from "no trees, too few lights" |
| One gas station lot per district, on top of one per race start | user |
| Traffic network generated from the road graph: 4-ways lit, 3-ways stop signs, a traffic light per lit approach | user ("actual traffic lights w/ a basic traffic network") |
| Traffic light poles stand across the junction on the right, arm over the lanes (as the old map) | user |
| `spill-exit` stops at the spillway's lip instead of running into it; a `gap` link keeps it on the race graph | user |
| Level gets the old map's `NPCNavRegion` + `NPCNavGrassRegion` (same mesh settings), occluder, screenshot tool, debug teleporter; Rebuild puts its prop groups in the nav source group | user |

## Pipeline

```
scripts/stunt_city_gen/
  layout.py        roads, terrain shaping, water, lots, races; `python3 layout.py` -> layout.json
  preview.py       imports layout -> map SVG / HTML mockup
  blender_build.py imports layout -> StuntCity2.blend + .glb   (blender -b --factory-startup --python)
Godot (levels/racetracks/stunt_city_2/)
  StuntCityLayout (@tool node, Rebuild button): layout.json -> buildings, dressing, free-roam stunt
  spots, one EventStartCircle per event entry, TrafficNetwork + traffic lights. Owns all its children;
  hand-placed nodes live elsewhere.
```

- **Coordinates:** 1 unit = 1 m. Map x/y → Godot `x = px - 1088`, `z = py - 256` (same offset as
  the old map), height → `y`.
- **Mesh objects** keep the Godot `-col` convention: `terrain-col` (grass, incl. road banks),
  `sand-col`, `road-col` (asphalt, incl. bridge decks on ground roads), `concrete-col` (sidewalks,
  curbs, spillway, bowl), `bridge-col` (deck sides over water, long-bridge walls),
  `guardrail-col` (hill-road rails where the ground falls away, broken at junctions, water and the
  spillway; `GUARD_DROP`, `GUARD_LOOK`), `barrier-col`; `road-lines` (emissive `LINE_GLOW`, under the level's bloom), `seabed`, `water-deep`,
  `water-shallow` have no collision.
- **Roads:** 32 m corridor per tile, 16 m asphalt (4 lanes × 4 m, matches `TrafficRoad.lane_width`).
  Ground roads are not strips: `layout.road_sample` gives a distance past the nearest asphalt edge
  (open ends cut square, cul-de-sacs as turning circles), and `blender_build` closes it by
  `CORNER_R` so junction corners get curb returns. That field is cut into asphalt, a `SIDEWALK` at
  `CURB_H`, and a grass `BANK` that blends to the terrain. Bridges over water keep an open underside
  with side skirts; their ramps get banks like any road.
- **Terrain:** a grid of triangles (split along the anti-diagonal so 45° shores stay clean), heights
  snapped, flat pads under buildings. Near a road the coarse triangles are replaced by `FINE` ones
  carrying the road surface; the coarse ones kept only meet the bank where it already equals the
  terrain, so the seam is exact. The spillway and bowl are their own meshes with the terrain held
  under them.
- **Bridge heights:** `CANAL_HUMP`, `SEA_DECK` in `layout.py` (deck height + ramp length each).
  `ROAD_HUMP` is the same shape, small, for the race kickers built into ground roads.
- **Materials:** Blender exports flat colours; `StuntCity2.glb.import` swaps `grass`, `sand`, `concrete`,
  `road`, `bridge`, `seabed` for triplanar grid materials (`stunt_city_2/materials/`, road reuses
  `map_terrain_mine/road_material.tres`). Keyed by material name, so it survives regeneration.
- **Kept pieces:** the island track and cable bridge come from `island_chains.json`; the bridge's
  towers/cables from `bridge_supports.json` (both extracted from the old `stunt_city.tscn`), moved
  together, towers placed by `StuntCityLayout` as graybox props.
- **Regeneration:** generator → Blender → reimport GLB → press "Rebuild" on `StuntCityLayout` →
  press "Bake" on `Layout/TrafficNetwork` (snaps lanes to the `road` collision layer) → "Bake" on
  `NPCNavRegion` and `NPCNavGrassRegion` (the road one also bakes a mesh per race) → save.
  Layout tweaks happen in `layout.py`, never in the generated outputs.
- **Tweaking:** every generated entry gets an id from its kind + position, and `StuntCityLayout` names its
  node by it. `overrides.py` deletes or moves entries by id (an override whose target moved fails the
  generator). Building pads stay where they were generated. Hand-placed props go under the level's
  `HandPlaced` node, which Rebuild never touches.
- **Road heights:** each road follows smoothed terrain, then is pinned to the roads laid before it where
  its centreline is on their asphalt, easing back over `JOIN_BLEND`. A road's terrain blend never lays
  onto a road it doesn't join (`_MEETS`), or nearby roads tilt each other. A sample's height
  extrapolates along its segment instead of clamping to the ends, so the outside of a bend doesn't
  sawtooth. Profiles are built after the races, so kicker humps are in them.
- **Traffic:** `export_traffic` makes a `TrafficRoad` between junction clusters (`TRAFFIC_MERGE`) on
  `TRAFFIC_KINDS` roads, points every `TRAFFIC_POINT_EVERY`, ends `TRAFFIC_END_GAP` off the box.
  Intersection slots N/E/S/W are fitted by yaw; dead ends get a one-slot intersection.
- **Spillway head:** the drop-in starts at the dam road's downstream sidewalk (`SPILL_START`); over
  `DROP_LEN` the bed eases from dam height down to the valley bed while the quarter-pipe walls and the
  valley itself grow in, so the dam stays level. `spill_bed` interpolates between samples so the terrain
  held under it matches the mesh. An open road end at the lip (`spill-exit`) eases to lip height.
- **Dressing:** lightposts every `LIGHT_EVERY`; street trees every `STREET_TREE_EVERY` on city
  streets, `STREET_TREE_CLEAR` from lights, lots and junctions; canal-bank rails in `BANK_RAIL_SEG`
  pieces, `BANK_RAIL_CLEAR` off bridges; a district gas station is skipped within `GAS_SPACING` of a
  race's.

## Layout (v8.1)

Generator: `scripts/stunt_city_gen/layout.py`. Map 1600 × 1376 m.

- **Downtown:** 4-tile pitch, 3×3 lots, straight canal on row 34 with a bridge at every street,
  alleys on tile edges. Ring road around it, inset 64 m from the shore.
- **Canals:** 5-tile pitch, house lots; canal meanders between two streets, crossing only columns.
- **Docks:** quay road on the channel, two cross streets to the ring, warehouses; broken bridge to
  the island.
- **Heights:** Summit Drive (continues the docks street up the hill), Ridge Road (cliff → summit →
  dam), Crescent (Canals → dam → coast road), 3 cul-de-sacs. Pond behind the dam.
- **Spillway:** drops in off the level dam, ends in a waterfall pool feeding the canal. `spill-exit`
  is the way out before the falls: up the wall, off the lip onto the street. Stunt arena beside the pool.
- **Ring:** cliff road along the north coast, coast road down the east, frontage street along the south.
- **Island:** original road-generator track + bay bridge into Downtown.

## Races

Main line + branches; every branch rejoins before the next checkpoint gate (`RaceTask` gates are
sequential, wrong-way fires 40 m past the next gate).

| # | Race | Main | Shortcut | Boost line | Set pieces |
|---|---|---|---|---|---|
| 1 | Heights Descent | 63 s | Summit Park stairs (handrail) | warehouse roofs | crest, sweeper guardrail, crossroads hump, broken-bridge gap |
| 2 | Spillway | 63 s | — | waterfall gap → `falls-landing` → back onto the frontage | dam rail, drop-in, quarter-pipe walls, centre rail |
| 3 | Bay Bridge | 66 s | rooftop run from the bridge | canal-bank rail, back alley | bridge rail, bridge crown, canal humps |
| 4 | Cliff Road | 74 s | cliff jump onto the Crescent | dam railing | cliff guardrail, ridge crest, coast rollers |
| 5 | Canal Loop (TA) | 76 s | canal-bank rail | — | six humped bridges |

Plus: Island Track (race/TA, 2 laps), Spillway Bowl (trick battle in the arena), Summit Launch
(crash launch: grid at the summit, wall where Ridge Road levels out above the cliff).

## Left to the builder

- Mesh resolution, terrain blending, structure shapes (keep graybox simple).
- Which prop variant fills which lot (keep the generator's footprints).

## Open

- Racing bots on branches: today bots follow one racing line + navmesh per event. Slice keeps bots
  on the main line; branch-taking bots are later.
- Rooftop lines need same-height roofs; `business_1/2` roof heights unchecked.
- Crash hookup for water: find the existing lowside/crash entry point before adding anything.
- Crescent grade near cul-1 is over the limit from the hill alone (validator's 1 problem).

## Todo

### Phase 0: pipeline
- [x] Move the generator to `scripts/stunt_city_gen/`, split into `layout.py` (writes `layout.json`) and `preview.py`; mockup output unchanged
- [x] `blender_build.py`: terrain heightfield + road ribbons → `.blend` + `.glb`
- [x] New level scene `stunt_city_2.tscn` with the GLB (working name until the swap)
- [x] Add it to `LevelManager` (enum + both dicts) so it's playable (`STUNT_CITY_V2`, "Stunt City (New)")
- [x] `StuntCityLayout` @tool node: Rebuild button, instances props from `layout.json`
- [x] Side-road corners on steep hill roads overlap the main road (fixed by the road field mesh: one surface, no overlapping strips)
- [x] Road meshes: curb + sidewalk + bank, rounded junction corners, square open ends, no vertical lip (built 2026-12-01, untested in Godot)
- [x] Flyover ramp ends overlap the frontage street below them (flyover rerouted over the Canals columns)
- [x] Tweak workflow: ids, `overrides.py`, `HandPlaced` node
- [x] Road creases: junction pinning, blends kept off roads they don't join; cul-3 pulled back from the ring
- [x] Bridge undersides: deck bottoms + abutment walls; flyover deck bottom, pillars kept off streets below
- [x] Spillway head: Crescent at grade over a level dam, concrete drop-in off its downstream edge
- [x] Auto kickers as humps in the road instead of ramp props (needs the kicker spots before road profiles)
- [x] Guard rails generated along roads: steep-drop hill-road sides, canal banks

### Phase 1: slice (Heights + Spillway race)
- [ ] Hill terrain, hill roads, pond + dam, spillway channel, waterfall pool, bowl
- [ ] Water: shallow = lowside crash, deep = sink → crash; respawn at last checkpoint
- [x] Race events generated by `StuntCityLayout` for all 5 races: circle, gas station, grid, gates (authored + every 250 m outside branches), kicker humps, rails, pickups; Stunt Race + Time Attack each
- [ ] Bots run the main line (racing line + navmesh)
- [ ] Playtest: is the safe-exit vs falls-gap fork fun? Adjust before Phase 2

### Phase 2: rest of the map
- [ ] Downtown, Canals, Docks grids + lots, canal + bridges, island track + bay bridge, broken bridge
- [x] Buildings: island streets (`isl-n`, `isl-w` onto the runway, `isl-e` over broken-e to a cul-de-sac) lined with houses, taller Downtown; a lot is built only where one side is within `FRONT_REACH` of a road, facing it; lots clear of roads + sidewalks (built 2026-12-01, untested)
- [x] Island streets join the track (`isl-link`); no lots inside the track loop; barriers open at gas stations
- [x] Hill houses: whole-tile lots squared to the road, front on the sidewalk, levelled on a turned pad at sidewalk height, every `HOUSE_EVERY`, skipped past `HOUSE_MAX_CUT` (built 2026-12-01, untested)
- [x] Glow lines (`road-lines`): curb top edges, centre divider, dashed lane lines, broken at junctions (built 2026-12-01, untested)
- [ ] `TrafficNetwork` generated from the road graph (done); bake (user, in the editor)
- [x] Gas stations at race starts (fuel-up)
- [x] Street dressing: lightposts, stop signs at T-junctions, tree bundles
- [x] Traffic lights (need `TrafficIntersection`s from the network)

### Phase 3: races
- [x] Island Track (race + time attack), Spillway Bowl (trick battle), Summit Launch (crash launch) events; no bots (built 2026-12-01, untested)
- [x] Set pieces: auto kickers on long featureless straights of every race line (built 2026-12-01, untested)
- [x] Free-roam stunt spots: canal bank rails (both banks), docks quay rails, hill cul-de-sac launch ramps, bowl kickers + rail (built 2026-12-01, untested)
- [ ] Roof lines (warehouse roofs, rooftop run) need roof ramps + same-height roofs; Summit Park needs actual steps
- [ ] Playtest pass: lengths 60-90 s, branches taken

### Phase 4: swap
- [ ] Old map → WheelieTown; new map → StuntCity; level preview image (done: `STUNT_CITY_NEW.jpg`, wired to `STUNT_CITY_V2`); minimap image
- [ ] Update `Architecture.md` / `Levels.md` with the pipeline

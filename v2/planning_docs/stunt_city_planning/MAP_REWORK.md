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
| Corkscrew runways moved onto the new race lines (same feature: long straight into a dead-end corkscrew) | Claude, from "go for it" |

## Pipeline

```
scripts/stunt_city_gen/
  layout.py        roads, terrain shaping, water, lots, races; `python3 layout.py` -> layout.json
  preview.py       imports layout -> map SVG / HTML mockup
  blender_build.py imports layout -> StuntCity2.blend + .glb   (blender -b --factory-startup --python)
Godot (levels/racetracks/stunt_city_2/)
  StuntCityLayout (@tool node, Rebuild button): layout.json -> props (later: TrafficNetwork,
  checkpoints, race props). Owns all its children; hand-placed nodes live elsewhere.
```

- **Coordinates:** 1 unit = 1 m. Map x/y → Godot `x = px - 1088`, `z = py - 256` (same offset as
  the old map), height → `y`.
- **Mesh objects** keep the Godot `-col` convention: `terrain-col`, `sand-col`, `concrete-col`
  (spillway, bowl), `bridge-col` (decks over water, flyover); `road` ribbons are visual, sitting 8 cm
  over the flattened terrain that carries collision; `seabed`, `water-deep`, `water-shallow` have none.
- **Roads:** 32 m corridor per tile, 16 m asphalt (4 lanes × 4 m, matches `TrafficRoad.lane_width`).
  Terrain is flattened across the road and blended into the slope.
- **Terrain:** a grid of triangles (split along the anti-diagonal so 45° shores stay clean), heights
  snapped, flat pads under buildings. Built surfaces (roads, decks, spillway, bowl, track barriers)
  are their own meshes with skirts; the terrain is held a little under them so it never pokes through.
- **Kept pieces:** the island track and cable bridge come from `island_chains.json`; the bridge's
  towers/cables from `bridge_supports.json` (both extracted from the old `stunt_city.tscn`), moved
  together, towers placed by `StuntCityLayout` as graybox props.
- **Regeneration:** generator → Blender → reimport GLB → press "Rebuild" on `StuntCityLayout`.
  Layout tweaks happen in `layout.py`, never in the generated outputs.

## Layout (v8.1)

Generator: `scripts/stunt_city_gen/layout.py`. Map 1600 × 1376 m.

- **Downtown:** 4-tile pitch, 3×3 lots, straight canal on row 34 with a bridge at every street,
  alleys on tile edges. Ring road around it, inset 64 m from the shore.
- **Canals:** 5-tile pitch, house lots; canal meanders between two streets, crossing only columns.
- **Docks:** quay road on the channel, two cross streets to the ring, warehouses; broken bridge to
  the island.
- **Heights:** Summit Drive (continues the docks street up the hill), Ridge Road (cliff → summit →
  dam), Crescent (Canals → dam → coast road), 3 cul-de-sacs. Pond behind the dam.
- **Spillway:** drops in off the dam, ends in a waterfall pool feeding the canal. Bowl beside the pool.
- **Ring:** cliff road along the north coast, coast road down the east, elevated flyover in the
  south with a ground street underneath.
- **Island:** original road-generator track + bay bridge into Downtown.

## Races

Main line + branches; every branch rejoins before the next checkpoint gate (`RaceTask` gates are
sequential, wrong-way fires 40 m past the next gate).

| # | Race | Main | Shortcut | Boost line | Set pieces |
|---|---|---|---|---|---|
| 1 | Heights Descent | 63 s | Summit Park stairs (handrail) | warehouse roofs | crest, sweeper guardrail, crossroads hump, broken-bridge gap |
| 2 | Spillway | 63 s | — | waterfall gap → flyover deck gap | dam rail, drop-in, quarter-pipe walls, centre rail |
| 3 | Bay Bridge | 66 s | rooftop run from the bridge | canal-bank rail, back alley | bridge rail, bridge crown, canal humps |
| 4 | Cliff Road | 74 s | cliff jump onto the Crescent | dam railing | cliff guardrail, ridge crest, coast rollers |
| 5 | Canal Loop (TA) | 76 s | canal-bank rail | — | six humped bridges |

Plus: Island Track (race/TA), Spillway Bowl (trick battle), Summit Launch (crash launch).

## Left to the builder

- Mesh resolution, terrain blending, structure shapes (keep graybox simple).
- Which prop variant fills which lot (keep the generator's footprints).
- Traffic: every 4-way/3-way gets a `TrafficIntersection` (curved roads map to the nearest of N/E/S/W).

## Open

- Racing bots on branches: today bots follow one racing line + navmesh per event. Slice keeps bots
  on the main line; branch-taking bots are later.
- Rooftop lines need same-height roofs; `business_1/2` roof heights unchecked.
- Crash hookup for water: find the existing lowside/crash entry point before adding anything.
- Bridge over road: the flyover got the old overpass's walls + pillars, but runs straight above the
  frontage street. The old one was an S-curve crossing a road at an angle; not reproduced yet.
- Crescent grade near cul-1 is over the limit from the hill alone (validator's 1 problem).

## Todo

### Phase 0: pipeline
- [x] Move the generator to `scripts/stunt_city_gen/`, split into `layout.py` (writes `layout.json`) and `preview.py`; mockup output unchanged
- [x] `blender_build.py`: terrain heightfield + road ribbons → `.blend` + `.glb`
- [x] New level scene `stunt_city_2.tscn` with the GLB (working name until the swap)
- [x] Add it to `LevelManager` (enum + both dicts) so it's playable (`STUNT_CITY_V2`, "Stunt City (New)")
- [x] `StuntCityLayout` @tool node: Rebuild button, instances props from `layout.json`
- [ ] Side-road corners on steep hill roads overlap the main road by up to ~1 m (needs junction patches)
- [ ] Flyover ramp ends overlap the frontage street below them

### Phase 1: slice (Heights + Spillway race)
- [ ] Hill terrain, hill roads, pond + dam, spillway channel, waterfall pool, bowl, flyover deck + ground street
- [ ] Water: shallow = lowside crash, deep = sink → crash; respawn at last checkpoint
- [x] Race events generated by `StuntCityLayout` for all 5 races: circle, gas station, grid, gates (authored + every 250 m outside branches), ramps at kickers, rails, pickups, flyover deck gap; Stunt Race + Time Attack each
- [ ] Bots run the main line (racing line + navmesh)
- [ ] Playtest: is the safe-exit vs falls-gap fork fun? Adjust before Phase 2

### Phase 2: rest of the map
- [ ] Downtown, Canals, Docks grids + lots, canal + bridges, island track + bay bridge, broken bridge
- [ ] `TrafficNetwork` generated from the road graph; bake
- [x] Gas stations at race starts (fuel-up)
- [x] Street dressing: lightposts, stop signs at T-junctions, tree bundles
- [ ] Traffic lights (need `TrafficIntersection`s from the network)

### Phase 3: races
- [ ] Island Track, Bowl, Summit Launch events
- [ ] Roof lines (warehouse roofs, rooftop run) need roof ramps + same-height roofs; Summit Park needs actual steps
- [ ] Playtest pass: lengths 60-90 s, branches taken

### Phase 4: swap
- [ ] Old map → WheelieTown; new map → StuntCity; level preview image; minimap image
- [ ] Update `Architecture.md` / `Levels.md` with the pipeline

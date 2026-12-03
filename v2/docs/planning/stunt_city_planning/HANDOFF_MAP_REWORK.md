# Handoff: StuntCity map rework (brainstorm, not built yet)

Folder with everything: `docs/planning/stunt_city_planning/` (this folder).

## Why
Playtesters ride stunt races checkpoint to checkpoint and skip tricks. The incentive systems
(`docs/planning/tmp_wip_/____TRICK_INCENTIVES_WIP.md`) are built but untested. Root cause found: the map is a flat
traffic grid with ramps as optional detours. Goal: an open-world city (Forza Horizon / Skate 3 style)
**planned around the races**, SSX Tricky-like: air and tricks are on the racing line, not off it.
Deadline: tweaks needed within ~1 week. Demo Next Fest Feb '27.

## Decisions so far (user-confirmed unless marked)
- Rework the terrain + roads in Blender (roads are part of the terrain mesh). **Drop road-generator** (user finds it clunky; no game code depends on it). Keep the marker3d `TrafficNetwork`.
- Old map becomes the **WheelieTown** level. *Assumed, not confirmed:* the new map takes the StuntCity name.
- Theme: city / road features (crests, bridges, drops, guardrail grinds), **high skill ceiling shortcuts**.
- Layout: the "A + C mix, map 1" concept, reworked into districts after research:
  - **Island** (NW): user's original race track (from road-generator RoadPoints, kept as-is) + bridge to mainland.
  - **Docks** (along the channel): big blocks, long straights, container gaps, **broken bridge** gap jump to the island.
  - **Heights** (east hill, ~52 m): roads follow realistic topology (grade-limited, branching, cul-de-sacs). User rejected concentric ring roads.
  - **Canals**: canals wind like rivers off the hill; every crossing is a humped bridge (air). **Dry concrete spillway** down the valley into a **Spillway Bowl** (trick battle arena).
  - **Downtown** (SW): warped grid along the canal, alleys as shortcuts. User rejected the diagonal boulevard.
  - **Ring road** linking districts, south part is an **elevated flyover**.
- Map ~1.2x the old footprint (~1.6 x 1.4 km).
- **8 events** for the demo (roster proposed, user hasn't objected): 4 stunt races (Heights Descent, Spillway, Broken Bridge, Cliff Road), Canal Loop time attack, Island Track race, Spillway Bowl trick battle, Summit/Cliff launch.

## Open (where we stopped)
- **User: "road network still is iffy."** Next step is fixing it. Known roughness: residual wiggles on hill roads (A* grid), events 1 and 4 too long for 60-90s, routing uses the spillway as a shortcut.
- Racing AI on new routes (navmesh + racing line per event, bots taking gaps/rails) is unverified.
- Whether the Blender script also generates `TrafficNetwork` markers from road centerlines (proposed, not decided).
- Then: write design doc -> user approval -> plan -> Blender generation script -> recreate races.

## Research takeaways (for the road network)
- Districts with identity make small maps feel big (GTA IV boroughs; Skate 3: Downtown / Industrial with a spillway / University).
- Road hierarchy: freeway ring with few junctions, dense downtown, winding hill roads (GTA V).
- Compression: keep memorable moments, cut filler (Forza Horizon 6). Too simple reads fake (FH6 Tokyo "3 parallel streets").
- Layering / elevated roads (FH6 Tokyo, GTA VI Vice City).
- Burnout Paradise: races start at intersections, end at 8 landmarks; criticized for repetitive finishes and getting lost.

## Pipeline facts (verified)
- `levels/assets/map_terrain_mine/StuntCity.blend`: 4 meshes `grass-col`, `water-col`, `ground-col`, `road-col` (Godot `-col` suffix = collision), 32 m tile grid, Blender bounds X -1088..256, Y -896..256. Exported to `StuntCity.glb`, instanced in `stunt_city.tscn` as `StuntCity_REMEMBER_TO_REPLACE_ME` (offset y -12; grass/ground StaticBody `collision_layer = 17`, water collision off).
- Map image coords used in the scripts: `px = godot_x + 1088`, `py = godot_z + 256`.
- Blender 5.2 headless: `blender -b <file.blend> --python script.py -- args` (`/opt/homebrew/bin/blender`). No MCP needed.
- `HighsideIsland.blend` has StuntCity pasted as the "calm side"; island plan image `docs/planning/img/island-map-layout.png` (~4 km, too big for now).
- Existing events: 4 EventStartCircles (stunt races ~0.6-1.6 km, nearly flat, 0-6 trick props each).

## Files here
- `gen_v7.py` (+ `geo.py`): current layout generator. `python3 gen_v7.py out.html` (run from this folder; reads `chains_old.json`). Writes `v7.svg` too.
- `extract_roads.py`: pulls road-generator curves from `stunt_city.tscn` (`roads_old.json`); `chains_old.json` = ordered RoadPoint positions per container (IslandTrack, Bridgeroad2 = island bridge).
- `render_top.py`: top-down Blender render of a .blend. `inspect.py`: list objects in a .blend.
- Latest mockup: `mockup_v7.html` (an HTML fragment for the visual companion; `v7.svg` is the overview map). `stuntcity_top.png` = top-down render of the old terrain.
- Preview SVGs locally: `qlmanage -t -s 1344 -o . file.svg` (square crop; use a viewBox crop for parts).
- Visual companion: `bash ~/.claude/plugins/cache/claude-plugins-official/superpowers/7.0.2/skills/brainstorming/scripts/start-server.sh --project-dir <scratchpad dir> --open` (keeps `.superpowers/` out of the repo), then write screens into its `screen_dir`

# Map

### StuntCity map tweaks
- [x] perma add the stunt arena to map somewhere
- [ ] design the maps around races vs map first then race
  - [ ] [StuntCity map rework](../stunt_city_planning/MAP_REWORK.md)
    - [x] v1
    - [x] improved layout + sidewalks
    - [x] improved bridge ramps
    - [x] add traffic
    - [ ] cleanup bumps in road that dont make sense
    - [ ] cleanup traffic lights that dont make sense
    - [ ] add grindable guard rails
    - [ ] broken bridge doesn't look broken
    - [ ] lots of culdesacs where roads should meet instead.
    - [ ] event start circles / gas station locations
    - [ ] mountains at edge of bottom of map instead of island
    - [ ] more props in level
    - [ ] roads connecting houses don't make sense, add driveways, parked cars
    - [ ] add ramp/shortcuts
    - [ ] bumpy roads up the mountain still
    - [ ] see if generator can be simplified a bit
    - [ ] water shader
  - [ ] more ramps
  - [ ] more garages 
  - [ ] more grinds
  - [ ] more ramp flow
  - [ ] alternate driving line
- [ ] Look at existing racing game maps for inspiration. Actually impl map in blender

### New Large Map
- [ ] Make roads / map in blender
- [ ] https://github.com/domlysz/BlenderGIS + https://superhivemarket.com/products/roadscape
- [ ] big enough to cruise around like in Test Drive Unlimited 1
- [ ] "Highside Island"
- [ ] see img/island-map-layout.png/svg & levels\assets\highside_island\island-heightmap-preview.png
  - [ ] see ../levels/assets/highside_island/CStoosmall1-4.png
    - [ ] these show potential styles, but scale is a bit too small 
- [ ] have a bad/dark part of the map to start story with, nice big city part, and freeway to nice/calm part w/ track
- [ ] Interstate is a loop, not a connector: coastal ring + a mountain pass or two (TDU Oahu), links calm side / city / bad side; doubles as classic mode's road trip
- [ ] Never gate roads/districts (FH5): fog-of-war map clears as you ride, early story events show locked; collectibles/gas stations/garages always work
- [ ] No level streaming: keep it all loaded, cull with visibility ranges + occlusion; risk is long interstate sightlines to the skyline. Host must keep collision loaded wherever any player is
  - [ ] full map/minimap needs a baked top-down image (also what fog of war draws over)
- [ ] Calm side = current map (~2/3 beach/farm/track), tone its neon down so the city stands out
- [ ] Bad side: across the rail tracks, orange sodium lights, flickering neon, chain-link, boarded windows; same style, only lighting/props change
- [ ] Move the two skyscrapers by the island to the big city?
- [ ] How to keep open source but DLC paid? release steam version on github actions too?
  - [ ] export on github w/o some assets / steam features
- [ ] add guac and load building to map
- [ ] steam workshop for maps / other assets?
- [ ] replace csgmesh for houses/other buildings for performance + looks
- [ ] areas: mountain twisty roads, suburbs, dirt / jump track, megaramp


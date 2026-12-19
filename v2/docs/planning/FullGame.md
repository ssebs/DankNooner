# Full game

> Full-game plans and wishlist, not in the [GitHub project](https://github.com/users/ssebs/projects/1) yet.

## New Large Map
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


## Progression & Customization for final game

- [ ] Unlocks / Progression for bikes / characters w/ money / XP w/ Story — see [Progression](../systems/Progression.md)
  - [x] pay to unlock bikes + unlock at certain level?
  - [ ] maybe like simpsons hit & run where 1 level has 1 bike type/map?
  - [ ] How will this work with multiplayer? Could be everyone follows host's save
    - [ ] idea 1 - each player's story progress lives in their own save. When playing together, the host's events run and everyone gets paid, but story progress only advances for the players who were at that point in the story.
  - [ ] Story/Plot - growing a social media account to be a biketok content creator, need to get followers to progress (like skate 2/3), events are hosted like actual stunt events/competitions in skate
  - [ ] Collectables
  - [x] Unlockable mods
  - [x] unlockable skins
  - [x] Stats
    - [x] total trick history (total time played, total wheelies, races won, etc.)
- [ ] Gamba: spin the wheel (or roulette / random game) to win unique prizes when leveling up? Can buy with $
- [ ] More skins / models (unlocks)
  - [x] Cruiser
  - [x] vespa
  - [ ] ../assets_excluded_from_export/Exercise Bike by Dave Edwards - 9DwoznfSPHY.glb
  - [ ] ../assets_excluded_from_export/Office Chair by Quaternius - UfKvrZBK6C.glb
  - [ ] ../assets_excluded_from_export/Street Vendor Cart by Alan Zimmerman - f_LuAcP2_Yh.glb
  - [ ] ../assets_excluded_from_export/Unicycle by Poly by Google - c4eT6ivB_Tm.glb
  - [ ] ../assets_excluded_from_export/Witch Broom by MiniPoly - gwE8397gO3.glb
  - [ ] dirt bike
  - [ ] retro sport bike / cafe racer (xsr)
  - [ ] tron bike
  - [ ] pocket bike
  - [ ] use shrunken car as a joke motorcycle
  - [ ] invisible bike
  - [ ] Create model combo for Dilly
    - [ ] e-bike
    - [ ] guy riding a bicycle with gloves & bicycle helmet
    - [ ] use adventurer from Ultimate Modular Men Pack-glb
      - [ ] add bicycle helmet + gloves on the src model
    - [ ] (char mods? add a marker for top of head per character, then scale/offsets for each skin for the generic "hat", each hat should work on a base char size for it to fit on all)
      - [ ] maybe place for: top of head, front of head, back
  - [ ] 3d model & rig my daily riding outfit
  - [x] more characters
    - [x] pughead from guac and load
    - [x] zombie from guac and load
    - [x] misc


## Wish

### Cosmetics
- [ ] Bobble head cosmetic
- [ ] "Jiggle Physics" cosmetics, see Marvel Rivals
- [ ] Upload PNG for face, or logo, etc.
- [ ] Transparent cosmetic - or xray / etc

### Gameplay ideas
- [ ] After race, winner plays chosen dance emote animation
- [ ] Have to dodge Teslas that try and run into you
- [ ] Hide license plate / police chase feature
- [ ] Difficulty levels
  - **Easy** - Automatic, can't fall off bike unless crashing
  - **Medium** - Manual, can't fall easily from mistakes (e.g. lowside)
  - **Hard** - Manual, can fall (e.g. low side crash if leaning and grabbing a fist full of brake)
- [ ] Trick unlocks
- [ ] helldivers like combos

### Someday
- [ ] Crash Launch gamemode (drag race → low fence → furthest body wins), may already be the ragdoll launch mode
- [ ] Endless mode (arcade-style, like the original game — casual / roguelite?)
- [ ] Vibe code a painterly shader pass (brush stroke lines)
- [ ] Online services
  - [ ] Friends + invites
    - https://docs.discord.com/developers/resources/invite
  - [ ] Server browser
  - [ ] Dedicated server (matchmaking, quick join, open lobby gamemode)
- [ ] Add text chat
- [ ] Android keystore + github secrets + build.yml

# Features

### HUD Improvements
- [ ] need to know when race is completed (single player is done vs entire lobby)
- [ ] gas station minimap icon looks like gun store

### Gamemodes / scoring
- [ ] Trick Battle / Score Attack gamemode
  - [x] (longest wheelie / most combo tricks)
  - [ ] follow the Leader / H.O.R.S.E.
  - [x] 1 round highest score in 60s wins round
  - [ ] 3 rounds, highest score in 60s wins round, best 2/3 wins game
- [ ] Do specific tricks in a line mode? S.T.U.N.T?
- [ ] Pizza Delivery
- [ ] free roam wheelie challenge/points scoring should be longer than 1min and explain what it is
- [ ] Time trial/pb scores should factor in which bike you're riding (have separate ones for each bike)
- [ ] Armor/shield item stops you from getting hit by cars/items
- [ ] close call oncoming traffic should 2x vs close call same dir?
- [ ] Add first person checkbox option to force it for everyone during an event

### Tricks / animation
- [ ] More tricks
  - [ ] Whip / table
  - [x] Burnout (stationary)
  - [x] Superman
  - [x] no-handed spread eagle
  - [x] kickflip
  - [ ] https://www.youtube.com/shorts/cAxcIZ83MfU
  - [x] near miss tricks / score
  - [x] 180 / 360 / 720 tricks
  - [x] hardflip / mix backflip / 180 tricks
- [ ] trick tweaks (just move butt a little from base trick)
  - [x] Land into wheelie / stoppie should be a trick
- [ ] trick animation to move up then play the mixamo anims

### Improve trick animation / fluidity
- [x] Fix first-pass regressions (high chair, heel clicker, kickflip): see [Trick anim WIP](../tmp_wip_/____TRICK_ANIM_WIP.md)
- [x] Add easing
- [ ] Re-author some tricks
- [ ] Micro animations
- [ ] Hand positions

### Tutorials (post-Challenge-system)
- [ ] Basic [story](../Story.md) w/ levels
- [ ] use cutscene system
- [ ] don't force boring tut, make it hidden (see Half-Life 2/Valve games)

### Cutscenes
- [ ] dynamic, use animation player to define
- [ ] move camera around
- [ ] merge into existing inputmanager system to disable controls

### Audio
- [ ] Soundscapes for ambient sounds
- [ ] Meme mode setting (for sfx)

### Engine upgrade unlocks
engine upgrade unlocks? change level 1 is mini, level 2 is naked, level 3 is sport, level 4 is sport+ or something

### Trick incentives
add more incentive to doing stunts and driving around the map instead of just going from checkpoint to checkpoint
- [x] score is a reason but not obvious enough
- [x] need to give $ per trick done too?
- [x] Maybe during stunt race you have to land a specific tricks off a ramp for 4x points like CS2 bonus weapon in death match?
- [x] can't do a wheelie while going fast on the mini bike
- [x] clutch up msg should not pop up during free roam...
- [ ] see [____TRICK_INCENTIVES_WIP.md](../tmp_wip_/____TRICK_INCENTIVES_WIP.md)

### Wheelie tricks
more wheelie tricks (air/ground are good for now, need wheelie variants)
- [ ] Wheelie + RIGHT animation (hand grab) — IK hand twd ground
- [ ] standing wheelie
- [ ] Y shaped legs wheelie (2 feet over bars)
- [ ] legs left/right wheelie
- [ ] Biker Boyz w/ 2 legs over the side (sparks)

### Console cmds
- [ ] disable `dbg_` (dev cheats)
- [ ] add useful in-game commands (add_bike_level, unlock_bike_max, /tp, kick, etc.)
- [ ] TP commands dont work on multiplayer?

### New skin popup
new skin popup when doing a challenge
- [ ] should show thumb right of the count in profilecard
- [ ] popup should last 2sec

### Slow down racers
Slow down racers, but make it feel fast.
- [ ] sense of speed vs actual speed, GTA VI is a good reference
- [ ] add more speed effects, maybe lock max speed lower but keep increasing the effect so it seems like youre going faster
- [ ] slow down NPCs
- [ ] Racers too fast if you crash you don't see anyone. Come catch up needed, more incentive to do tricks needed too. Dynamic speed?

### Progression / Challenges
System doc: [Progression](../../systems/Progression.md)
- [x] bike variants (scooter=>mini, cruiser=>naked)
- [x] wipe old saves
- [x] lock bikes behind XP level
- [x] update economy (XP+$ for events / scoring calculations)
  - [x] add unit tests
  - [x] SAVE TO NEW DOC
- [x] stats tracker w/ ui
- [x] daily / bike challenges
- [x] ui
- [ ] size challenge / daily payouts
- [ ] challenge content
  - [x] ~10 challenges per bike type
  - [ ] confetti vfx
- [ ] [mods](#mods)
- [ ] new bike skins (bicycle, ADV, retro sport, split vendor cart)
- [ ] steam stats + achievements (full build only)

### Skins
- [ ] add glow to naked bike
- [ ] boost trail color customiztion
- [ ] tweak dirt bike / adv bike models

### Mods
- [ ] Wings as mod for sport bike 
  - [x] mesh
  - [ ] (more air time(slow down gravity so you get more air time)) effect
- [ ] Scraper/12 bar mod
  - [x] mesh
  - [ ] add sparks during wheelie / loopout prevention effect
    - [ ] when at balance point do sparks, dont actually check if its touching the ground
- [ ] Training wheels
  - [x] mesh
  - [ ] (lowside prevention) effect
- [ ] Underglow on bike?
- [ ] exhaust?
- [ ] wheelie bar as item in stunt race
  - [ ] add wheelie bar for a few seconds
  - [ ] can lock in wheelie with item on
  - [ ] same with training wheels / wings

### Progression & Customization for final game

- [ ] Unlocks / Progression for bikes / characters w/ money / XP w/ Story — see [Progression](../../systems/Progression.md)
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


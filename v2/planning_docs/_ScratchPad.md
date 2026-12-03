# Scratch Pad
---

## Marketing
---

- [ ] Must make good Steam trailer + marketing materials before publishing demo
  - hook + vibes
  - Show what the game will feel like
  - Description has gifs for unique features 
  - Start trailer with viral moments in first 5 sec
  - improve capsule art
  - https://www.derek-lieu.com/start-here
  - Improved Steam art assets / game press kit

- [ ] Devlog Vid: where we started, where we are now

- [ ] Clip: backflip off a deployed ramp onto Smith grind in first 5 sec, then add kick flip or other trick back to the race
- [ ] Clip: kickflip, heelflip, tre flip, lazerflip, drifting to shuvit then crash

- [ ] Keymailer once demo stuff is ready

---

## NOW
---



### Demo/mvp
- [x] cant navigate save slots / choose to del on gamepad
- [x] land 3 backflips daily doesnt count when doing a flip?
  - [x] landing on front wheel, trick shout says wheelie
  - [x] wheelie to backflip doesnt count as flick
- [x] stop lowering boost fill by 2 bars when starting an event
- [x] Limit content in the game, too much for a demo tbh
- [x] Add thanks for playing the demo to the demo version when you unlock everything, but players can keep playing 
- [x] change order of shown items in customize menu, should always show unlocked first, then order by unlock type (mini bike challenge, naked challenge, etc.)
- [x] in customize, hovering the item should show the challenge card
- [x] too easy to crash when steering a stoppie, allow some steering
- [x] wire up trick battle arena @ eventstartcircle4
- [ ] stunt city map tweaks
  - [x] perma add the stunt arena to map somewhere
  - [ ] design the maps around races vs map first then race
    - [ ] more ramps & garages & grinds in the level
    - [ ] [StuntCity map rework](./stunt_city_planning/MAP_REWORK.md)
  - [ ] Look at existing racing game maps for inspiration. Actually impl map in blender
- [ ] add more incentive to doing stunts and driving around the map instead of just going from checkpoint to checkpoint
  - [x] score is a reason but not obvious enough
  - [x] need to give $ per trick done too?
  - [x] Maybe during stunt race you have to land a specific tricks off a ramp for 4x points like CS2 bonus weapon in death match?
  - [x] can't do a wheelie while going fast on the mini bike
  - [x] clutch up msg should not pop up during free roam...
  - [ ] see ____TRICK_INCENTIVES_WIP.md
- [ ] menu navigation needs to be smoother
  - [ ] change a color in customize inaccessible via controller
  - [ ] general controller UX is bad when trying to switch menus / do stuff
  - [ ] Look to GTA vi for hud/menu ideas (smoothness vs what it looks like)
- [ ] more wheelie tricks (air/ground are good for now, need wheelie variants)
- [ ] console cmds 
  - [ ] disable `dbg_` (dev cheats)
  - [ ] add useful in-game commands (add_bike_level, unlock_bike_max, /tp, kick, etc.)
- [ ] new skin popup when doing a challenge
  - [ ] should show thumb right of the count in profilecard
  - [ ] popup should last 2sec

- [ ] Slow down racers, but make it feel fast. 
  - [ ] sense of speed vs actual speed, GTA VI is a good reference
  - [ ] add more speed effects, maybe lock max speed lower but keep increasing the effect so it seems like youre going faster
  - [ ] slow down NPCs
  - [ ] Racers too fast if you crash you don't see anyone. Come catch up needed, more incentive to do tricks needed too. Dynamic speed?
---
##
## NEXT


- [ ] tweaks
  - [ ] time attack race 1 shouldnt make you drive there first
  - [ ] bunny hop on ramp should give more height
  - [ ] GTA VI style wheelie wobble when turning
  - [ ] add sounds when body hits the ground
  - [ ] preview audio values in settings, but only save on save.
  - [ ] Hdr / sdr testing with multiple monitors 
  - [ ] pinned trick should be more obvious (glow when doing wrong trick in tutorial)
  - [ ] tutorial "now land it" pink text not obvious enough
  - [ ] tutorial shouldnt do progression

- [ ] skins
  - [ ] add glow to naked bike
  - [ ] boost trail color customiztion
  - [ ] tweak dirt bike / adv bike models
- [ ] engine upgrade unlocks? change level 1 is mini, level 2 is naked, level 3 is sport, level 4 is sport+ or something
- [ ] Mods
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

- [ ] find a way to record my gameplay but play it back from another camera angle/slowmo
  - [ ] Replay studio for trailer footage: review the "Calls I made" section, then plan. Spec: [____REPLAY_WIP.md](./____REPLAY_WIP.md)
  - [ ] also see `resources/img/marketing` and `scripts/key_art`. currently exists but jank! getting better, but not library header

### Full game scope

- [ ] sentry.io log shipping for crash logs
  - [ ] they have free tier
- [ ] gas station minimap icon looks like gun store
- [ ] Do specific tricks in a line mode? S.T.U.N.T?
- [ ] Gamba: spin the wheel (or roulette / random game) to win unique prizes when leveling up? Can buy with $

- [ ] wheelie bar as item in stunt race
  - [ ] add wheelie bar for a few seconds
  - [ ] can lock in wheelie with item on
  - [ ] same with training wheels / wings


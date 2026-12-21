# Progression

> **Status 2026-11-15:** see [Built](#built), [Next](#next) and [3D models to make](#3d-models-to-make).
> Gamba wheel is out for now.
>
> **Demo scope.** The full release adds a story on top ([Story](../planning/Story.md)); the big map's plans
> are in [New Large Map](../planning/FullGame.md#new-large-map). Neither is covered here.

- [Built](#built)
- [Next](#next)
- [3D models to make](#3d-models-to-make)
- [Goal](#goal)
- [The loop](#the-loop)
- [What exists](#what-exists)
- [Economy](#economy)
	- [What's locked](#whats-locked)
- [Bike types and skins](#bike-types-and-skins)
- [Challenges](#challenges)
	- [Bike challenges and mastery](#bike-challenges-and-mastery)
	- [Mod effects](#mod-effects)
	- [Dailies](#dailies)
	- [Completion](#completion)
- [Stats and achievements](#stats-and-achievements)
- [Challenges menu](#challenges-menu)
- [Save slots](#save-slots)
- [New systems](#new-systems)
- [Tests](#tests)
- [Avoid](#avoid)
- [Open questions](#open-questions)


## Built

Steps refer to [New systems](#new-systems). "Playtested" items mostly work; any breakage goes in
TODO.

- **Bike type split** (step 1): `BikeTypeDefinition` holds simulation (collision, gearing,
  physics, tricks, surfaces); skins point at their type. See [Skins](./Skins.md#biketypedefinition).
- **Skins:** mini (Grom, scooter), naked (naked, cruiser), sport (sport).
- **Rider-level gate** (steps 2 + 7, bikes only): `BikeSkinDefinition.unlock_level` +
  `SaveManager.is_locked()`. Locked garage rows show "🔒 Lvl N · $price" and still preview. New
  saves start on the mini.
- **Save version 2 + Saves menu** (step 8): old-version saves are kept but grayed out; see
  [Save slots](#save-slots).
- **Economy pass** (step 10): level-ramped payouts, tested and balanced per minute. See
  [Economy](./Economy.md).
- **Challenge UI** (part of step 6, verified 2026-11-14): the profile card's Daily and Bike
  Challenges tabs (every menu card + the riding HUD, live) list today's dailies and the active bike
  type's challenges, unfinished first (`ProfileCard.challenge_rows`). On the HUD a row whose count
  goes up pops (punches on completion) and the panel peeks open for a few seconds on the rider's
  own tab (progress never switches it); the completion callout holds longer than a trick's.
  Holding `loadouts` shows the cursor: the card's tabs and the loadout bar's slots take clicks
  (a slot click moves the pick; release still swaps). The Saves menu's Bike Challenges tab lists every
  type (`SaveManager.bike_types`, `BikeTypeDefinition.name_key`) under a finished / listed
  header, as a sideways-scrolling row of cards: the challenge's reward thumbnail over its row (built 2026-11-14,
  playtested). Every challenge row shows its payout (money green, XP gold). Save Slots is the
  Saves menu's last tab. Daily tab built and playtested 2026-11-14.
- **Console:** `dbg_set_money`, `dbg_set_level`, `dbg_unlock_all` (also finishes every bike challenge and owns every mod).
- **Stats tracker** (step 3, verified 2026-11-14): `StatsManager` +
  `SaveManager.add_stat` / `max_stat`, saved under `progression.stats` as `lifetime` and `by_type`.
  Trick counts, hold seconds and best holds come from `TrickManager.combo_banked`'s `holds` (server,
  sent to each rider; flips count per rotation); distance, top speed, airtime and crashes from
  the local rider; money earned from `SaveManager.earn`; `<MODE>_played` / `_wins` from `GamemodeManager.event_placed` (a solo
  event with no bots counts as a win). `LongestWheelieChallenge` reads the same holds.
- **Bike challenges** (step 4, verified 2026-11-14): `ChallengeDefinition`
  (stat key, COUNT / TOTAL / BEST goal, target, optional modes, money + XP) in
  `BikeTypeDefinition.challenges`. `ChallengeManager` runs on each rider's client off
  `StatsManager.stat_recorded`, counts only on the active bike's type, from zero; progress saved
  under `progression.challenges` by resource path. Completion pays via `SaveManager.earn` with a
  callout + `CONFETTI_HORN`. Rewards unsized.
- **Dailies** (step 4, built + playtested 2026-11-14): `SaveManager.daily_pool` (templates in
  `resources/challenges/daily/`); `refresh_dailies()` draws `DAILY_COUNT` on load and on the first
  stat sample of a new local day, saved under `progression.daily` (`date`, `picks`, `progress`).
  `ChallengeManager` advances them on any bike, paid and juiced like bike challenges.
- **Mastery skin gate** (step 2, built + playtested 2026-11-14): `BikeSkinDefinition.unlock_mastery`
  (finished challenges of its type, `SaveManager.mastery()`) gates a type's variant skins in
  `is_locked()`; base skins keep `unlock_level`. Garage locked rows read "🔒 Type done/needed ·
  $price". The challenge that reaches a skin's gate adds a held "Skin unlocked!" callout.
  Scooter and cruiser need the full current list (cruiser no longer needs a rider level).
- **Mod rewards** (step 2, built + playtested 2026-11-14): `ChallengeDefinition.reward_mod` (a
  `TextureMod`) and `BikeTypeDefinition.mastery_mod` (an `AttachmentMod` for the whole list: mini
  wheelie bar, naked training wheels, sport wings), listed by `SaveManager.mod_rewards()`. A type has one reward
  per challenge: the last challenge has no `reward_mod`, and its card shows the mastery mod. It
  takes no progress (and hides from the HUD list) until the rest are done (`SaveManager.open_challenges()`). Reward
  textures are pattern families, each unlocking with its color `variants`: mini gets the basic
  ones, naked cooler ones, sport the trippiest. The
  Saves menu cards show each reward as a `Thumbnail3D` of the type's base bike wearing it (the
  mod's name as a title), dimmed until earned; the garage preview rebuilds on a mod
  change. The garage's Bike Mods
  page splits reward mods into Textures and Attachments pages (the Textures row shows the fitted one); each lists its mods: locked until a source challenge is done, then bought like a skin,
  then pressed to fit / remove on the loadout bike (`mods`, saved per loadout). One TextureMod at a
  time; changing the bike drops its mods, like its colors.
- **Mod unlock + unread** (built + playtested 2026-11-14): earning a reward mod pops a "{mod} unlocked!"
  callout with a `Thumbnail3D` of the rider's bike wearing it, held as long as the callout
  (`RidingHUDState.pop_unlocked`). The mod goes into `progression.unread_mods` until its Bike
  Mods row is focused; while unread, a gold `UnreadDot` marks that row, the Bike Mods row, loadout
  tabs whose bike type earned it, and the main menu's Customize button.
- **Career tab** (part of step 6, built + playtested 2026-11-14): the Saves menu's Career tab reads
  `progression.stats` into Riding / Tricks / Events sections, a line per stat with columns Total
  then each bike type (`SaveManager.stat_type_key`); run stats (tricks, airtime) show count, total
  time and best. Only stats the save has show. Distance shows in miles to match the HUD's mph. The
  profile card has no Career tab. These stats double as achievement progress; only the Steam
  side (step 5) is missing.
- **Level-up callout** (built + playtested 2026-11-14): `SaveManager.earn` emits `leveled_up` once per
  level crossed; `RidingHUDState` pops a held "Level N!" with `CONFETTI_HORN`, then "{bike}
  unlocked!" with its thumbnail for each bike whose `unlock_level` that is.
- **Challenge content** (2026-11-15): 8 challenges per type, every pattern family a reward;
  targets are first-pass. The daily pool has 8 templates.
- **Mod markers** (2026-11-15): wheelie bar, training wheels and wings markers placed on every
  skin.
- **Sport's level gate:** stays at its current `unlock_level` (decided 2026-11-15).
- **Demo thank-you** (built 2026-11-16, untested): in the demo build, finishing every type's
  challenge list plays `ChallengeManager`'s one-step `DemoThanksTour` (`play_once`, so once per
  save, `dbg_unlock_all` too); closing it returns the rider to free play.


## Next

In build order:

1. **Payouts:** size challenge and daily rewards. Bike challenges all pay the
   `ChallengeDefinition` default and dailies all pay the same; none are sized (see
   [Economy](./Economy.md)).
2. **Challenge polish:** confetti VFX (completion only plays `CONFETTI_HORN` today), the Daily
   tab's time to reset, and auto-opening the card on unseen dailies (TODO in `ProfileCard`).
3. **Mod effects** (rest of step 2): each attachment mod's [effect](#mod-effects).
4. **Console commands** (step 9): `add_bike_level <type> <levels>`, `unlock_bike_max <type>`.
5. **Steam stats + achievements** (step 5): full build only.

Still open:

- **Variant audio:** engine sound is per skin already (`engine_sound_id` + pitch/curves); new
  sounds come later.


## 3D models to make

**Bike skins** (unlocked by finishing the type's challenge list):

| Type | Skin | State |
|---|---|---|
| Mini | Bicycle | No model |
| Naked | ADV | No model |
| Sport | Retro sport | No model |
| Sport | Street vendor cart | Model exists (one mesh); needs the split below |

**Bike mods** (the mastery ladder, see [Bike challenges](#bike-challenges-and-mastery)):

| Mod | Model | Marker |
|---|---|---|
| Wheelie bar | `player/bikes/assets/Mods/WheelieBar_*.glb` | `wheelie_bar_marker_*`, placed on every skin |
| Training wheels | `player/bikes/assets/Mods/TrainingWheels_*.glb` | `training_wheels_marker_*`, placed on every skin |
| Wings (sport) | `player/bikes/assets/Mods/Wings_*.glb` | `wings_marker_*`, placed on every skin |
| Exhaust | No model | none yet |

An unlocked mod fits any bike, so every bike skin needs each marker placed. Authoring follows the
other bike markers: `PlayerEntity`'s `TrainingWheelsMarker` / `WheelieBarMarker` (under
`VisualRoot/IKTargets`) load from the definition and Save Default Pose writes them back.
Textures are mods too, but they aren't models.

**Every bike skin needs** (`bike_skin.gd` drives these):

- Separate objects for `FrontWheel`, `RearWheel` and a steering node (`Handlebars` /
  `RotationPoint`) that parents the bars, fork and front wheel. Pivots at the wheel axles and the
  steering head. Matches Grom (`RotationPoint/FrontWheel`, `RearWheel`) and naked
  (`Handlebars/FontWheel`).
- The steering node's origin on the centreline with zero rotation (the game overwrites it).
- The paintable body as its own object or material slot.
- Optional: a separate taillight object, for the brake light and boost trail.

Lessons from the scooter and cruiser: an unscaled or +X-facing glb is fixed on the skin (the
cruiser rotates -90° and scales to 0.14; its wheels spin on +Z), and markers can be copied from a
same-type bike apart from the wheels.


## Goal

Give players something to grind while they ride, Call of Duty camo style: challenges to chase in
free roam and in events, unlocks that show progress, and money to spend on what they want.


## The loop

- **Money buys, levels unlock.** Most things must be unlocked first, then bought with $.
- **Events** pay money + XP (see [Payouts](./Economy.md#payouts)). They're the main income.
- **Challenges** pay money + XP and level up the bike type you did them on. Bike levels unlock
  mods and, at the top, the type's other skins.
- **Dailies** are short challenges that rotate each day, a bonus on top of events.
- **Stats** count everything, lifetime and per bike type. They feed challenges, Steam
  achievements and the Career page.


## What exists

- `PlayerDefinition.money` is spent on garage skins and horns (`SaveManager.purchase`) and on
  priced `FreeRoamActivity`s and fuel-up pumps (`SaveManager.spend`), and earned from event
  [payouts](./Economy.md#payouts) (`SaveManager.earn`).
- `PlayerDefinition.xp` is earned the same way. `level()` derives the rider level shown on the
  riding HUD from `XP_PER_LEVEL`; each level costs more than the last. It gates bikes
  (`unlock_level`).
- `current_save["progression"]` holds per-event time attack PBs and `owned` skin paths.
  `TimeAttackComponent` and `RunnerGameMode.rpc_earn` are the pattern for writing a client's save
  from a server-run event: the server RPCs each client, which writes its own save.
- **Garage shop:** characters, horns and bikes cost money; colors are free. Bikes can also need
  a rider level (`unlock_level`, checked by `SaveManager.is_locked()`). A 0 price
  counts as owned (`SaveManager.is_owned()`). A new save owns only what its default loadout uses.
  The garage (`garage_ui.gd`, free roam `GarageActivity` or the customize menu) lists every skin on
  disk with its price, tinted when unaffordable.
- `RaceChallenge` (mid-race side challenges) and `StuntChallengeGameMode` already use the word
  "challenge". The new challenges are a separate system; code names must not collide.


## Economy

Earning, payouts, rider level and pacing targets are in [Economy](./Economy.md).

### What's locked

| Item | Unlocked by | Then |
|---|---|---|
| Mini bike (Grom) | owned on a new save | — |
| Naked, sport bikes | rider level (sport's is higher) | bought with $ |
| Other skins of a type | that type's mastery (`unlock_mastery`) | bought with $ |
| Bike mods | finishing that type's whole challenge list | bought with $ (default $200) |
| Bike textures | one family per finished challenge, with its color `variants` | bought with $ |
| Characters | nothing | bought with $ |
| Horns | nothing | bought with $ |
| Colors | nothing | free |

Unlocked mods and textures fit any bike, not only the type that unlocked them; each skin places
its own attach markers.


## Bike types and skins

Three types, each with skins that share its stats:

- **Mini:** Grom; scooter, bicycle.
- **Naked:** naked; cruiser, ADV.
- **Sport:** sport; retro sport, street vendor cart.

The first skin is the one you buy; the rest unlock when the type's challenge list is finished.
Skins share their type's stats through `BikeTypeDefinition` ([Built](#built)).


## Challenges

One system serves bike challenges and dailies. A challenge has a goal, a target, an optional
context (which mode it must happen in), and pays money + XP.

Goal shapes seen so far:

- **Count of qualifying events:** 10× 5s wheelies, 10× 3s stoppies, 50 bunny hops, win 5 stunt
  battles, spill no gas 10×.
- **Cumulative total:** 1 minute of total airtime.
- **Single best:** hold a 10s wheelie.
- **In a context:** 10 backflips *in a stunt race*, complete 5 time trials.

Challenges count in single player and multiplayer, free roam and events, each rider into their own
save (same rule as payouts). NPCs never count.

### Bike challenges and mastery

- **One list per bike type,** 8 challenges, about half unique to the type. All skins of a
  type count toward its list. More tricks are planned, so lists will grow.
- **Mastery:** each finished challenge levels the bike type up by one, to a max of 8 (the list). "Mastery"
  is a working name to keep it apart from rider level on screen.
- **One mod per type, at the end of its list** (mastery = the full list): mini unlocks the
  wheelie bar, naked the training wheels, sport the wings.
- **A texture per challenge:** each finished challenge can unlock a body texture (a `BikeMod`
  painting the paintable body). The first is the repeating arrow from the arrow walls
  (`levels/assets/props/repeating_arrow_texture.tres`). Each texture is a pattern family whose
  color `variants` unlock with it. Mini gets the basic patterns, naked cooler ones, sport the
  trippiest; nothing is free.
- A **capstone** (e.g. the airtime total) is naturally the last one done but isn't locked behind
  the others. Finishing the list (max mastery) unlocks the type's other skins.

### Mod effects

Each attachment mod also changes how the bike rides (none built yet):

- **Wheelie bar:** prevents looping out; sparks at the balance point (no ground check).
- **Training wheels:** prevents lowsides.
- **Wings:** slower fall, so more airtime.

These bend the [no stat upgrades](#avoid) rule; mods fit any bike and anyone can earn them.

### Dailies

Same goal shapes as bike challenges, smaller targets. Three a day, drawn from a pool of templates,
counted on any bike, reset at local midnight, no rerolls.

### Completion

Only on completion, never as a live tracker: a toast with confetti VFX and a party-balloon sfx,
plus the existing `+$N` / `+N XP` pops (`RidingHUDState.pop_earned`). `AudioManager` has a
`CONFETTI_HORN` sfx that may fit. Progress shows in the pause menu and the
[Challenges menu](#challenges-menu).


## Stats and achievements

- **Two scopes:** lifetime totals, and per-bike-type counters. Both saved.
- **Broad set for the Career page,** not only what challenges read: trick counts and times
  (wheelie, stoppie, balance point, airtime, flips, grinds), crashes, wins and finishes by mode,
  plus distance, top speed, near misses and money earned.
- **The tutorial records no stats,** so it advances no challenges or dailies. Its completion
  payout still pays (see [Economy](./Economy.md#economy-pass)).
- **Save is the source of truth.** The same counters push to Steam stats, which drive Steam
  achievements. Achievements are bragging rights for 100%ing; they unlock nothing in game.
- **The demo ships no Steam achievements,** but the system is built and the demo still saves
  stats; achievements are configured on the full app only.
- Achievement ideas: 5 minutes total wheelie time in the balance point; unlock each bike type;
  win 100 stunt races; win 100 stunt battles; crash 1,000 times.
- "In the balance point" is `MovementController.in_balance_point`; stats must read it, not copy it.


## Challenges menu

A new menu, reachable from the main, play, lobby and pause menus:

- **Career:** lifetime stats, achievement progress, rider level and its unlock track.
- **Daily:** today's three, progress, time to reset.
- **Per-bike:** each type's mastery level, challenge list, mod ladder and the skins it unlocks.

The pause menu also shows challenge progress. The garage must show a lock state with its
requirement next to the price; locked items can't be bought.

**Decided 2026-11-14:** Career lives only in the Saves menu, not the profile card.

**Idea:** the main menu's profile card (`ProfileCard`, top right) could show the dailies or
Career at a glance (e.g. daily progress under the level and money), or open the Career / Daily
pages on click. It opens the Saves menu today, so this needs deciding.


## Save slots

Decided 2026-11-10. Demo and full builds share `user://` (`export.sh` only swaps the app id) and
Steam Cloud syncs `savegame_*.json`, so demo saves are named `savegame_%d_demo.json`: still inside
the cloud pattern, never colliding with a full save. Each build lists only its own saves. See also
"Demo savegame" in [Demo release](../Done.md#demo-release).

- **Saves menu:** the main menu's save card opens a horizontal row of slot cards (scrollbar hidden): one
  per save on disk, then empty cards in the lowest free slots until there are at least 3.
- **Active slot:** saved in `settings.json`, one key per build (`save_slot`, `demo_save_slot`),
  default 1. Its card shows "(active)" in blue at the top.
- **Card:** a still preview of the save's active loadout at the top, a renamable name (stored in
  the save; blank shows "Save N"), rider level, money and save version. Clicking the card asks
  "Load?" and makes it active (not on the active or an old card, which also don't hover); Delete
  asks first. An empty card is a big `+` that starts a new save there and makes it active.
- **Preview:** `SavePreview`, a `SubViewport` posing a `RiderVisual`, drawn once each time the
  menu opens. Never written to disk.
- **Main menu** shows the active save top right (`ProfileCard`, replacing the old greeting):
  the rider in a circle, level and money, the save name small. Clicking it opens the Saves menu,
  from the main, play, lobby, customize (not the free-roam garage bay) and pause menus. In a
  session (lobby, customize from the lobby, pause) the Save Slots tab is disabled.
- **Old versions** (any `version` but `save_version`) are grayed out, show their version, and can
  only be deleted. A migrate button comes later.
- **Boot on an old version:** the old file is kept, and a new save starts in the first free slot
  (4+ if 1–3 are taken), which becomes active. Corrupt files are still replaced in place.
- **Deleting the active save** switches to another current-version save, or a new one if none
  are left.


## New systems

A sketch for whoever builds this, roughly in build order. Calls marked *(builder)* are open to a
better idea; the rest were decided.

1. **Bike type split.** A per-type resource holds everything that affects simulation: the
   Gearing, Physics and Tricks groups, and collision *(builder: collision is simulation, so it
   goes with the type)*. `BikeSkinDefinition` keeps mesh, markers, rider pose, mods and audio,
   and points at its type. The type also carries its challenge list and mod ladder. ~24 scripts
   reference `BikeSkinDefinition` (player, NPC racers, traffic, garage), so read through the
   definition rather than renaming every field read.
2. **Unlock requirements.** Bike skins and mods (not characters) get a
   requirement: rider level, mastery level, or finished list. One check (beside
   `SaveManager.is_owned()`) answers "locked, and why", used by the garage and `purchase()`.
3. **Stats tracker.** Server-side, ticking every rider from synced state like `RaceChallenge`
   does, and listening to `TrickManager.combo_banked` / `combo_voided` and crashes. Server-side
   because `trick_started` / `trick_ended` fire inside the rollback tick and repeat on resim.
   It sends each rider their own increments, batched rather than per frame *(builder: cadence)*,
   and the client writes its save and pushes Steam stats. Saved under
   `current_save["progression"]` as lifetime totals plus per-type counters.
4. **Challenges.** `ChallengeDefinition` resources *(builder: name, any that doesn't collide)*
   with a goal shape, target, optional mode context and reward. Bike lists live on the type
   resource; daily templates in a pool. Progress is fed by the same increments as stats. Saved
   per challenge, plus today's date and picks for dailies. Completion pays through
   `SaveManager.earn` and plays the [completion](#completion) juice.
5. **Steam stats + achievements.** Through `SteamManager` (never a static `Steam.` call).
   Several save slots share one Steam account, so Steam should only ever move up: push a stat
   only when the save's value is higher *(builder)*. The demo app has none configured, so the
   demo build (`UtilsConstants.is_demo_build()`) skips the Steam push; its stats still save.
6. **Challenges menu + pause panel.** A new `MenuState` with Career / Daily / Per-bike sections,
   wired from main, play, lobby and pause.
7. **Garage lock state.** The requirement next to the price; locked rows can't be bought.
8. **Save slot menu + demo file naming.** Only the demo's `save_path` changes (adds `_demo`);
   full saves keep their names (see [Save slots](#save-slots)).
9. **Console commands** for playtesting, beside `dbg_set_money` in `SaveManager`:
   `add_player_xp <amount>`, `add_bike_level <type> <levels>` (completes that many of the
   type's challenges, since mastery comes from challenges, not XP) and `unlock_bike_max <type>`.
   They write the save like normal progress, so the unlocks behave the same as earned ones.
10. **Economy pass.** The level-ramped payout (see [Economy pass](./Economy.md#economy-pass)), bike prices and
   level gates, daily rewards, starting money on `default_player_definition.tres`.

Depends on, but isn't part of this: NPC racer AI difficulty ramping with event difficulty, more
tricks for unique challenges, and the tutorial (which comes before all of this for a new player).


## Tests

`tests/unit/test_progression.gd` (GUT, run as in [Economy](./Economy.md#tests)) checks the list
rules, not their content: every type has the same number of challenges; all but the last reward a
`TextureMod` and the type has an `AttachmentMod` mastery mod; no reward or variant is given twice;
every `TextureMod` on disk is some challenge's reward (nothing free); variants have no variants;
every challenge title is localized; no skin's `unlock_mastery` exceeds its list; the three goal
shapes. Update it when a rule changes, not when content does.

## Avoid

- **Gating tricks:** shrinks the core fun.
- **Bike stat upgrades:** break multiplayer fairness. Skins of a type share stats for the same
  reason. Exception: [mod effects](#mod-effects).
- **Crew / club systems:** a lobby of friends already is one.


## Open questions

See [Next](#next).

- **Gamba wheel** on level up (in TODO): out for now.

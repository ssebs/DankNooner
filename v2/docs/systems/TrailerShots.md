# Trailer Shots

Choreographed stunts in real levels, rendered to video for marketing. Part of
[Architecture](./Architecture.md#trailer-shots).

Everything lives in `scripts/trailer/`. Bikes are keyed on an `AnimationPlayer`: no physics,
netcode, AI or managers, so a stunt happens the same way every run. The one exception is a crashed
rider's ragdoll, which is physics and can land slightly differently.

## How it fits together

- **Shot scene** (`shot_stunt_city.tscn`) is what you open and run: a real level plus a stunt. Level
  files are never edited. Its root script hides event arrows, checkpoints and start zones, as free
  roam does.
- **Stunt scene** (`backflip_to_smith.tscn`) holds the riders, props, camera and `AnimationPlayer`.
- **Clips** live in the stunt's animation library `.tres`, outside the scene, because keys inside an
  instanced scene are read-only in the editor.
- **`StagedRider`** (`staged_rider.tscn`) is a `RiderVisual` with skins picked in the inspector.
- **Shot camera** (`shot_camera.gd`) stays `offset` from `target` and looks at it.

## Editing a shot

Open the shot scene, expand `Stunt`, select its `AnimationPlayer` and pick a clip. Scrub the
timeline, then key changes with the key icons in the inspector.

- **Bike path:** key `position` / `rotation` on a rider.
- **Camera:** key `offset`, or `target` to cut to another rider. Moving the camera with the gizmo
  does nothing while it has a target. Tick **Preview** in the viewport to see through it.
- **Skins:** bike, colors and character on each rider. They only show when the shot runs.
- **Tricks:** method keys calling `start_trick` / `end_trick` with a `TrickController.Trick` name.
  Flips and grinds have no rider anim, so key the bike's rotation.
- **New tricks:** method key `play_anim` with any rider anim name, no `TrickController` entry needed.
  It looks in `trailer_rider_anims.tres`, then the game's library. To pose one by eye, author it on
  `PlayerEntity`'s `IKAnimationPlayer`, which saves to the game's library.
- **Boost trail:** key `boosting`.
- **Shotgun:** method keys `draw_shotgun`, then `fire_shotgun` with the target's path relative to the
  shooter (`../Pack2`). It's cosmetic: key `crash` on the target too.
- **Bat:** method key `play_anim` with `bat_swing`, which swings from the rider's right to their left and
  back. Key `crash` on the target when the bat reaches it (`bat_hit.tscn` is the example).
- **Crash:** method key `crash` with a launch velocity ragdolls the rider until the shot ends. Key the
  bike's fall and slide yourself. An optional second argument, `spin`, makes the body tumble.

### Keying rules

- +Z is forward. Negative `rotation.x` is nose up.
- After a flip, keep `rotation.x` at the full turn. Keying it back to zero spins the bike backwards.
- Cubic tracks overshoot around a hold: put two close keys at each end of it.

## Clips

Each clip is an animation in the same player. Use **Animation > Duplicate** to start a new one, and
turn on **Autoplay on Load** for the one to run.

Clips share the same riders and props, so anything that differs between them needs a key at the start
of every clip. For another camera angle on the same action, change only the camera keys.

## New stunts and maps

- **New stunt:** duplicate the stunt scene and its `.tres`, then assign the copy in the new scene's
  `AnimationPlayer`.
- **New map:** duplicate the shot scene, swap the level instance and move `Stunt` to a flat stretch.
  Turn on **Editable Children** for `Stunt` if the new scene lost it.

## Rendering

F6 previews the shot. With Movie Maker on, F6 renders the autoplay clip and quits when it ends. Every
render writes to the same file (Project Settings > Movie Writer), so rename it before the next one.
Engine audio is not included; add it in the edit.

For a GIF, run `python scripts/trailer/render_gif.py <shot scene name>`. It renders the shot's autoplay
clip to `tmp/<shot scene name>.gif`. Needs `ffmpeg`.

Or ask Claude to "create a new trailer gif that...": the `trailer-gif` skill stages it.

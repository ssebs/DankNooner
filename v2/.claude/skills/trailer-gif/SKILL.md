---
name: trailer-gif
description: Stage a choreographed stunt in a real level and turn it into a GIF. Use when the user says "create a new trailer gif that...", or asks for a new trailer shot, clip or trailer-only trick.
---

# New trailer GIF

Read `docs/systems/TrailerShots.md` first: it owns how shots, clips and method keys work. Then read
the stunt scene and `.tres` closest to the request, and copy its format.

1. **Pick the smallest container**
   - Same riders and props: new animation in that stunt's `_anims.tres`, set as `autoplay`.
     Key anything that differs between clips at 0s in every clip.
   - Different riders or props: new stunt scene and `_anims.tres`, plus a new `shot_<name>.tscn`.
   - Never edit level files or overwrite an existing clip, unless asked to change that clip.
2. **Rider anims.** Use a game trick (`start_trick`) if one fits. Otherwise add a new named animation to
   `scripts/trailer/trailer_rider_anims.tres` and key `play_anim`. `fist_pump` there is the template:
   - Tracks are `IKTargets/<Marker>:position` / `:rotation`; marker names are in
     `entities/npc/rider_visual.tscn`.
   - Values are deltas from the 0s key, so start and end at zero.
   - Rider space: +Z forward, +Y up, +X the rider's left.
   - Hands and feet only reach as far as the limbs; move butt, chest and head for whole-body tricks.
3. **Stage it.** Keep it short (GIFs get big). Put the action in frame, with the camera offset clear
   of riders and props.
4. **Verify headless.** Step the shot with a scratch `SceneTree` script (`--headless --fixed-fps 60
   --log-file <scratch path> -s <script>`; its `_process` must return a bool). Check:
   - no script errors, and every method key fires
   - riders stay clear of each other and of props, except where they should touch
   - the action is in the camera frustum when it happens
   - limb poses, read inside the skeleton's `skeleton_updated` signal (outside it you get the
     pose before IK and ragdoll)
5. **Render.** Only the user runs the game, so give them this to paste, then stop:
   `! python scripts/trailer/render_gif.py shot_<name>`
6. **Look at it.** Once `tmp/shot_<name>.gif` exists, pull a few frames with `ffmpeg` into the
   scratchpad and view them. Fix what looks wrong, then ask for another render.

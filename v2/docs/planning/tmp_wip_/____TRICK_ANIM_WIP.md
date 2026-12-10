# Trick anim cleanup (WIP)

Goal: trick anims smooth and realistic. Anims live in `resources/player/ik_anim_lib.res`, played by
`TrickAnimator` → `CustomAnimPlayer` (additive deltas from t=0). Axes: +Z forward, +X rider's left.

## Problems found (original anims)

1. **All keys linear, no easing.** Pose → hold → pose shapes start/stop at full speed: robotic.
2. **Euler wrap.** RightFootTarget yaw in kickflip, heelflip, shuvits, tre, lazer goes 2.62 → -2.06:
   the foot spins 268° the long way in 0.2s. Heelflip/lazer 0.35 key: ~190° twist + 145° roll in 0.15s.
3. **Flip pivot.** `BikeSkin:rotation` rolls the bike about its origin (ground between the wheels),
   so it swings out sideways and down instead of spinning under the rider.
4. **Poses.** Kicks shoot the rider straight up stiff-legged, toes pointed, left knee bent backward.
   High chair: feet splayed wide outside the bars, knees straight up, feet path goes through the bars.
   Hold tricks snap in over 0.2s.

## First pass (uncommitted, 2026-12-09)

- Bake script (`scratchpad/bake_anims.gd`, headless `-s`, restores the original lib first, saves
  `FLAG_COMPRESS`): per-key easing on all 14 trick anims, euler unwrap, heelflip/lazer foot flick
  re-posed, high chair rebuilt (arc key over the bars, feet together, hands on grips, longer entry),
  kicks: feet up, torso down, left knee forced forward.
- Code: `BikeSkin.pivot_spin()` / `SPIN_PIVOT`, called after anims and anim resets in
  `AnimationController` and `RiderVisual`. Note added to [AnimationController](../../systems/AnimationController.md).
- Original lib backed up in the session scratchpad (`ik_anim_lib.orig.res`).

## Playtest feedback on the first pass

- A little smoother overall.
- **High chair: "jank AF".**
- **Heel clicker: jank** (only got easing, so the pose/timing itself is the problem).
- **Kickflip: worse than before.** Suspects: the tuck (feet lift / torso drop), the forced left knee,
  or the centre pivot reading worse in game.

## Second pass (2026-12-10, untested)

- Kicks: dropped the feet lift / torso drop; only the left knee magnet moves (forward + up).
- Heel clicker: torso stays back instead of shoving forward over the bars.
- High chair: butt scooted up onto the tank, feet/knees narrowed to fit between the arms, torso leaned back slightly.
- New `SPREAD_EM_WHEELIE` (wheelie, double-tap-hold up): tank seat, legs wide with knees raised so the thighs clear the arms; wheelie/air/grind, SPREAD 'EM! callout, demo reuses high chair runs; scores like high chair.
- High chair feet: rest rotation pitched toes-up (was the original ~100° yaw, feet turned out).
- `RiderVisual.update_tricks` rests hands/feet on the unflipped bike (bots' limbs chased the spin).

## Open issues / next

- Review in game, not only the static renders: `RiderVisual.sync_targets` re-bases hands/feet on the
  bike every frame, while the player's AnimationController turns target sync off in the air, so the
  renders can differ from the game.
- Decide per change whether to keep or revert (easing and unwrap look safe; the pose changes are in question).
- Temp capture scene `tmp_anim_capture/` (untracked): renders trick contact sheets. Delete when done.
- Godot editor runs reorder `project.godot` folder_colors and leave `~*.dll` TMP files: revert them.

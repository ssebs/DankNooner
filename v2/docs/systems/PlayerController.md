# Player Controller

> Physics, procedural animations, rollback/sync, input, gearbox, crash, tricks

## Scene Structure

- PlayerEntity (CharacterBody3D)
  - Netfox Syncs (RollbackSynchronizer, TickInterpolator)
  - VisualRoot (Node3D) — rotates for lean (Z) and pitch (X), bike + rider together
    - CharacterSkin (with IKController + skeleton AnimationPlayer)
    - BikeSkin (visual mesh + steering proxy + wheels)
  - IKTargets/ — all IK markers (butt, chest, head, L/R hand/foot, L/R arm/leg magnets)
  - WheelMarkers/ — editor-authored wheel pivot markers
  - IKAnimationPlayer — IK marker animations (idle, polish)
  - CollisionShape3D
  - Front/RearRayCast
  - _Controllers/ — see below

`PlayerEntity._rollback_tick()` runs controllers in this order:
1. BoostController — first, and the only one that still runs while `is_crashed`
2. MovementController
3. GearingController
4. TrickController
5. CrashController

(InputController gathers input on `NetworkTime.before_tick_loop`, before the rollback tick.)

`bike_definition` and `character_definition` are `@export`'d on `PlayerEntity` and drive everything per-bike (mesh, collision, raycasts, rider pose, wheel markers, gearing, physics, trick limits — see [Skins.md](./Skins.md)).

## Netcode

> Hybrid: server-authoritative physics, client-local derived state

- **PlayerEntity** has
  - **RollbackSynchronizer** (vars to sync w/ lag comp)
    - Client-side prediction and Server reconciliation = Rollback
    - `input_controller.gd` "gathers" input for this process
      - `nfx_` vars are sync'd for use in `_rollback_tick()`
      - `rb_` vars are sync'd on PlayerEntity for discrete actions
  - **TickInterpolator** (smooth'd vars from above)
- Client => Server (input via RollbackSynchronizer):
  - `nfx_` input vars
    - `nfx_throttle`, `nfx_front_brake`, `nfx_rear_brake`, `nfx_steer`, `nfx_lean`, `nfx_boost_held`
    - `nfx_target_gear` (absolute requested gear — see GearingController below)
  - `rb_` oneshots (on PlayerEntity)
    - `rb_do_respawn` — triggered by CrashController auto-respawn or GamemodeManager
    - Consuming the flag anchors the respawn to that tick (`_respawn_tick` +
      `_respawn_target`); resims of that tick re-apply the state part
      (`_apply_respawn_state`) — otherwise netfox's resimulation (server: late remote
      input; client: prediction) rebuilds from pre-respawn history and undoes the
      teleport, and clients never see race-grid teleports (the first application lands
      on a predicted tick, which is never broadcast)
    - Signals:
      - `respawned(peer_id)`
      - `crashed(peer_id)`
      - `trick_started(peer_id, trick_type)`
      - `trick_ended(peer_id, trick_type)`
- Server => Clients (authoritative physics via RollbackSynchronizer):
  - `global_transform` (position & rotation)
  - `velocity`
  - TickInterpolator smooths: `global_transform`, `velocity`
- Client-local (derived from synced physics state, no sync needed):
  - Local InputController
    - `trick_held`
    - `clutch_held`
    - `cam_x`, `cam_y`
    - `cam_switch_pressed` signal
  - GearingController — clutch, gear shifts, RPM blend => `get_power_output()`, `get_gear_max_speed()`
  - TrickController — detects current trick from `movement_controller.pitch_angle`
  - CrashController — brake grab, crash detection, emits `crashed`
  - AnimationController — procedural animation + RiderState machine + IK target sync
  - CameraController — TPS near / TPS far / FPS switching
  - Audio — engine sound RPM parameter via `rpm_updated` signal

The riding HUD polls these same controllers, but it's no longer a player component — it lives in
`RidingHUDState` under the global `HUDManager`. See [Architecture — HUD Manager](./Architecture.md#hud-manager).

## State owned by each component

Netfox constrains **when** a var may be written (inside the rollback tick), not **where it
lives**. State belongs to the controller that owns the domain, and is registered on the
RollbackSynchronizer as `%Controller:var`. Writing any state property from a manager's
`_process()` does NOT work either way: `RollbackSynchronizer._before_tick()` re-applies every
state property from history each tick, wiping the write.

- **PlayerEntity** (synced or DELETE_ME)
  - `is_crashed` (DELETE_ME)
  - `grip_usage` (DELETE_ME — display only)
  - Owns IK marker nodes (`IKTargets/*`) and wheel markers (`WheelMarkers/*`)
- **BoostController** (synced) — the boost meter
  - `boost_amount` (in segments, capacity `BOOST_SEGMENTS`), `boost_burn_target`,
    `boost_burn_rate`, `boost_prev_held`, `is_boosting`
  - Filled by `ComboRules.accrue()` from `TrickController`'s tick, spent here, both inside the rollback tick
- **MovementController** (local, derived from physics)
  - `speed` — scalar speed from velocity
  - `roll_angle` — lean left/right
  - `pitch_angle` — wheelie (+) / stoppie (-), in **radians**
  - `yaw_angle` — twist left/right (unused currently)
- **GearingController** (local)
  - `_current_gear`, `_current_rpm`, `_clutch_value`, `_rpm_ratio`
- **TrickController**
  - `current_trick` (Trick enum: NONE, WHEELIE_SITTING, WHEELIE_MOD, STOPPIE, BACKFLIP, FRONTFLIP, THREESIXTY, HEEL_CLICKER, HIGH_CHAIR, TWO_LEFT_FEET, DRIFT) — local
  - `combo_time`, `combo_grace`, `combo_multiplier`, `combo_boost_earned` — synced
- **AnimationController** (local)
  - `current_state` (RiderState enum: RIDING, IDLE, RAGDOLL — TRICK is stubbed/disabled)
  - `_targets_synced_from_bike` flag

## Controllers

On `do_respawn`, PlayerEntity iterates `_Controllers` children and calls `do_reset()` on any that have it.

- **InputController** (`input_controller.gd`)
  - Local to client, extends Node3D
  - Gathers `nfx_` vars on `NetworkTime.before_tick_loop` for RollbackSynchronizer
  - Processes local input in `_process()`: gear shifts, trick held, clutch held, camera
  - `_auto_shift()` — automatic transmission when the `auto_transmission` setting is on,
    and **always while `BoostController.is_boosting`** (a boost spent on the limiter in the wrong gear is wasted).
    Up at `AUTO_UPSHIFT_RPM_RATIO` (set just under the rev limiter's cut so it shifts
    instead of bouncing off it), down once RPM has sat under `AUTO_DOWNSHIFT_RPM_RATIO` for
    `AUTO_DOWNSHIFT_DELAY` (straight to the gear road speed calls for, possibly skipping
    several, but never one landing above `AUTO_DOWNSHIFT_MAX_LANDING`), with
    `AUTO_SHIFT_COOLDOWN` between shifts. Braking skips both the delay and the cooldown for
    downshifts. Compares against `nfx_target_gear` rather
    than `GearingController.current_gear`, which only catches up on the next rollback tick.
  - Detects gamepad vs KBM via `_unhandled_input()`
  - Provides `add_vibration()` / `stop_vibration()` for controller rumble
- **CameraController**
  - Local to client
  - Directly set current_camera on client
  - `cam_switch_pressed` cycles TPS near → TPS far → FPS (saved as the `cam_mode` setting)
  - TPS framing comes from markers under `IKTargets`: `TPSCamMarker` (near), `TPSFarMarker`, and
    `TPSTrickMarker`, used during any trick (wheelies only once they reach the balance point) or after `TrickController.AIR_TRICK_MIN_AIRTIME` in the air (shorter
    hops keep the takeoff framing). During a trick the aim also swings from
    straight ahead onto the rider. Recenter starts `RESET_DELAY` after the last camera touch
  - Street race: while the minimap has a next checkpoint, the TPS cam drops the marker's lateral
    offset (centered behind the bike) and its resting orbit yaw eases toward that checkpoint,
    clamped by `CHECKPOINT_YAW_MAX_DEG`. Player cam input still overrides it until `RESET_DELAY`
- **AnimationController** (`animation_controller.gd`) — see [AnimationController.md](./AnimationController.md)
  - Local to client, runs in `_process()` (not rollback)
  - RiderState machine: RIDING ↔ IDLE, RAGDOLL (TRICK stubbed — see [AnimationController.md](./AnimationController.md))
  - In RIDING:
    - `visual_root.rotation.x` ← pitch (wheelie/stoppie), with pivot offset along the tire arc
    - `visual_root.rotation.z` ← lean from `movement_controller.roll_angle`
    - Procedural butt shift (lateral) and chest/butt fwd-back weight shift from `nfx_lean`
    - `_sync_targets_from_bike()` rebuilds hand/foot global transforms each tick from `BikeSkinDefinition` values, anchored to the steering handlebar parent (hands) and `bike_skin` (feet) — so steering flows through for free
  - IDLE: target sync OFF, plays IK "idle" animation
  - TRICK: IK off, skeleton AnimationPlayer drives pose
  - Editor tools: Init IK from Bike, Save Default Pose, Play Default Pose
- **MovementController** (`movement_controller.gd`)
  - Runs in `_rollback_tick()` via `on_movement_rollback_tick()`
  - `_speed_calc()` — derives speed from velocity, applies acceleration from `gearing_controller.get_power_output()`, engine braking, braking. Over the cap (`max_speed`, raised by boost) speed bleeds down at `OVER_CAP_BLEED` instead of snapping, so a boost's end or a landing kick eases off. Over the cap speed can only fall (slope gravity can't push it higher)
  - `_steer_calc()` — curve-based lean factor, turn radius from speed, applies `rotate_y()` and lean angle
  - `_velocity_calc()` — sets `player_entity.velocity` along forward dir, slope following, gravity
  - `_pitch_angle_calc()` — wheelie physics:
    - Clutch dump detection (`_update_clutch_dump_detection()`). A clutch-up lofts on every bike at
      any speed and in any gear (it skips the power gate), which is what lets the mini open a combo at speed;
      its kick's climb rate fades with speed down to `CLUTCH_KICK_MIN_FALLOFF`, while its extra loft
      still fades to nothing
    - Power wheelie initiation (throttle + wheel force over `POWER_WHEELIE_MIN_FORCE`)
    - Balance point zone with instability
    - Lean forward recovery
    - Bunny hop (`_bunny_hop_calc()`): from a wheelie up to `HOP_MAX_BALANCE_FRAC` of the balance
      point, leaning forward with the gas off rocks the nose down on the ground (`hop_pitch_vel`,
      scaled by wheelie angle), then launches `HOP_VELOCITY` up once pitch passes level, plus
      `HOP_RAMP_MULT` × any upward velocity already carried (ramps pop higher). Leaving a ramp lip
      mid-rock launches right away. Ramp hop: taking off going up in a wheelie with lean forward
      held launches the hop on the takeoff tick (any gas / wheelie height, no rock, so flips stay
      open). Any airborne launch also adds `HOP_RAMP_FORWARD` horizontal speed and sets synced
      `ramp_hopped` (cleared on landing), which lays the boost trail. The rock continues airborne,
      clamped at the stoppie threshold.
      On flat ground airtime stays under `AIR_TRICK_MIN_AIRTIME`. Sets
      `bunny_hopped` for the tick; TrickController latches `BUNNY_HOP` on the tap-trick latch
  - `_stoppie_calc()` — stoppie physics:
    - Manual: front brake + lean forward lifts the rear immediately
    - Auto: holding the front brake past `AUTO_STOPPIE_BRAKE` above `AUTO_STOPPIE_SPEED_FRAC` of `bd.max_speed` for `AUTO_STOPPIE_HOLD_SECS` lifts it without lean. Depth scales with brake pressure and keeps climbing while held (hold too long → over the bars); easing off lowers it. Hold timer `stoppie_brake_hold_time` is a synced state property
  - `_speed_calc()` reads `BoostController.is_boosting` to scale engine drive by
    `BOOST_ACCEL_MULT` and lift both the gear cap and the `bd.max_speed` ceiling by
    `BOOST_SPEED_MULT`
  - Landing forgiveness: after a flip attempt (`air_pitch_total` past a half turn), touching down
    within `LANDING_SNAP_ANGLE_DEG` of upright snaps pitch to neutral; worse lands keep their pitch
    and crash via CrashController's wheelie/stoppie limits. No stoppies under power (throttle > 0.5):
    a nose-first touchdown on the gas flattens, and `_stoppie_calc()` won't lift while on the gas
  - `_handle_player_collision()` — spawn protection to avoid spawning inside other players
  - Calls `player_entity.move_and_slide()` with `NetworkTime.physics_factor`
  - **Unstable surfaces** (collision layer 5 — gravel/sand/etc):
    - Cached per tick as `_on_unstable_surface` via `_detect_unstable_surface()` (iterates slide collisions after `is_on_floor_netfox()`)
    - `get_unstable_factor()` returns `bike_definition.unstable_surface_factor` (0..1) when touching layer 5, else 0 — set to `0.0` on dirtbike `.tres` to fully ignore
    - Effects scaled by factor: proportional drag (`UNSTABLE_DRAG_RATE`, caps top speed without stalling launches), reduced wheelie target (`UNSTABLE_WHEELIE_SUPPRESSION`, harder to hold a wheelie / reach balance point), reduced turn rate (`UNSTABLE_STEER_SUPPRESSION`)
    - CrashController also reads `get_unstable_factor()` (see below)
- **WobbleController** (`wobble_controller.gd`) — the speed wobble (tank-slapper)
  - Not ticked by `PlayerEntity`: MovementController calls `tick()` mid-tick, between
    `_drift_calc()` and `_steer_calc()`, because it carves heading via `rotate_y()` (ORDER MATTERS)
  - Damped oscillator on heading (`wobble_angle` / `wobble_vel`, synced); countersteer and
    off-gas + steer damp it, steering into the swing feeds it
  - Triggers: 1b high-speed brake entry (inline in `_drift_calc()`, above the bike's
    `brake_slide_wobble_speed_frac`), 2 bad landing
    (`kick_bad_landing()`), 5 wheelie set-down (`kick_from_misalign()`), 6 stick trick off the
    balance point (`trick_feed()`). External kicks (rams, wall glances, drift releases,
    `rb_do_wobble`) add to `wobble_vel` directly
  - CrashController highsides past `WOBBLE_CRASH_ANGLE_DEG`
  - AnimationController shakes the handlebars on their own, scaled by `get_amplitude()`
- **GearingController** (`gearing_controller.gd`)
  - `on_movement_rollback_tick()`:
    - Apply `input_controller.nfx_target_gear` (absolute requested gear, synced as netfox
      input — NOT edge-triggered, so stale-input reuse / dropped snapshots on the server
      can't skip or double-apply shifts), emits `gear_changed`
    - Each shift starts `shift_cut_timer` (`bd.shift_cut_time`): zero drive power while RPM
      glides to the new gear instead of snapping
    - Update `_clutch_value` from `clutch_held` input
    - Blend `_current_rpm` between free-rev and wheel-loaded RPM based on clutch engagement
  - Public API:
    - `get_power_output()` — throttle × power curve × torque multiplier × engagement
    - `get_gear_max_speed(gear)` — max speed for a gear
  - Emits `gear_changed(new_gear)`, `rpm_updated(rpm_ratio)`
- **TrickController** (`trick_controller.gd`)
  - Detects ground tricks (wheelie variants, stoppie) from `movement_controller.pitch_angle` and air tricks (flips, heel clicker, high chair) from input + airtime
  - Some tricks (e.g. high chair) latch — entry on a gesture, persist while the gating input + condition hold
  - Emits `trick_started(trick_type)` / `trick_ended(trick_type)` on transitions
  - Shuvits and tre / lazer flips: see [Shuvits](#shuvits)
  - `ComboRules.accrue()` (`utils/combo_rules.gd`, shared with race bots) — accrues its `combo_time` / `combo_grace` / `combo_multiplier` and
    fills `BoostController.boost_amount` while any trick is held. `TrickManager` banks the
    score off these when the combo ends — see [ComboAndBoost.md](./ComboAndBoost.md) for the
    full system + tunables
- **BoostController** (`boost_controller.gd`)
  - Runs **first** in the rollback tick, ahead of every other controller and evaluated even
    while crashed (the rest bail on `is_crashed`), so a crash mid-boost cancels the burn and
    its camera FX rather than latching them until the respawn
  - The meter is `BOOST_SEGMENTS` discrete segments. A rising edge on `nfx_boost_held` commits
    a burn down to `boost_burn_target` that **releasing the button cannot cancel**. One segment
    burns over `BOOST_SEGMENT_SECS`; pressing on a full meter instead commits the whole thing
    over `BOOST_FULL_BURN_SECS`. The rising edge uses the synced `boost_prev_held` so it
    survives resimulation
  - `apply_crash_void(earned)` — respawn subtracts only the in-progress combo's contribution;
    banked boost survives both the crash and the respawn. `do_reset()` clears the active burn
    but deliberately leaves `boost_amount` alone
- **CrashController** (`crash_controller.gd`)
  - Runs in rollback tick after the other controllers
  - Detects crashes from over-rotation (wheelie/stoppie past trick limits, side lean), stoppie steer washout, steep-slope stalls, speed-wobble and drift highsides / spinouts, brake washouts (a grabbed front brake held while leaned at speed: gamepad needs a fast squeeze, KBM any press; `washout_time` drives the tire squeal and holds `grip_usage` at its peak, and on gamepad a fast squeeze while leaned spikes `grip_usage` too), power washouts (more `drive` than the lean allows, held for the washout window above the washout speed; allowed gas falls off steeply only near max lean, leaving maintenance throttle at full lean; `power_washout_time` squeals and feeds `grip_usage` the same way), killbox/obstacle collisions (a glancing layer-2 hit reflects the heading off the wall, wobbles the rider away, and costs `WALL_GLANCE_SPEED_LOSS` instead), upside-down landings, landing while still mid air-trick (`TrickController.is_air_trick` — stick tricks only, not flips), and landing with the bike turned under the rider ([Shuvits](#shuvits))
  - **Unstable surfaces**: lean-crash threshold tightens (scaled by `movement_controller.get_unstable_factor()` via `UNSTABLE_LEAN_THRESHOLD_REDUCTION_DEG`); front brake while steering on unstable triggers a lowside (`UNSTABLE_LOWSIDE_BRAKE_THRESHOLD`, `UNSTABLE_LOWSIDE_STEER_THRESHOLD_DEG`)
  - `trigger_crash()` — sim state only: sets `is_crashed`, bumps the synced `crash_count`, and sets
    velocity (zero, or the highside launch). Ragdoll, camera and SFX fire in `PlayerEntity._process()`
    when `crash_count` changes while crashed, which emits `crashed(peer_id)`; the gamemode schedules
    the respawn. The counter (not the `is_crashed` edge) is what catches a respawn + re-crash inside
    one frame's ticks, which would otherwise emit nothing and leave the rider down for good
  - Every crash site tags a `CrashType` (lowside / highside / wall), stashed on
    `PlayerEntity.crash_type` (visual-only, not synced) for the bike wreck
- **BikeWreck** (`player/bikes/scripts/bike_wreck.gd`) — visual-only `RigidBody3D` the bike
  rides while crashed. On the crash edge it takes `IKTargets`' transform, fits a box to the bike
  meshes, and launches with `MovementController.pre_slide_velocity`: lowside tips onto the lean
  side and slides, highside pops up and barrel-rolls / flips, wall keeps its speed and lets
  physics bounce it. `IKTargets` (bike mesh, headlight, exhaust) follows the body in `_process`
  and is restored on the uncrash edge. Collides with the world but sits on no layer, so nothing
  hits it back. Sparks + the `CRASH_GRIND` loop run while it slides on contact, and a hard hit
  plays the gear clunk. A riderless bike only rests on a side: while touching something upright or
  upside down, it's rolled toward the nearer side. Doubled gravity keeps flights short. Simulated per peer, so each
  screen tumbles differently
- **Riding HUD** — no longer a player controller. `hud_controller.gd` was replaced by
  `RidingHUDState` (`managers/hud/riding_hud_state.gd`) under the global `HUDManager`. It polls the
  same controllers off `hud_manager.local_player` and feeds `BoostGauge` / `TrickPopups`
  (`player/hud_elements/`), with all display strings on `tr()` keys. See
  [Architecture — HUD Manager](./Architecture.md#hud-manager).

## Shuvits

The rider is goofy: the flips' legs point left. Kickflip (double tap right) kicks the right foot
back and rolls the bike +Z; heelflip (double tap left) flicks it forward and rolls −Z.

- **Spin** — leaving the ground mid-drift (`TrickController._update_drift_shuvit()`: the synced
  `_drift_takeoff_dir` from the last ground tick, fired once the jump is real so a drift over a
  bump doesn't spin: past `AIR_TRICK_MIN_AIRTIME`, or on the first air tick when the launch's
  `2·vy / FALL_GRAVITY` already clears it), or steer held the flip's way as a kickflip / heelflip pops
  (`_spin_with_flip()`), calls `MovementController.queue_shuvit()`: a whole turn onto the synced
  `shuv_target`, which the synced `shuv_yaw` (+ = nose left) spins toward at `SHUV_SPIN_SPEED`,
  clearing both on arrival. Drift left (`slip_angle` < 0) spins BS, right FS. A same-way queue
  mid-spin stacks a 720; the other way is ignored. While its paired flip is latched the spin
  instead follows `TrickController.paired_flip_progress()` (the roll window
  `FLIP_ROLL_START` / `FLIP_ROLL_END`, which must match the flip anims' roll keys), holding if
  already ahead, so a tre / lazer spins and rolls together. AnimationController chases `shuv_yaw` per
  frame, since it steps at the tick rate
- **Landing** — the landing tick clears both within `LANDING_SNAP_ANGLE_DEG` of a whole turn
  (dropping any queued turn). Otherwise `shuv_yaw` is left set and CrashController highsides on
  it, so landing mid-spin bails. Rails land through the same tick
- **Scoring** — `TrickController._latch_shuvit()` latches one trick per completed turn (0.9 turn,
  like `has_flipped()`; `_shuvs_awarded` is synced). Nose left is backside (`BS_SHUVIT`), right is
  frontside (`FS_SHUVIT`). `SHUV_FLIP_PAIRS` combines a shuvit with its flip (tre / lazer), so the
  drift or steer and the flip go the same way. Either order: a flip still latched when the turn completes
  upgrades keeping its timer; a flip tapped while the shuvit is latched upgrades and relatches for
  the flip. Landing mid-flip still bails. Any other latched tap trick holds the shuvit back until
  it ends; a 720 drops the first shuvit so the second re-latches
- **Visuals** — AnimationController sets `bike_skin.rotation.y` from `shuv_yaw` after the anim
  layers apply (a flip's roll track writes the whole rotation; euler YXZ rolls the flip about the
  spun bike). The `shuvit_bs` / `shuvit_fs` rider pose is scrubbed by the turn instead of played,
  and sits out the flip tricks, whose pose already has the rider up. On the player the shuvits
  skip their canned anims and tre / lazer play only their flip; bots and the tricks demo play the
  canned ones (they key the yaw themselves)

## Grinding

Skate-style rail grinds: land on a rail from a jump and ride it as a held trick. Lean and steer
set the pose, and the pose is the grind. Holding a shift too far bails. Limits reuse the bike's
pitch limits plus a yaw limit; there's no balance meter.

### Rails

- Collision layer 9 `grind` (`MovementController.GRIND_LAYER_MASK`), `BoxShape3D` colliders only,
  e.g. `levels/assets/props/grind_rail.tscn` (`length` export). Rails stay on layer 1 too, so the
  bike collides with them normally.
- The rail runs along the box's longer horizontal axis and the bike rides its top face. Sloped
  rails work (rotate the box); curved ones don't.

### Entry — `MovementController._try_start_grind()`

- Any tick of a real jump while descending, the bike snaps to the nearest `grind`-layer rail
  within `GRIND_SNAP_RADIUS` (a shape query, not slide contacts, so it needn't land squarely on a
  thin box), even up to `GRIND_SNAP_BELOW` under the rail's top (fell past it this tick).
- Travel direction is whichever end the velocity points toward. Speed along the rail under
  `GRIND_MIN_SPEED` is a normal landing instead.
- `grind_yaw` starts at heading vs rail direction, so landing crooked starts crooked. The usual
  landing crashes still apply (mid air-trick, upside down, pitch past the bike's limits).

### On the rail — `_grind_calc()`

- Kinematic: position is snapped to the rail's top line each tick (no `move_and_slide`), velocity
  is rail direction × speed, and `is_on_floor` reads true.
- Lean drives `pitch_angle` at `bd.rotation_speed`, steer drives `grind_yaw` at `GRIND_YAW_RATE`.
  Both hold with no input. Heading is the rail direction turned by `grind_yaw`.
- Speed eases toward `bd.max_speed` at `GRIND_ACCEL`, plus slope gravity (`SLOPE_GRAVITY`) along
  the rail. Roll eases to level.

### Exit

- Rail end: pops off with `GRIND_POP` up, keeping rail-direction momentum.
- Gas: drives off along the heading with the same pop, so turn across the rail first to leave
  sideways (straight lands back on the rail and re-grinds). Armed only once the gas has been
  released on the rail (`_grind_gas_released`), since it's often still held from the run-up.
- Bail (CrashController, `trigger_crash`): pitch past `max_wheelie_angle_deg` /
  `max_stoppie_angle_deg` (the existing checks), `|grind_yaw|` past `GRIND_MAX_YAW_DEG`, or speed
  under `GRIND_MIN_SPEED`.
- Respawn clears grind state (`do_reset`).

### Grind classification — `TrickController.grind_pose_trick()`

Pitch zones are the wheelie / stoppie thresholds. Yaw zones: straight, angled
(`GRIND_ANGLED_YAW_DEG`), sideways (`GRIND_SIDEWAYS_YAW_DEG`). Sideways also splits pitch at
`GRIND_SIDEWAYS_HARD_PITCH_DEG`. Positive yaw = turned left; cells read left / right.

| pitch \ yaw | straight | angled | sideways |
|---|---|---|---|
| hard front | nosegrind | crooked / overcrook | noseslide / noseblunt |
| front (stoppie side) | nosegrind | crooked / overcrook | willy / over willy |
| level | 50-50 | smith / feeble | boardslide / lipslide |
| back (wheelie side) | 5-0 | suski / salad | smith / feeble |
| hard back | 5-0 | suski / salad | tailslide / bluntslide |

- How you land picks the starting cell (level, wheelie or stoppie); steering and leaning move
  between cells. The tricks menu's Grind tab lists each grind with a `TRICK_HOWTO_<NAME>` phrased
  as "on a rail, lean / stay level X, then steer Y", since pitch is set on the rail, not only on landing.
- A held right-stick trick overrides the grind as `current_trick` (`TrickState.GRIND` row in
  `BINDINGS`; no trick button needed on the rail), and the grind keeps scoring underneath it. See
  [ComboAndBoost.md](./ComboAndBoost.md).

### Visuals

- Belly grinds (`AnimationController.BELLY_GRINDS`) ride a per-bike grind spot on the rail
  instead of the wheels. See [AnimationController — Belly grinds](./AnimationController.md#belly-grinds).
- `BikeWreck`'s sparks + `CRASH_GRIND` loop play at the wheels while `is_grinding`, so remote
  riders grind audibly too.

### Netcode

State properties on `MovementController`: `is_grinding`, `grind_from`, `grind_to`, `grind_yaw`,
`_grind_gas_released`. Entry is a shape query inside the rollback tick against static rails, so
resims reproduce it. The grind pose is derived from synced pitch / yaw, so every peer classifies
it the same way.

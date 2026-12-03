@tool
## make sure to set HACK region's vars!
## audio_manager & username
class_name PlayerEntity extends CharacterBody3D

## Used for internals
signal respawned(peer_id: int)

## Used for GameMode
signal crashed(peer_id: int)
## Crash-cleared edge (is_crashed true→false) — off-switch for crash visuals. See _process.
signal uncrashed
## Server, once per crash: how far the ragdoll flew from the bike wreck. See _update_launch_measure.
signal launch_measured(peer_id: int, meters: float)
# signal trick_started(peer_id: int, trick_type: int)
# signal trick_ended(peer_id: int, trick_type: int)

@export var bike_definition: BikeSkinDefinition:
	set(value):
		bike_definition = value
		if Engine.is_editor_hint() and is_node_ready():
			_editor_refresh_from_bike_definition()
@export var character_definition: CharacterSkinDefinition:
	set(value):
		character_definition = value
		if (
			Engine.is_editor_hint()
			and is_node_ready()
			and character_skin
			and character_skin.skin_definition != value
		):
			character_skin.skin_definition = value
@export var collision_shape_3d: CollisionShape3D

@export var input_controller: InputController
@export var animation_controller: AnimationController
@export var gearing_controller: GearingController
@export var trick_controller: TrickController
@export var crash_controller: CrashController
@export var movement_controller: MovementController
@export var wobble_controller: WobbleController
@export var camera_controller: CameraController
@export var boost_controller: BoostController

## Local-client only: log per-tick reconciliation correction to speed/velocity + rollback
## depth (rubber-band probe). Off by default; toggle in the inspector to diagnose desync.
@export var debug_netcode_metrics: bool = false
## Print the DebugUtils.Prof physics timing dump every 5s (covers NPCs too). PROF: temp
@export var debug_prof: bool = false # PROF: temp

@export_group("IK Targets")
@export var butt_target: Marker3D
@export var left_hand_target: Marker3D
@export var right_hand_target: Marker3D
@export var left_foot_target: Marker3D
@export var right_foot_target: Marker3D
@export var chest_target: Marker3D
@export var head_target: Marker3D
@export var left_arm_magnet: Marker3D
@export var right_arm_magnet: Marker3D
@export var left_leg_magnet: Marker3D
@export var right_leg_magnet: Marker3D

## Editor-only authoring handles for bike wheel positions. Drag in the viewport, then click
## "Save Default Pose" on AnimationController to write into BikeSkinDefinition. Runtime reads
## those .tres values directly (raycasts, wheelie/stoppie pivot) — these nodes are not used.
@export_group("Bike Wheel Markers (editor authoring)")
@export var front_wheel_ground_marker: Marker3D
@export var rear_wheel_ground_marker: Marker3D
@export var front_wheel_front_marker: Marker3D
@export var rear_wheel_back_marker: Marker3D
## Exhaust tip authoring handle (position + rotation). Save Default Pose writes it into
## exhaust_tip_position/exhaust_tip_rotation_degrees; runtime reads those .tres values to place flame VFX.
@export var exhaust_tip_marker: Marker3D
## Headlight authoring handle, same flow as exhaust_tip_marker (headlight_position/rotation_degrees).
@export var headlight_marker: Marker3D
## Gas cap authoring handle, same flow (gas_cap_position). Fuel-up aims the nozzle at it.
@export var gas_cap_marker: Marker3D
## Grind spot authoring handles, same flow (grind_spot_rear/front_position).
@export var grind_spot_rear_marker: Marker3D
@export var grind_spot_front_marker: Marker3D
## Bike mod authoring handles (position + rotation), same flow
## (training_wheels_marker_* / wheelie_bar_marker_* / wings_marker_*).
@export var training_wheels_marker: Marker3D
@export var wheelie_bar_marker: Marker3D
@export var wings_marker: Marker3D
## Editor only: attachments ride their marker (place it by eye); texture mods overlay the bike.
@export var mod_previews: Array[BikeMod] = []


## Local cosmetic decel pops / backfires (see _update_exhaust_pops).
@export_group("Exhaust Pops")
## RPM ratio floor below which no pops fire.
@export var exhaust_rpm_min: float = 0.7
## Throttle at/below this counts as "off the gas" for the decel window.
@export var exhaust_throttle_max: float = 0.05
## Chance a pop snaps the instant you go off the gas at high RPM (the chop).
@export_range(0.0, 1.0) var exhaust_pop_chance: float = 0.5
## Seconds you must keep coasting (off gas, high RPM) before the sustained burble can start.
@export var exhaust_burble_delay: float = 0.35
## Chance the burble plays once you've coasted past exhaust_burble_delay.
@export_range(0.0, 1.0) var exhaust_burble_chance: float = 0.5

## A crash's launch is measured once the ragdoll's hips stay below this (m/s)...
const LAUNCH_SETTLE_SPEED: float = 0.5
## ...for this long, so the stall on first hitting the ground doesn't read as stopped.
const LAUNCH_SETTLE_HOLD_SECS: float = 0.75

## Seconds of honking before the horn cools down; refills while quiet.
const HORN_BUDGET_SECS: float = 3.0
const HORN_COOLDOWN_SECS: float = 5.0

const ENEMY_MARKER_MATERIAL: Material = preload("res://levels/assets/props/marker_red.tres")
const FREE_ROAM_MARKER_MATERIAL: Material = preload("res://levels/assets/props/marker_teal.tres")

@onready var controllers_node: Node3D = %_Controllers

@onready var visual_root: Node3D = %VisualRoot
@onready var character_skin: CharacterSkin = %CharacterSkin
@onready var bike_skin: BikeSkin = %BikeSkin
@onready var bike_wreck: BikeWreck = %BikeWreck
## Red over other racers, teal in free roam
@onready var racer_marker: MeshInstance3D = %RacerMarker
@onready var rear_raycast: RayCast3D = %RearRayCast
@onready var front_raycast: RayCast3D = %FrontRayCast
@onready var rollback_sync: RollbackSynchronizer = %RollbackSynchronizer
@onready var exhaust_flame_particles: ExhaustFlameParticles = %ExhaustFlameParticles
@onready var boost_trail: BoostTrail = %BoostTrail
@onready var horn_player: AudioStreamPlayer3D = %HornPlayer
@onready var squeal_player: AudioStreamPlayer3D = %SquealPlayer
## Positional copies of AudioManager's sounds, for hearing other riders. See play_rider_sound().
@onready var remote_engine: EngineSoundEvent3D = %RemoteEngine
@onready var remote_exhaust_pop: AudioStreamPlayer3D = %RemoteExhaustPop
@onready var remote_exhaust_burble: AudioStreamPlayer3D = %RemoteExhaustBurble
@onready var remote_crash: AudioStreamPlayer3D = %RemoteCrash

var is_local_client: bool = false

#region HACK - set from spawn_manager
var audio_manager: AudioManager
var settings_manager: SettingsManager
var gamemode_manager: GamemodeManager
var hud_manager: HUDManager
var horn_definition: HornDefinition
var username: String
# `name` is also set from spawn_manager
#endregion

#region Netfox sync'd
# `global_transform`, `velocity` also sync'd
#endregion

#region DELETE_ME

# Crash state (synced)
var is_crashed: bool = false
## Bumped per crash so _process catches a respawn + re-crash between frames, which is_crashed alone hides.
var crash_count: int = 0

## Synced freeze MovementController honors in rollback. Set only via rb_lock_movement/rb_unlock_movement.
var movement_locked: bool = false

# Brake danger (local, display only)
var grip_usage: float = 0.0
#endregion

## Horn spam lockout left (local, _process). Read by the HUD.
var horn_cooldown_secs: float = 0.0

# Discrete actions (rb_* pattern)
var rb_do_respawn: bool = false
## Set by SpawnManager.crash_player when another racer rammed us — we can't see
## that collision ourselves (slide collisions only report what WE moved into).
var rb_do_crash: bool = false
## Set by SpawnManager.wobble_player (bat item, player-to-player tap) — injects a speed wobble.
## wobble_vel is synced state, so this rides the rollback tick + resim like the crash setter.
var rb_do_wobble: bool = false
var rb_wobble_strength: float = 0.0
## Set by SpawnManager.grant_boost on a pickup — adds one boost segment. boost_amount is synced
## state, so this rides the rollback tick + resim re-application (like rb_do_respawn) to survive.
var rb_add_boost: bool = false
## Set by SpawnManager.max_boost_player (debug console) — fills the meter. Rides the same
## rollback tick + resim machinery as rb_add_boost.
var rb_do_max_boost: bool = false
## Set by SpawnManager.set_boost_player (free-roam fuel-up) — sets the meter to rb_set_boost_amount.
var rb_set_boost: bool = false
var rb_set_boost_amount: float = 0.0
## Set by SpawnManager.near_miss_player — adds rb_near_miss_score to the combo. Rides the same
## rollback tick + resim machinery as rb_add_boost.
var rb_near_miss: bool = false
var rb_near_miss_score: float = 0.0
## Set by SpawnManager.glance_player — clipped traffic: wobble off rb_glance_normal and bank the
## combo. Rides the same rollback tick + resim machinery as rb_near_miss.
var rb_do_glance: bool = false
var rb_glance_normal: Vector3 = Vector3.ZERO
## Server only: trick boost fill multiplier for this rider's race standing (CatchUpComponent). The
## rollback tick copies it into the synced TrickController.catch_up_mult.
var catch_up_target: float = 1.0
## Freeze/unfreeze, set by CountdownTask + gamemode teardown. movement_locked is synced state, so
## applying it in the rollback tick lets the freeze reach clients — a write from outside never syncs.
var rb_lock_movement: bool = false
var rb_unlock_movement: bool = false
## Persistent respawn point. Set by SpawnManager.respawn_player_at (e.g. TeleportTask) or an R double tap,
## reset to identity to fall back to `get_parent().global_transform` (player_spawn).
## Persists across respawns so crashes after a checkpoint return to the checkpoint.
var rb_respawn_transform: Transform3D = Transform3D()
## One-shot respawn override, consumed by the next do_respawn() WITHOUT touching the
## persistent respawn point. Free roam crash respawns set this so you respawn where you
## crashed, while the pause-menu respawn button still returns to rb_respawn_transform.
var rb_respawn_transform_oneshot: Transform3D = Transform3D()
## Highside launch stashed by trigger_crash for the is_crashed-edge ragdoll. Visual-only, not synced.
var crash_launch_impulse: Vector3 = Vector3.ZERO
## Stashed by trigger_crash for the is_crashed-edge bike wreck. Visual-only, not synced.
var crash_type: CrashController.CrashType = CrashController.CrashType.LOWSIDE
## Stashed by trigger_crash for the trick feed's bail line (read on the server). Not synced.
var crash_hint: String = ""

## Tick the last respawn was anchored to + its resolved target. Netfox resimulates
## recent ticks when late input arrives (server: remote players; client: own prediction),
## rebuilding state from pre-respawn history — without re-applying the respawn on the
## resim of that tick, the teleport gets silently undone. Worse, the server's first
## application lands on a predicted tick, which netfox never broadcasts, so clients
## would never see race-grid teleports at all. See _rollback_tick.
var _respawn_tick: int = -1
var _respawn_target: Transform3D = Transform3D()

## Same resim protection for the boost grant: remember the tick + resulting meter so a resim of
## that tick re-applies the same absolute value instead of dropping the +1.
var _boost_grant_tick: int = -1
var _boost_grant_amount: float = 0.0
var _near_miss_tick: int = -1
var _glance_tick: int = -1

## Same resim protection for freezes — a dropped unlock leaves the rider frozen for good.
var _lock_tick: int = -1
var _lock_value: bool = false

# Process-side state tracking (not sync'd)
var _prev_is_crashed: bool = false
var _prev_crash_count: int = 0
## Server: seconds the measured crash's ragdoll has been still, -1 when none is being measured.
var _launch_t: float = -1.0
var _launch_prev_hips: Vector3 = Vector3.ZERO
## Local _process edge for the NOS boost SFX — plays once each time a boost fires.
var _prev_is_boosting: bool = false
## Exhaust-sound detection (local, _process): whether we're inside a decel window, how long we've
## coasted in it (gates the sustained burble), and whether the burble roll already happened.
var _exhaust_decel_active: bool = false
var _exhaust_coast_time: float = 0.0
var _exhaust_burble_rolled: bool = false
var _exhaust_prev_rpm: float = 0.0
var _horn_budget_secs: float = HORN_BUDGET_SECS

# Netcode metrics probe (debug_netcode_metrics) — predicted state snapshot taken before
# netfox re-applies authoritative state each rollback loop, on the local client only.
var _dbg_pre_speed: float = 0.0
var _dbg_pre_vel_len: float = 0.0
var _dbg_pre_pos: Vector3 = Vector3.ZERO
var _dbg_log_file: FileAccess = null


func _ready():
	# Relative to up_direction, which tracks loops — so walls stay walls (slide, not pin).
	floor_max_angle = deg_to_rad(80.0)
	DebugUtils.prof_enabled = DebugUtils.is_debug(debug_prof) # PROF: temp
	_init_mesh()
	_init_collision_shape()
	_init_ik()
	_init_raycasts()
	_init_controller_handlers()
	animation_controller.initialize()

	if Engine.is_editor_hint():
		return

	add_to_group(UtilsConstants.GROUPS["Racers"])

	# No shadow maps on WebGL — see LevelDefinition._ready
	if OS.has_feature("web"):
		for light: Light3D in headlight_marker.find_children("*", "Light3D", true, false):
			light.shadow_enabled = false

	# await get_tree().process_frame

	# Network authority
	set_multiplayer_authority(1)
	input_controller.set_multiplayer_authority(int(name))
	rollback_sync.process_settings()

	call_deferred("_deferred_init")


func _rollback_tick(delta: float, tick: int, _is_fresh: bool):
	if Engine.is_editor_hint():
		return

	if rb_do_respawn:
		rb_do_respawn = false
		_respawn_tick = tick
		_respawn_target = _pick_respawn_target()
		do_respawn()
	elif tick == _respawn_tick:
		# Resimulation of the respawn tick — re-apply the synced-state part (skip
		# one-time cosmetics like mesh/IK/audio) so the resim doesn't undo the teleport.
		_apply_respawn_state()

	if rb_do_crash:
		rb_do_crash = false
		on_crash()

	if rb_do_wobble:
		rb_do_wobble = false
		wobble_controller.wobble_vel += rb_wobble_strength # tank-slapper kick (synced state)

	if rb_lock_movement or rb_unlock_movement:
		# Unlock wins when both land on one tick (CountdownTask.freeze/unfreeze clear the other)
		movement_locked = !rb_unlock_movement
		rb_lock_movement = false
		rb_unlock_movement = false
		_lock_tick = tick
		_lock_value = movement_locked
	elif tick == _lock_tick:
		movement_locked = _lock_value

	# Boost grant: apply once, then re-apply the same meter on any resim of that tick (boost
	# is drained below, so this must land before the controllers run).
	if rb_add_boost:
		rb_add_boost = false
		boost_controller.add_segment()
		_boost_grant_tick = tick
		_boost_grant_amount = boost_controller.boost_amount
	elif rb_do_max_boost:
		rb_do_max_boost = false
		boost_controller.fill()
		_boost_grant_tick = tick
		_boost_grant_amount = boost_controller.boost_amount
	elif rb_set_boost:
		rb_set_boost = false
		boost_controller.boost_amount = rb_set_boost_amount
		_boost_grant_tick = tick
		_boost_grant_amount = boost_controller.boost_amount
	elif tick == _boost_grant_tick:
		boost_controller.boost_amount = _boost_grant_amount

	# Near miss: apply once, then again on any resim of that tick — resim restores the combo from
	# before it, so re-adding the same award lands it exactly once.
	if rb_near_miss:
		rb_near_miss = false
		_near_miss_tick = tick
		trick_controller.on_near_miss(rb_near_miss_score)
	elif tick == _near_miss_tick:
		trick_controller.on_near_miss(rb_near_miss_score)

	if rb_do_glance:
		rb_do_glance = false
		_glance_tick = tick
		_apply_glance()
	elif tick == _glance_tick:
		_apply_glance()

	if multiplayer.is_server():
		trick_controller.catch_up_mult = catch_up_target

	# Run other controllers (ORDER MATTERS)
	# Boost first — ahead of every controller AND evaluated even while crashed (unlike the
	# rest, which bail on is_crashed), so a crash mid-boost cancels the burn and its camera
	# FX instead of latching them until the respawn.
	var t := Time.get_ticks_usec() # PROF: temp
	boost_controller.on_movement_rollback_tick(delta)
	DebugUtils.Prof("player.boost", t) # PROF: temp
	t = Time.get_ticks_usec() # PROF: temp
	movement_controller.on_movement_rollback_tick(delta)
	DebugUtils.Prof("player.movement", t) # PROF: temp
	t = Time.get_ticks_usec() # PROF: temp
	gearing_controller.on_movement_rollback_tick(delta)
	DebugUtils.Prof("player.gearing", t) # PROF: temp
	t = Time.get_ticks_usec() # PROF: temp
	trick_controller.on_movement_rollback_tick(delta)
	DebugUtils.Prof("player.trick", t) # PROF: temp
	t = Time.get_ticks_usec() # PROF: temp
	crash_controller.on_movement_rollback_tick(delta)
	DebugUtils.Prof("player.crash", t) # PROF: temp


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	# is_crashed-edge visuals (outside rollback) so a reconciled-away predicted crash un-ragdolls itself.
	var new_crash := is_crashed and crash_count != _prev_crash_count
	if new_crash:
		# Respawned and re-crashed since last frame — close out the old crash first.
		if _prev_is_crashed:
			_exit_crash_visuals()
		_enter_crash_visuals()
	elif !is_crashed and _prev_is_crashed:
		_exit_crash_visuals()
	_prev_is_crashed = is_crashed
	_prev_crash_count = crash_count
	if _launch_t >= 0.0:
		_update_launch_measure(delta)

	_update_horn(delta)
	_update_exhaust_pops(delta)
	boost_trail.emitting = boost_controller.is_boosting or movement_controller.ramp_hopped

	if !is_local_client:
		# Synced state, so a remote rider's RPM is current every frame.
		if remote_engine.playing:
			remote_engine.set_rpm(gearing_controller.get_rpm_ratio())
		var is_free_roam := gamemode_manager.current_game_mode == GameModeType.Kind.FREE_ROAM
		racer_marker.material_override = (
			FREE_ROAM_MARKER_MATERIAL if is_free_roam else ENEMY_MARKER_MATERIAL
		)
		return

	# NOS boost SFX on the is_boosting rising edge — one-shot per boost.
	if boost_controller.is_boosting and !_prev_is_boosting and audio_manager:
		audio_manager.play_nos_boost()
	_prev_is_boosting = boost_controller.is_boosting


## Cosmetic exhaust sounds on decel, rolled by every peer off the rider's synced throttle.
## Distinguished by how long you coast (works on binary keyboard throttle, unlike release rate):
## a pop snaps the instant you go off the gas at high RPM, and the burble kicks in only if you
## keep coasting past exhaust_burble_delay. Runs in _process
## (not the rollback tick) so each rolls exactly once per decel; a resim would otherwise retrigger it.
func _update_exhaust_pops(delta: float) -> void:
	if !audio_manager:
		return
	var rpm := gearing_controller.get_rpm_ratio()
	var throttle := input_controller.nfx_throttle
	# Use the higher of this/last frame's RPM: fast free-rev spin-down can collapse RPM below
	# the threshold within the tick before _process samples the throttle chop, missing the pop.
	var decel := maxf(rpm, _exhaust_prev_rpm) > exhaust_rpm_min and throttle <= exhaust_throttle_max
	_exhaust_prev_rpm = rpm

	if decel and not _exhaust_decel_active:
		# Chop edge — went off the gas at high RPM. Snap a pop (with flame).
		_exhaust_decel_active = true
		_exhaust_coast_time = 0.0
		_exhaust_burble_rolled = false
		if randf() < exhaust_pop_chance:
			play_rider_sound(audio_manager.next_exhaust_pop(), remote_exhaust_pop)
			exhaust_flame_particles.pop()
	elif decel and _exhaust_decel_active:
		# Held the coast — after the delay, roll the sustained burble once.
		_exhaust_coast_time += delta
		if not _exhaust_burble_rolled and _exhaust_coast_time >= exhaust_burble_delay:
			_exhaust_burble_rolled = true
			if randf() < exhaust_burble_chance:
				play_rider_sound(audio_manager.exhaust_burble, remote_exhaust_burble)
				exhaust_flame_particles.burble()
	elif not decel and _exhaust_decel_active:
		# Back on the gas (or revs dropped) — cut any burble.
		_exhaust_decel_active = false
		stop_rider_sound(audio_manager.exhaust_burble, remote_exhaust_burble)
		exhaust_flame_particles.stop_burble()


## Every peer reads the honker's synced input, so the horn is positional for everyone.
## Restarting it whenever it finishes loops it for as long as it's held.
func _update_horn(delta: float) -> void:
	if !audio_manager:
		return
	horn_cooldown_secs = maxf(horn_cooldown_secs - delta, 0.0)
	if horn_player.playing:
		_horn_budget_secs -= delta
		if _horn_budget_secs <= 0.0:
			horn_player.stop()
			_horn_budget_secs = HORN_BUDGET_SECS
			horn_cooldown_secs = HORN_COOLDOWN_SECS
			if is_local_client:
				audio_manager.play_sfx(AudioManager.Sfx.MENU_ERR)
	else:
		_horn_budget_secs = minf(_horn_budget_secs + delta, HORN_BUDGET_SECS)

	var muted: bool = !is_local_client and settings_manager.current_settings["mute_other_horns"]
	var held := input_controller.nfx_horn_held and !is_crashed and !muted
	if held and !horn_player.playing and horn_cooldown_secs == 0.0:
		audio_manager.get_sound_event(horn_definition.sfx).play_on(horn_player)
	elif !held and horn_player.playing:
		horn_player.stop()
	# Every frame: a horn that ran out between frames never hits the stop branch.
	audio_manager.set_music_ducked(self, horn_player.playing)


## Crash-entered edge. Ragdoll on every peer; camera + SFX local; crashed(peer_id) drives respawn.
func _enter_crash_visuals() -> void:
	animation_controller.start_ragdoll(crash_launch_impulse)
	# MovementController bails while crashed, so pre_slide_velocity still holds the crash tick's.
	bike_wreck.start(crash_type, movement_controller.pre_slide_velocity)
	# The host's ragdoll is the official one; every peer's tumbles differently.
	if multiplayer.is_server():
		_launch_t = 0.0
		_launch_prev_hips = character_skin.ragdoll_controller.get_hips_global_position()
	crashed.emit(int(name))
	if !is_local_client:
		# Everyone else hears another rider go down, from where they went down.
		if audio_manager:
			remote_engine.stop_engine()
			audio_manager.bone_crack.play_on(remote_crash)
		return
	camera_controller.force_tps()
	if audio_manager:
		audio_manager.stop_revs()
		# TODO - use meme mode instead of hard coding this randomization
		randomize()
		match randi_range(0, 2):
			0:
				audio_manager.play_vine_boom()
			1:
				audio_manager.play_nuke()
			2:
				audio_manager.play_bone_crack()


## Crash-cleared edge. Rebuild mesh + IK because the ragdoll left rider/handlebar bones off base pose.
func _exit_crash_visuals() -> void:
	# Respawned before the body settled — measure where it got to.
	if _launch_t >= 0.0:
		_report_launch()
	bike_wreck.stop()
	animation_controller.stop_ragdoll()
	_init_mesh()
	_init_ik()
	uncrashed.emit()
	if is_local_client and audio_manager:
		audio_manager.play_revs(bike_definition)
	elif !is_local_client:
		_play_remote_engine()


## Server: report the launch once the ragdoll comes to rest.
func _update_launch_measure(delta: float) -> void:
	var hips := character_skin.ragdoll_controller.get_hips_global_position()
	var hips_speed := hips.distance_to(_launch_prev_hips) / delta
	_launch_prev_hips = hips
	_launch_t = _launch_t + delta if hips_speed < LAUNCH_SETTLE_SPEED else 0.0
	if _launch_t >= LAUNCH_SETTLE_HOLD_SECS:
		_report_launch()


## Flat distance, so landing on something tall doesn't add to it.
func _report_launch() -> void:
	_launch_t = -1.0
	var gap := character_skin.ragdoll_controller.get_hips_global_position() - bike_wreck.global_position
	launch_measured.emit(int(name), Vector2(gap.x, gap.z).length())


#region init
## Editor-only: keep bike-derived state in sync when bike_definition is swapped in the
## inspector. Without this, mesh/steering update via BikeSkin's setter but wheel markers,
## collision, raycasts and IK pose stay pointed at the old .tres.
func _editor_refresh_from_bike_definition() -> void:
	if bike_definition == null:
		return
	if bike_skin and bike_skin.skin_definition != bike_definition:
		bike_skin.skin_definition = bike_definition
	if collision_shape_3d:
		_init_collision_shape()
	if front_raycast and rear_raycast:
		_init_raycasts()
	# AnimationController.editor_auto_init() handles wheel markers, IK pose, hand/foot sync.
	if animation_controller:
		animation_controller.editor_auto_init()


## set definitions and apply mesh/colors/markers
func _init_mesh():
	bike_skin.skin_definition = bike_definition
	bike_skin.apply_definition()
	character_skin.skin_definition = character_definition
	character_skin.apply_definition()


## set collision shape from bike_definition
func _init_collision_shape():
	collision_shape_3d.shape = bike_definition.collision_shape

	collision_shape_3d.position = bike_definition.collision_position_offset
	collision_shape_3d.rotation_degrees = bike_definition.collision_rotation_offset_degrees
	collision_shape_3d.scale = bike_definition.collision_scale_multiplier


## Position ground raycasts at wheel positions from bike_definition.
## Wheel markers are authored under VisualRoot (yawed 180° to face -Z), so their
## positions are VisualRoot-local. The raycasts live in PlayerEntity space, so
## rotate the offsets by VisualRoot's basis or they land on the mirrored side.
func _init_raycasts():
	place_wheel_raycasts(front_raycast, rear_raycast, visual_root.transform.basis, bike_definition)


## Static so race bots place theirs the same way.
static func place_wheel_raycasts(
	front: RayCast3D, rear: RayCast3D, visual_basis: Basis, bike: BikeSkinDefinition
) -> void:
	front.position = visual_basis * bike.front_wheel_ground_position + Vector3.UP * 0.5
	front.target_position = Vector3.DOWN * 1.5
	rear.position = visual_basis * bike.rear_wheel_ground_position + Vector3.UP * 0.5
	rear.target_position = Vector3.DOWN * 1.5


func _init_ik():
	var ik_ctrl = character_skin.ik_controller
	butt_target.position = bike_definition.seat_marker_position
	ik_ctrl.set_targets(
		butt_target,
		left_hand_target,
		right_hand_target,
		left_foot_target,
		right_foot_target,
		chest_target,
		head_target,
		left_arm_magnet,
		right_arm_magnet,
		left_leg_magnet,
		right_leg_magnet
	)
	_apply_rider_pose_from_definition()
	ik_ctrl.create_ik()
	character_skin.enable_ik()


func _apply_rider_pose_from_definition():
	var bd = bike_definition
	if bd.chest_position is Vector3 and bd.chest_position != Vector3.ZERO:
		chest_target.position = bd.chest_position
	if bd.chest_rotation is Vector3 and bd.chest_rotation != Vector3.ZERO:
		chest_target.rotation = bd.chest_rotation
	if bd.head_position is Vector3 and bd.head_position != Vector3.ZERO:
		head_target.position = bd.head_position
	if bd.head_rotation is Vector3 and bd.head_rotation != Vector3.ZERO:
		head_target.rotation = bd.head_rotation
	if bd.left_arm_magnet_position is Vector3 and bd.left_arm_magnet_position != Vector3.ZERO:
		left_arm_magnet.position = bd.left_arm_magnet_position
	if bd.right_arm_magnet_position is Vector3 and bd.right_arm_magnet_position != Vector3.ZERO:
		right_arm_magnet.position = bd.right_arm_magnet_position
	if bd.left_leg_magnet_position is Vector3 and bd.left_leg_magnet_position != Vector3.ZERO:
		left_leg_magnet.position = bd.left_leg_magnet_position
	if bd.right_leg_magnet_position is Vector3 and bd.right_leg_magnet_position != Vector3.ZERO:
		right_leg_magnet.position = bd.right_leg_magnet_position
	if bd.left_hand_rotation is Vector3 and bd.left_hand_rotation != Vector3.ZERO:
		left_hand_target.rotation = bd.left_hand_rotation
	if bd.right_hand_rotation is Vector3 and bd.right_hand_rotation != Vector3.ZERO:
		right_hand_target.rotation = bd.right_hand_rotation
	if bd.left_foot_rotation is Vector3 and bd.left_foot_rotation != Vector3.ZERO:
		left_foot_target.rotation = bd.left_foot_rotation
	if bd.right_foot_rotation is Vector3 and bd.right_foot_rotation != Vector3.ZERO:
		right_foot_target.rotation = bd.right_foot_rotation


func _deferred_init():
	if int(name) == multiplayer.get_unique_id():
		is_local_client = true
		racer_marker.hide()
		camera_controller.deferred_init()
		_init_audio()
		hud_manager.local_player = self
		add_to_group(UtilsConstants.GROUPS["LocalPlayer"])
		if DebugUtils.is_debug(debug_netcode_metrics):
			_dbg_open_log()
			NetworkRollback.before_loop.connect(_dbg_before_loop)
			NetworkRollback.after_loop.connect(_dbg_after_loop)
	else:
		_play_remote_engine()


## The HUD holds a bare ref to the local player (hud_manager.local_player). Clear it on
## teardown so a stale read fails as a clean null (see RidingHUDState.Enter) rather than a
## "previously freed" crash. `== self` keeps this order-independent with the next player's spawn.
func _exit_tree():
	if is_local_client and hud_manager.local_player == self:
		hud_manager.local_player = null
	# Despawned mid-honk would otherwise hold the music ducked forever
	if audio_manager:
		audio_manager.set_music_ducked(self, false)
	if _dbg_log_file != null:
		_dbg_log_file.close()


func _init_audio():
	if !audio_manager:
		return
	gearing_controller.rpm_updated.connect(_on_rpm_updated)

	audio_manager.play_revs(bike_definition)


## Your own engine plays on AudioManager (_init_audio); everyone else's is positional.
func _play_remote_engine():
	if !audio_manager:
		return
	remote_engine.play_engine(audio_manager.get_engine_sound(bike_definition), bike_definition)


func _init_controller_handlers():
	gearing_controller.gear_changed.connect(_on_gear_changed)
	trick_controller.trick_started.connect(_on_trick_started)
	trick_controller.trick_ended.connect(_on_trick_ended)


#endregion


#region handlers
func _on_rpm_updated(new_rpm_ratio: float):
	if !audio_manager:
		return
	audio_manager.update_revs_rpm(bike_definition, new_rpm_ratio)


func _on_gear_changed(new_gear: int):
	DebugUtils.DebugMsg("Gear: %d" % new_gear, OS.has_feature("debug"))


func _on_trick_started(trick_type: TrickController.Trick):
	DebugUtils.DebugMsg(
		"Trick Started: %s" % TrickController.trick_to_str(trick_type), OS.has_feature("debug")
	)


func _on_trick_ended(trick_type: TrickController.Trick):
	DebugUtils.DebugMsg(
		"Trick Ended: %s" % TrickController.trick_to_str(trick_type),
		OS.has_feature("debug") and false
	)


#endregion

#region public api


## Out of sight and untouchable, e.g. parked in the garage. Set on every peer by SpawnManager.
func set_hidden(hidden: bool):
	visible = !hidden
	collision_shape_3d.disabled = hidden
	# A parked rider shouldn't idle where nobody can see it. Your own engine is the activity's call.
	if !is_local_client:
		if hidden:
			remote_engine.stop_engine()
		else:
			_play_remote_engine()


## Local rider: AudioManager's own non-positional sound. Anyone else: a positional copy on
## `remote_player`, so you hear where they are.
func play_rider_sound(event: SoundEvent, remote_player: AudioStreamPlayer3D):
	if is_local_client:
		event.play()
	else:
		event.play_on(remote_player)


func stop_rider_sound(event: SoundEvent, remote_player: AudioStreamPlayer3D):
	if is_local_client:
		event.stop()
	else:
		remote_player.stop()


func update_skins(new_bike_def: BikeSkinDefinition, new_char_def: CharacterSkinDefinition):
	bike_definition = new_bike_def
	character_definition = new_char_def
	_init_mesh()
	_init_collision_shape()
	_init_ik()
	_init_raycasts()
	# AnimationController caches _bd + base pose positions in initialize(); re-run so they
	# pick up the new bike's wheel positions, chest/butt offsets, etc.
	animation_controller.initialize()
	# Flush any active anim layers / procedural pose deltas accumulated against the old bike,
	# otherwise stale offsets stay baked into the IK markers until the next respawn.
	# Visual resets only — sim state is only ever written by the rollback tick.
	animation_controller.do_reset()
	camera_controller.do_reset()
	# Restart engine sound so the new bike's EngineSoundEvent gets its rpm_curve/pitch
	# range assigned — otherwise the next update_revs_rpm tick null-derefs rpm_curve.
	if is_local_client and audio_manager:
		audio_manager.play_revs(bike_definition)
	elif !is_local_client:
		_play_remote_engine()


## Resolve which transform the next respawn should use, consuming the one-shot.
## Snapshotted into _respawn_target when the respawn is anchored — consuming it inside
## do_respawn() would make resim re-applies fall back to the wrong transform.
func _pick_respawn_target() -> Transform3D:
	if rb_respawn_transform_oneshot != Transform3D():
		var target := rb_respawn_transform_oneshot
		rb_respawn_transform_oneshot = Transform3D()
		return target
	if rb_respawn_transform != Transform3D():
		return rb_respawn_transform
	return get_parent().global_transform


## Rollback-safe part of a respawn — only synced state (or vars feeding it), so it can
## be re-applied when netfox resimulates the respawn tick.
func _apply_respawn_state():
	global_transform = _respawn_target
	velocity = Vector3.ZERO
	# A crash voids only what the in-progress combo earned — boost banked by earlier
	# completed combos is yours to keep. Must run BEFORE the do_reset() loop below, which
	# clears the combo state this reads.
	boost_controller.apply_crash_void(trick_controller.combo_boost_earned)
	# Crashed while behind the race leader: back with a segment to catch up on.
	if is_crashed and trick_controller.catch_up_mult > 1.0:
		boost_controller.boost_amount = maxf(boost_controller.boost_amount, 1.0)
	is_crashed = false
	for child in controllers_node.get_children():
		if !child.has_method("do_reset"):
			continue
		child.do_reset()


## A glancing traffic hit (rb_do_glance): wobble off it and end the combo cleanly, so it banks.
func _apply_glance():
	crash_controller.glance_off(rb_glance_normal)
	ComboRules.end_combo(trick_controller)


## Rammed by another racer (AI or human) — the one who hit us detected it and
## broadcast, since we never see that collision ourselves.
func on_crash():
	# Already down (two riders piling in, or the RPC racing our own crash) —
	# re-triggering would restart the ragdoll on top of itself.
	if is_crashed:
		return
	crash_controller.trigger_crash(CrashController.CrashType.WALL)


func do_respawn():
	_apply_respawn_state()
	# Ragdoll teardown + mesh/IK ride the is_crashed edge now; do_respawn owns only the respawn-event bits.
	# Runs for every player on every peer — only our own respawn may touch our HUD.
	if is_local_client:
		hud_manager.go_to_riding_hud()
	respawned.emit()


#endregion


#region netcode metrics probe
## Open the Desktop log for this instance — _server when hosting, _client otherwise. Best-effort
## (mirrors the warmup marker write): a failed open just disables file logging, stdout still runs.
func _dbg_open_log() -> void:
	var suffix := "server" if multiplayer.is_server() else "client"
	var path := OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP).path_join("netcode_metrics_%s.txt" % suffix)
	_dbg_log_file = FileAccess.open(path, FileAccess.WRITE)
	if _dbg_log_file == null:
		DebugUtils.DebugErrMsg("[netcode] could not open log at %s" % path)
		return
	DebugUtils.DebugMsg("[netcode] logging to %s" % path)


## Snapshot our predicted state right before netfox re-applies authoritative state this loop.
func _dbg_before_loop() -> void:
	_dbg_pre_speed = movement_controller.speed
	_dbg_pre_vel_len = velocity.length()
	_dbg_pre_pos = global_position


## Log how far reconciliation yanked speed/velocity. Under steady input these should be ~0;
## a large recurring jump is the rubber-band. resim = ticks netfox resimulated this loop.
func _dbg_after_loop() -> void:
	var d_speed := absf(movement_controller.speed - _dbg_pre_speed)
	var d_vel := absf(velocity.length() - _dbg_pre_vel_len)
	var d_pos := global_position.distance_to(_dbg_pre_pos)
	if d_speed < 0.5 and d_vel < 0.5 and d_pos < 0.5:
		return
	var line := (
		(
			"[netcode] tick=%d resim=%d rtt=%.0fms offset=%.0fms | speed %.1f (Δ%.1f) | vel %.1f (Δ%.1f)"
			+" | pos Δ%.2f | rpm %.2f | gear %d target %d cut %.2f"
		)
		% [
			NetworkTime.tick,
			NetworkPerformance.get_rollback_ticks(),
			NetworkTime.remote_rtt * 1000.0,
			NetworkTime.clock_offset * 1000.0,
			movement_controller.speed, d_speed,
			velocity.length(), d_vel,
			d_pos,
			gearing_controller.get_rpm_ratio(),
			gearing_controller.current_gear,
			input_controller.nfx_target_gear,
			gearing_controller.shift_cut_timer,
		]
	)
	DebugUtils.DebugMsg(line)
	if _dbg_log_file != null:
		_dbg_log_file.store_line(line)
		_dbg_log_file.flush()


#endregion


func _get_configuration_warnings() -> PackedStringArray:
	var issues = []

	if movement_controller == null:
		issues.append("movement_controller must not be empty")
	if wobble_controller == null:
		issues.append("wobble_controller must not be empty")
	if input_controller == null:
		issues.append("input_controller must not be empty")
	if animation_controller == null:
		issues.append("animation_controller must not be empty")
	if gearing_controller == null:
		issues.append("gearing_controller must not be empty")
	if trick_controller == null:
		issues.append("trick_controller must not be empty")
	if crash_controller == null:
		issues.append("crash_controller must not be empty")
	if camera_controller == null:
		issues.append("camera_controller must not be empty")
	if boost_controller == null:
		issues.append("boost_controller must not be empty")
	if bike_definition == null:
		issues.append("bike_definition must not be empty")
	if collision_shape_3d == null:
		issues.append("collision_shape_3d must not be empty")
	if butt_target == null:
		issues.append("butt_target must not be empty")
	if left_hand_target == null:
		issues.append("left_hand_target must not be empty")
	if right_hand_target == null:
		issues.append("right_hand_target must not be empty")
	if left_foot_target == null:
		issues.append("left_foot_target must not be empty")
	if right_foot_target == null:
		issues.append("right_foot_target must not be empty")
	if chest_target == null:
		issues.append("chest_target must not be empty")
	if head_target == null:
		issues.append("head_target must not be empty")
	if left_arm_magnet == null:
		issues.append("left_arm_magnet must not be empty")
	if right_arm_magnet == null:
		issues.append("right_arm_magnet must not be empty")
	if left_leg_magnet == null:
		issues.append("left_leg_magnet must not be empty")
	if right_leg_magnet == null:
		issues.append("right_leg_magnet must not be empty")
	return issues

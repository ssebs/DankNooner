@tool
class_name CameraController extends Node3D

# Saved as the cam_mode setting — append only.
enum CameraMode {TPS = 0, FPS, TPS_FAR, NONE}

@export var player_entity: PlayerEntity
@export var input_controller: InputController

@export var fps_cam: Camera3D
@export var tps_cam: Camera3D

@export var fps_marker: Marker3D
@export var tps_marker: Marker3D
@export var tps_far_marker: Marker3D
## Framing used while airborne or in any trick, in both near and far.
@export var tps_trick_marker: Marker3D

const DEFAULT_CAMERA_MODE: CameraMode = CameraMode.TPS
const PITCH_MIN_DEG: float = -45.0
const PITCH_MAX_DEG: float = 60.0
const TPS_LOOK_HEIGHT: float = 0.75
## Street race: max yaw (deg) the resting cam turns toward the next checkpoint.
const CHECKPOINT_YAW_MAX_DEG: float = 15.0
## Drive to the start: how long the cam is held facing the start once the step begins.
const GUIDE_LOOK_SECS: float = 2.0

const FPS_PITCH_MIN_DEG: float = -30.0
const FPS_PITCH_MAX_DEG: float = 45.0
const FPS_YAW_LIMIT_DEG: float = 120.0

const RESET_DELAY: float = 3.0
const RESET_SPEED: float = 3.0
## Ragdoll speed (units/s) below which the crash cam holds its last travel direction.
const CRASH_DIR_MIN_SPEED: float = 1.0

## How fast accumulated screen-shake trauma bleeds off (per second).
const TRAUMA_DECAY: float = 1.8
## Max camera jitter angle (deg) at full trauma.
const SHAKE_MAX_ANGLE_DEG: float = 1.5
## Controller rumble intensity at full screen shake — vibration tracks the same shake amount
## as the camera, so every shake source (accel, cornering, brake danger, wheelie landings) rumbles.
const SHAKE_VIBRATION_SCALE: float = 1.0
## Speed change (units/s²) where accel/decel shake begins.
const ACCEL_SHAKE_THRESHOLD: float = 12.0
## Speed change (units/s²) where accel/decel shake is maxed.
const ACCEL_SHAKE_MAX: float = 60.0
## Trauma floor held at the most aggressive accel/decel.
const ACCEL_MAX_TRAUMA: float = 0.6
## Fraction of the speed-achievable max lean where hard-cornering shake begins (halfway).
const GRIP_SHAKE_THRESHOLD: float = 0.5
## Trauma floor held at full lean for the current speed — tires near their grip limit.
const GRIP_MAX_TRAUMA: float = 0.3
## Fraction of brake danger (grip_usage) where the near-washout shake begins.
const BRAKE_SHAKE_THRESHOLD: float = 0.6
## Trauma floor held at full brake danger — front tire on the edge of locking/washing out.
const BRAKE_MAX_TRAUMA: float = 0.4
## Max one-shot trauma burst on a wheelie landing (scaled by front-wheel drop speed).
const WHEELIE_LAND_TRAUMA: float = 0.35
## Front-wheel drop speed (deg/s) below which a wheelie landing adds no shake.
const WHEELIE_LAND_DROP_MIN_DEG: float = 60.0
## Front-wheel drop speed (deg/s) at which a wheelie landing adds full shake.
const WHEELIE_LAND_DROP_MAX_DEG: float = 400.0
## Max one-shot trauma burst on touching down from a jump (scaled by impact speed).
const JUMP_LAND_TRAUMA: float = 0.5
## Downward impact speed (units/s) below which a jump landing adds no shake — small hops.
const JUMP_LAND_IMPACT_MIN: float = 4.0
## Downward impact speed (units/s) at which a jump landing adds full shake.
const JUMP_LAND_IMPACT_MAX: float = 20.0
## One-shot trauma burst on crashing — the hardest hit.
const CRASH_TRAUMA: float = 1.0
## Rumble floor held while crashed, until respawn. Controller only — the screen doesn't shake.
const CRASH_RUMBLE: float = 0.4
## Light-motor rumble at top speed and full throttle. Controller only — the screen doesn't shake.
const ENGINE_RUMBLE: float = 0.6
## One-shot rumble kicks. Controller only — the screen doesn't shake.
const SHIFT_RUMBLE: float = 0.45
## Clutch-up kick at redline and full throttle; scales down with both.
const CLUTCH_UP_RUMBLE: float = 0.9
## Landing kick at JUMP_LAND_IMPACT_MAX.
const LAND_RUMBLE: float = 1.0
## Kick for setting a wheelie down gently; a slam scales up to LAND_RUMBLE.
const WHEELIE_LAND_RUMBLE: float = 0.4
## Kick for locking onto a grind rail.
const GRIND_LAND_RUMBLE: float = 0.7
## Rumble floor held while grinding.
const GRIND_RUMBLE: float = 0.3
## How fast a rumble kick fades (per second).
const RUMBLE_KICK_DECAY: float = 4.0
## Trauma floor at a full-blown speed wobble (tank-slapper); scales up as the wobble nears highside.
const WOBBLE_MAX_TRAUMA: float = 0.9
## Trauma floor held the whole time the bike is drifting.
const DRIFT_TRAUMA: float = 0.6
## One-shot trauma burst on passing traffic close.
const NEAR_MISS_TRAUMA: float = 0.6
## Fraction of the bike's max_speed where the FOV widen begins.
const FOV_SPEED_PCT_MIN: float = 0.2
## Fraction of the bike's max_speed where the FOV widen is maxed out.
const FOV_SPEED_PCT_MAX: float = 1.0
## Degrees added to the camera's base FOV at full speed.
const FOV_MAX_ADD: float = 15.0
## Degrees of extra FOV punch while boosting, on top of the speed-driven widen.
const BOOST_FOV_ADD: float = 12.0
## How fast the boost tint / FOV punch ramps in and out (exponential rate).
const BOOST_BLEND_SPEED: float = 6.0

## Base values when slider is at 0.5 (middle)
const MOUSE_SENS_SCALE: float = 0.003
const JOY_SENS_SCALE: float = 6.0
const DEFAULT_ORBIT_PITCH: float = -0.5
const BOOST_TINT_SHADER := preload("res://resources/shaders/boost_tint.gdshader")
## How quickly the smoothed accel estimate tracks raw frame-to-frame speed change.
const ACCEL_SMOOTH_RATE: float = 12.0
## Peak-hold decay (rad/s per second) for the wheelie-drop rate sampled across the land event.
const PITCH_DROP_DECAY: float = 30.0
## Near-stopped speed (units/s) below which brake danger is inert — grabbing the brake while
## parked pins grip_usage high but there's no momentum to wash the front out, so it must not shake.
const BRAKE_SHAKE_MIN_SPEED: float = 1.0

var current_cam_mode: CameraMode
var invert_cam: int = -1:
	set(value):
		invert_cam = 1 if value else -1

var _mouse_cam_sens: float = 0.0015
var _joy_cam_sens: float = 2.0
var _orbit_yaw: float = 0.0
var _orbit_pitch: float = 0.0
var _default_orbit_pitch: float = -15
var _mouse_delta: Vector2 = Vector2.ZERO
var _no_input_timer: float = 0.0
var _stick_trick_latched: bool = false # stick held since it was last trick input
var _checkpoint_yaw_bias: float = 0.0
## Counts down while the cam is held facing a guide target, see _update_guide_look.
var _guide_look_timer: float = 0.0
var _was_guided: bool = false
## Smoothed marker position — eases switches between the near / far / trick markers.
var _tps_marker_offset: Vector3 = Vector3.ZERO
## Smoothed 0..1 trick framing — swings the aim from straight ahead onto the rider.
var _trick_blend: float = 0.0
var _trick_framed: bool = false
## Orbit base yaw while crashed — follows the ragdoll's travel direction.
var _crash_yaw: float = 0.0
var _prev_focus_pos: Vector3 = Vector3.ZERO

var _fps_yaw_offset: float = 0.0
var _fps_pitch_offset: float = 0.0
var _fps_cam_offset := 0.75

# Juice FX state (local client only)
var _trauma: float = 0.0
var _tps_base_fov: float = 0.0
var _fps_base_fov: float = 0.0
var _tint_layer: CanvasLayer = null
var _tint_mat: ShaderMaterial = null
## Smoothed 0..1 boost blend — is_boosting is a hard bool, so ease it for the FX.
var _boost_blend: float = 0.0
var _prev_pitch: float = 0.0
var _pitch_drop_rate: float = 0.0 # peak-held downward pitch speed (rad/s) for landing shake
var _prev_speed: float = 0.0
var _accel_smooth: float = 0.0 # low-passed |accel| (units/s²) for accel/decel shake
var _prev_on_floor: bool = true
var _fall_speed: float = 0.0 # peak-held downward speed while airborne, for the landing burst
var _prev_crashed: bool = false
var _air_velocity: Vector3 = Vector3.ZERO # last airborne velocity, for the landing rumble
var _rumble_kick: float = 0.0
var _prev_shift_cut: float = 0.0
var _prev_clutch_dumping: bool = false
var _prev_grinding: bool = false
var _front_wheel_up: bool = false
## While set, switch_to_cam() makes this current instead of the rider's own cams.
var _override_cam: Camera3D = null

# TODO - zoom out w/ speed / current_trick != None


func _ready():
	if Engine.is_editor_hint():
		return


func _input(event: InputEvent):
	if Engine.is_editor_hint():
		return
	if !player_entity.is_local_client:
		return
	# Held trick turns the mouse into the trick stick (InputController), so it can't look too.
	if (
		event is InputEventMouseMotion
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and not Input.is_action_pressed("trick")
		and not Console.is_visible()
	):
		_mouse_delta += event.relative


func _process(delta: float):
	if Engine.is_editor_hint():
		return
	if !player_entity.is_local_client:
		return

	var adjusted_mouse := Vector2(_mouse_delta.x, _mouse_delta.y * invert_cam)
	# Once the stick is trick input it stays so until released — a direction still held as the
	# wheelie / jump ends shouldn't swing the camera.
	_stick_trick_latched = _stick_held() and _stick_is_trick_input()
	_update_guide_look(delta)
	_update_crash_yaw(delta)

	if _has_cam_input(adjusted_mouse):
		_guide_look_timer = 0.0
	# A stick held as trick input still counts, so the cam never recenters mid-trick.
	var touched := _stick_held() or adjusted_mouse.length_squared() > 0.01
	_no_input_timer = 0.0 if touched or _guide_look_timer > 0.0 else _no_input_timer + delta

	match current_cam_mode:
		CameraMode.TPS, CameraMode.TPS_FAR:
			_update_tps_input(delta, adjusted_mouse)
			_update_tps_camera(delta)
		CameraMode.FPS:
			_update_fps_input(delta, adjusted_mouse)
			_update_fps_camera()

	_mouse_delta = Vector2.ZERO
	_update_juice_fx(delta)


func _has_cam_input(mouse: Vector2) -> bool:
	var mouse_input := mouse.length_squared() > 0.01
	# When the right stick is trick input, only the mouse aims the camera (KBM keeps looking
	# around; a gamepad's stick is busy with tricks, so its camera holds at the reframed base).
	if _stick_is_trick_input():
		return mouse_input
	return mouse_input or _stick_held()


func _stick_held() -> bool:
	return absf(input_controller.nfx_cam_x) > 0.05 or absf(input_controller.nfx_cam_y) > 0.05


## True when the right stick is consumed by trick input (airborne / any wheelie / grinding / RB for
## TWO_LEFT_FEET, or still held since one of those), so the joystick must not also drive the camera.
## The mouse still can. The whole wheelie, not just the balance point, so drifting out of it
## mid-trick doesn't swing the camera. Never while crashed — movement state freezes on crash.
func _stick_is_trick_input() -> bool:
	if player_entity.is_crashed:
		return false
	var mc := player_entity.movement_controller
	var in_wheelie := mc.pitch_angle > deg_to_rad(TrickController.WHEELIE_PITCH_THRESHOLD_DEG)
	return (
		_stick_trick_latched
		or input_controller.nfx_trick_held
		or not mc.is_on_floor
		or in_wheelie
		or mc.is_grinding
	)


## Starts the hold when a guide target (drive to the start) first appears on the minimap.
func _update_guide_look(delta: float):
	var minimap := player_entity.hud_manager.riding_hud_state.minimap
	var guided := minimap.has_checkpoint and minimap.checkpoint_is_guide
	if guided and not _was_guided:
		_guide_look_timer = GUIDE_LOOK_SECS
	_was_guided = guided
	_guide_look_timer = maxf(_guide_look_timer - delta, 0.0)


#region TPS orbit
func _update_tps_input(delta: float, mouse: Vector2):
	if _guide_look_timer > 0.0:
		var t: float = RESET_SPEED * delta
		_orbit_yaw = wrapf(lerp_angle(_orbit_yaw, _get_checkpoint_bearing(), t), -PI, PI)
		_orbit_pitch = lerpf(_orbit_pitch, _default_orbit_pitch, t)
	elif _has_cam_input(mouse):
		_orbit_yaw -= mouse.x * _mouse_cam_sens
		_orbit_pitch -= mouse.y * _mouse_cam_sens

		# Skip the joystick while it's trick input — the mouse branch above still applies.
		if not _stick_is_trick_input():
			_orbit_yaw -= input_controller.nfx_cam_x * _joy_cam_sens * delta
			_orbit_pitch += input_controller.nfx_cam_y * invert_cam * _joy_cam_sens * delta

		_orbit_pitch = clampf(_orbit_pitch, deg_to_rad(PITCH_MIN_DEG), deg_to_rad(PITCH_MAX_DEG))
		_orbit_yaw = wrapf(_orbit_yaw, -PI, PI)
	elif _no_input_timer >= RESET_DELAY:
		var t: float = RESET_SPEED * delta
		# Ease the bias itself too — it jumps when the next checkpoint changes.
		_checkpoint_yaw_bias = lerpf(_checkpoint_yaw_bias, _get_checkpoint_yaw_bias(), t)
		_orbit_yaw = lerpf(_orbit_yaw, _checkpoint_yaw_bias, t)
		_orbit_pitch = lerpf(_orbit_pitch, _default_orbit_pitch, t)


func _update_tps_camera(delta: float):
	# Any long jump frames like a trick, so starting an air trick doesn't reframe mid-jump. Short
	# airtime holds the framing from takeoff. is_on_floor freezes on crash, so crash is checked first.
	var mc := player_entity.movement_controller
	var trick := player_entity.trick_controller.current_trick
	if player_entity.is_crashed or (mc.is_on_floor and trick == TrickController.Trick.NONE):
		_trick_framed = false
	elif mc.is_on_floor:
		# A wheelie reframes once it reaches the balance point, then holds until it ends.
		var is_wheelie := trick in [TrickController.Trick.WHEELIE_SITTING, TrickController.Trick.WHEELIE_MOD]
		_trick_framed = _trick_framed or not is_wheelie or mc.in_balance_point
	elif mc.air_time >= TrickController.AIR_TRICK_MIN_AIRTIME:
		_trick_framed = true
	_trick_blend = lerpf(_trick_blend, 1.0 if _trick_framed else 0.0, RESET_SPEED * delta)
	var marker_target: Vector3 = (
		tps_trick_marker.position if _trick_framed else _get_tps_base_marker().position
	)
	# Center behind the bike while racing — the free-roam lateral offset hides the road ahead.
	if _is_street_racing() and not _trick_framed:
		marker_target.x = 0.0
	_tps_marker_offset = _tps_marker_offset.lerp(marker_target, RESET_SPEED * delta)
	# Marker lives under VisualRoot (yawed 180°), so x/z negate into the player-space orbit frame.
	var lateral: float = - _tps_marker_offset.x
	var distance: float = - _tps_marker_offset.z
	var height: float = _tps_marker_offset.y

	var focus: Vector3 = _get_tps_focus_position()
	var yaw: float = _get_tps_base_yaw() + _orbit_yaw
	# Aim point shares the marker's lateral offset so the cam looks straight ahead, not angled in;
	# a trick drops it so the cam aims at the rider.
	var look_lateral: float = lateral * (1.0 - _trick_blend)
	var look_target: Vector3 = (
		focus + Vector3.UP * TPS_LOOK_HEIGHT + Basis(Vector3.UP, yaw) * Vector3(look_lateral, 0, 0)
	)

	var orbit_rot := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -_orbit_pitch)
	var cam_offset: Vector3 = orbit_rot * Vector3(lateral, 0, distance)
	cam_offset.y += height

	tps_cam.global_position = focus + cam_offset
	tps_cam.look_at(look_target)


func _get_tps_base_marker() -> Marker3D:
	return tps_far_marker if current_cam_mode == CameraMode.TPS_FAR else tps_marker


## When crashed, follow the ragdoll's hips so the camera tracks the tumbling character
## rather than the frozen player_entity.
func _get_tps_focus_position() -> Vector3:
	if player_entity.is_crashed:
		return player_entity.character_skin.ragdoll_controller.get_hips_global_position()
	return player_entity.global_position


## Player rotation is meaningless once ragdolling — follow the ragdoll's travel direction instead.
func _get_tps_base_yaw() -> float:
	if player_entity.is_crashed:
		return _crash_yaw
	return player_entity.global_rotation.y


## Eases _crash_yaw from the bike heading toward the hips' horizontal travel direction.
func _update_crash_yaw(delta: float):
	var focus_pos: Vector3 = _get_tps_focus_position()
	var vel: Vector3 = (focus_pos - _prev_focus_pos) / maxf(delta, 0.0001)
	vel.y = 0.0
	_prev_focus_pos = focus_pos
	# _prev_crashed still holds last frame here (juice FX updates it) — skip the bike→hips jump.
	if not player_entity.is_crashed or not _prev_crashed:
		_crash_yaw = player_entity.global_rotation.y
	elif vel.length() > CRASH_DIR_MIN_SPEED:
		_crash_yaw = lerp_angle(_crash_yaw, atan2(-vel.x, -vel.z), RESET_SPEED * delta)


## A race event with traffic. The minimap's live checkpoint (null pre-race / after finishing)
## doubles as the "racing" signal.
func _is_street_racing() -> bool:
	var event := player_entity.gamemode_manager.current_event
	return (
		event != null
		and event.definition.target_gamemode in [GameModeType.Kind.RACE, GameModeType.Kind.STUNT_RACE]
		and event.definition.enable_traffic
		and player_entity.hud_manager.riding_hud_state.minimap.has_checkpoint
	)


## Resting orbit yaw toward the next checkpoint, clamped so a gate behind doesn't spin the cam.
func _get_checkpoint_yaw_bias() -> float:
	if not _is_street_racing():
		return 0.0
	var limit: float = deg_to_rad(CHECKPOINT_YAW_MAX_DEG)
	return clampf(_get_checkpoint_bearing(), -limit, limit)


## Yaw off the bike's heading that faces the minimap's checkpoint target.
func _get_checkpoint_bearing() -> float:
	var to_ckpt: Vector3 = (
		player_entity.hud_manager.riding_hud_state.minimap.checkpoint_pos
		- player_entity.global_position
	)
	return wrapf(atan2(-to_ckpt.x, -to_ckpt.z) - _get_tps_base_yaw(), -PI, PI)


#endregion


#region FPS look
func _update_fps_input(delta: float, mouse: Vector2):
	if _guide_look_timer > 0.0:
		var t: float = RESET_SPEED * delta
		var limit: float = deg_to_rad(FPS_YAW_LIMIT_DEG)
		_fps_yaw_offset = lerpf(_fps_yaw_offset, clampf(_get_checkpoint_bearing(), -limit, limit), t)
		_fps_pitch_offset = lerpf(_fps_pitch_offset, 0.0, t)
	elif _has_cam_input(mouse):
		_fps_yaw_offset -= mouse.x * _mouse_cam_sens
		_fps_pitch_offset -= mouse.y * _mouse_cam_sens

		# Skip the joystick while it's trick input — the mouse branch above still applies.
		if not _stick_is_trick_input():
			_fps_yaw_offset -= input_controller.nfx_cam_x * _joy_cam_sens * _fps_cam_offset * delta
			_fps_pitch_offset += (
				input_controller.nfx_cam_y * invert_cam * _joy_cam_sens * _fps_cam_offset * delta
			)

		_fps_yaw_offset = clampf(
			_fps_yaw_offset, deg_to_rad(-FPS_YAW_LIMIT_DEG), deg_to_rad(FPS_YAW_LIMIT_DEG)
		)
		_fps_pitch_offset = clampf(
			_fps_pitch_offset, deg_to_rad(FPS_PITCH_MIN_DEG), deg_to_rad(FPS_PITCH_MAX_DEG)
		)
	elif _no_input_timer >= RESET_DELAY:
		var t: float = RESET_SPEED * delta
		_fps_yaw_offset = lerpf(_fps_yaw_offset, 0.0, t)
		_fps_pitch_offset = lerpf(_fps_pitch_offset, 0.0, t)


func _update_fps_camera():
	fps_cam.global_transform = fps_marker.global_transform
	fps_cam.rotate_object_local(Vector3.UP, _fps_yaw_offset)
	fps_cam.rotate_object_local(Vector3.RIGHT, -_fps_pitch_offset)


#endregion


#region public API
## HACK - called from player_entity
func deferred_init():
	if player_entity.is_local_client:
		DebugUtils.DebugMsg("is_local_client %s" % multiplayer.multiplayer_peer.get_unique_id())
		do_reset()
		input_controller.cam_switch_pressed.connect(_on_cam_switch_pressed)
		input_controller.reset_cam_pressed.connect(_on_reset_cam_pressed)
		player_entity.settings_manager.setting_updated.connect(_on_setting_updated)
		player_entity.settings_manager.all_settings_changed.connect(func(_s): _load_cam_settings())
		_load_cam_settings()
		_tps_base_fov = tps_cam.fov
		_fps_base_fov = fps_cam.fov
		player_entity.trick_controller.trick_ended.connect(_on_trick_ended_fx)
		_create_tint_overlay()
	else:
		DebugUtils.DebugMsg("disable_cameras %s" % multiplayer.multiplayer_peer.get_unique_id())
		disable_cameras()


func disable_cameras():
	tps_cam.current = false
	fps_cam.current = false


func switch_to_cam(cam_mode: CameraMode):
	current_cam_mode = cam_mode
	if _override_cam != null:
		_override_cam.current = true
		return
	var is_fps: bool = cam_mode == CameraMode.FPS
	fps_cam.current = is_fps
	tps_cam.current = !is_fps


## View through `cam` (e.g. a FreeRoamActivity's) until clear_override_cam().
func set_override_cam(cam: Camera3D):
	_override_cam = cam
	switch_to_cam(current_cam_mode)


func clear_override_cam():
	_override_cam = null
	switch_to_cam(current_cam_mode)


## Force-switch to TPS without persisting to settings — used for crash so the player can
## see their ragdoll regardless of their saved cam preference.
func force_tps():
	if !player_entity.is_local_client:
		return
	switch_to_cam(CameraMode.TPS)


## Called from player_entity.gd's do_respawn
func do_reset():
	if !player_entity.is_local_client:
		return
	_default_orbit_pitch = deg_to_rad(DEFAULT_ORBIT_PITCH)
	_on_reset_cam_pressed()
	switch_to_cam(_int_to_cam_mode(player_entity.settings_manager.current_settings["cam_mode"]))
	_tps_marker_offset = _get_tps_base_marker().position


#endregion


#region Juice FX
## Drives the high-speed FOV widen, the boost tint and the screen shake each frame.
## Runs after the camera transform is set so shake jitter doesn't accumulate.
func _update_juice_fx(delta: float):
	var cam: Camera3D = fps_cam if current_cam_mode == CameraMode.FPS else tps_cam
	var base_fov: float = _fps_base_fov if current_cam_mode == CameraMode.FPS else _tps_base_fov

	# Scale off speed as a fraction of this skin's max_speed so the effect is bike-relative.
	var speed_factor: float = clampf(
		remap(
			player_entity.movement_controller.speed_pct,
			FOV_SPEED_PCT_MIN,
			FOV_SPEED_PCT_MAX,
			0.0,
			1.0
		),
		0.0,
		1.0
	)
	# Boost rides on top of the speed effect: extra FOV punch + the blue wash in the shader.
	var boost_target: float = 1.0 if player_entity.boost_controller.is_boosting else 0.0
	_boost_blend = lerpf(_boost_blend, boost_target, 1.0 - exp(-BOOST_BLEND_SPEED * delta))

	cam.fov = base_fov + FOV_MAX_ADD * speed_factor + BOOST_FOV_ADD * _boost_blend
	_tint_mat.set_shader_parameter("boost", _boost_blend)
	# Hidden when it draws nothing, or every frame pays its full-screen draw anyway
	_tint_layer.visible = !is_zero_approx(_boost_blend)

	# Track the front-wheel drop speed (peak-held) so the wheelie-landing burst can scale by it.
	var pitch: float = player_entity.movement_controller.pitch_angle
	var instant_drop: float = maxf((_prev_pitch - pitch) / maxf(delta, 0.0001), 0.0)
	_pitch_drop_rate = maxf(instant_drop, _pitch_drop_rate - PITCH_DROP_DECAY * delta)
	_prev_pitch = pitch

	# Touching down from a jump bursts trauma by how fast we were falling. Peak-hold the airborne
	# downward speed, then convert it on the landing edge (velocity.y is zeroed once grounded).
	var on_floor: bool = player_entity.movement_controller.is_on_floor
	if not on_floor:
		_fall_speed = maxf(_fall_speed, -player_entity.velocity.y)
		_air_velocity = player_entity.velocity
	elif not _prev_on_floor:
		var land: float = clampf(
			remap(_fall_speed, JUMP_LAND_IMPACT_MIN, JUMP_LAND_IMPACT_MAX, 0.0, 1.0), 0.0, 1.0
		)
		_trauma = minf(_trauma + JUMP_LAND_TRAUMA * land, 1.0)
		# Speed into the surface too, so landing on an up-ramp thumps even while barely falling.
		var impact: float = maxf(_fall_speed, -_air_velocity.dot(player_entity.get_floor_normal()))
		var land_kick: float = clampf(
			remap(impact, JUMP_LAND_IMPACT_MIN, JUMP_LAND_IMPACT_MAX, 0.0, LAND_RUMBLE),
			0.0,
			LAND_RUMBLE
		)
		_rumble_kick = maxf(_rumble_kick, land_kick)
		_fall_speed = 0.0
	_prev_on_floor = on_floor

	# Aggressive accel/decel holds a trauma floor; the wheelie-landing burst decays on top of it.
	# Reversing is gentle by nature, so it never shakes.
	var spd: float = player_entity.movement_controller.speed
	var accel: float = absf(spd - _prev_speed) / maxf(delta, 0.0001)
	_prev_speed = spd
	_accel_smooth = lerpf(_accel_smooth, accel, clampf(delta * ACCEL_SMOOTH_RATE, 0.0, 1.0))
	if not player_entity.movement_controller.is_reversing and _accel_smooth > ACCEL_SHAKE_THRESHOLD:
		_trauma = maxf(
			_trauma,
			clampf(
				remap(_accel_smooth, ACCEL_SHAKE_THRESHOLD, ACCEL_SHAKE_MAX, 0.0, ACCEL_MAX_TRAUMA),
				0.0,
				ACCEL_MAX_TRAUMA
			)
		)

	# Hard cornering holds a trauma floor: the closer the lean gets to the max the bike can
	# hold at this speed, the more the tires strain — the tightest turn radius this speed allows.
	var mc := player_entity.movement_controller
	var grip_strain: float = mc.get_lean_usage()
	if not mc.is_reversing and grip_strain > GRIP_SHAKE_THRESHOLD:
		_trauma = maxf(
			_trauma,
			clampf(
				remap(grip_strain, GRIP_SHAKE_THRESHOLD, 1.0, 0.0, GRIP_MAX_TRAUMA),
				0.0,
				GRIP_MAX_TRAUMA
			)
		)

	# Brake danger holds a trauma floor: as grip_usage nears 1 the front tire is on the edge of
	# locking / washing out — the same near-the-limit feel as hard cornering. grip_usage is the
	# brake + power danger signal the HUD shows (CrashController._update_brake_grab).
	var brake_danger: float = player_entity.grip_usage
	if brake_danger > BRAKE_SHAKE_THRESHOLD and mc.speed > BRAKE_SHAKE_MIN_SPEED:
		_trauma = maxf(
			_trauma,
			clampf(
				remap(brake_danger, BRAKE_SHAKE_THRESHOLD, 1.0, 0.0, BRAKE_MAX_TRAUMA),
				0.0,
				BRAKE_MAX_TRAUMA
			)
		)

	# Heavy tier — the loudest feedback. Crash jolts once on the edge (the accel spike from the
	# sudden stop rides on top); a tank-slapper climbs toward the highside limit; a drift holds
	# a steady floor for its whole slide.
	var crashed: bool = player_entity.is_crashed
	if crashed and not _prev_crashed:
		_trauma = minf(_trauma + CRASH_TRAUMA, 1.0)
	_prev_crashed = crashed

	var wc := player_entity.wobble_controller
	if wc.is_wobbling:
		var wobble_severity: float = clampf(
			absf(wc.wobble_angle) / deg_to_rad(WobbleController.WOBBLE_CRASH_ANGLE_DEG), 0.0, 1.0
		)
		_trauma = maxf(_trauma, WOBBLE_MAX_TRAUMA * wobble_severity)

	if mc.is_drifting:
		_trauma = maxf(_trauma, DRIFT_TRAUMA)

	var shake: float = _trauma * _trauma
	if shake > 0.0:
		var amp: float = deg_to_rad(SHAKE_MAX_ANGLE_DEG) * shake
		cam.rotate_object_local(Vector3.RIGHT, randf_range(-amp, amp))
		cam.rotate_object_local(Vector3.UP, randf_range(-amp, amp))
		cam.rotate_object_local(Vector3.FORWARD, randf_range(-amp, amp) * 0.5)

	# Rumble at the same level the screen shakes — add_vibration stops itself when shake hits 0.
	var rumble: float = shake * SHAKE_VIBRATION_SCALE
	if crashed:
		rumble = maxf(rumble, CRASH_RUMBLE)
	var engine_rumble: float = 0.0
	if not crashed and not mc.is_reversing:
		engine_rumble = ENGINE_RUMBLE * mc.speed_pct * input_controller.nfx_throttle
	_update_rumble_kicks()
	rumble = maxf(rumble, _rumble_kick)
	if mc.is_grinding:
		rumble = maxf(rumble, GRIND_RUMBLE)
	input_controller.add_vibration(maxf(rumble, engine_rumble), rumble)
	_rumble_kick = maxf(_rumble_kick - RUMBLE_KICK_DECAY * delta, 0.0)

	_trauma = maxf(_trauma - TRAUMA_DECAY * delta, 0.0)


## Kick the rumble on a gear change, clutch-up, rail lock-on or wheelie set-down.
func _update_rumble_kicks():
	var gc := player_entity.gearing_controller
	# The shift cut only rises on a real shift; current_gear also changes on respawn.
	if gc.shift_cut_timer > _prev_shift_cut:
		_rumble_kick = maxf(_rumble_kick, SHIFT_RUMBLE)
	_prev_shift_cut = gc.shift_cut_timer

	var mc := player_entity.movement_controller
	var dumping: bool = mc.is_clutch_dumping()
	if dumping and not _prev_clutch_dumping:
		var strength: float = gc.get_rpm_ratio() * input_controller.nfx_throttle
		_rumble_kick = maxf(_rumble_kick, CLUTCH_UP_RUMBLE * strength)
	_prev_clutch_dumping = dumping

	if mc.is_grinding and not _prev_grinding:
		_rumble_kick = maxf(_rumble_kick, GRIND_LAND_RUMBLE)
	_prev_grinding = mc.is_grinding

	# Keyed off pitch, not trick_ended: that fires late, and on mid-wheelie trick swaps.
	if player_entity.is_crashed or not mc.is_on_floor:
		_front_wheel_up = false
	elif mc.pitch_angle > deg_to_rad(TrickController.WHEELIE_PITCH_THRESHOLD_DEG):
		_front_wheel_up = true
	elif _front_wheel_up and mc.pitch_angle <= deg_to_rad(TrickController.WHEELIE_EXIT_PITCH_DEG):
		_front_wheel_up = false
		var kick: float = remap(
			rad_to_deg(_pitch_drop_rate),
			WHEELIE_LAND_DROP_MIN_DEG,
			WHEELIE_LAND_DROP_MAX_DEG,
			WHEELIE_LAND_RUMBLE,
			LAND_RUMBLE
		)
		_rumble_kick = maxf(_rumble_kick, clampf(kick, WHEELIE_LAND_RUMBLE, LAND_RUMBLE))


## Full-screen boost tint overlay, created locally so remote players don't pay for it.
## CanvasLayer -1 keeps it above the 3D world but below the HUD (canvas layer 0).
func _create_tint_overlay():
	_tint_mat = ShaderMaterial.new()
	_tint_mat.shader = BOOST_TINT_SHADER
	_tint_mat.set_shader_parameter("boost", 0.0)

	var rect := ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = _tint_mat
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_tint_layer = CanvasLayer.new()
	_tint_layer.layer = -1
	_tint_layer.add_child(rect)
	add_child(_tint_layer)


func _on_trick_ended_fx(trick_type: TrickController.Trick):
	if (
		trick_type in [TrickController.Trick.WHEELIE_SITTING, TrickController.Trick.WHEELIE_MOD]
		and player_entity.movement_controller.is_on_floor
	):
		# Stronger burst the faster the front wheel slammed back down.
		var landing: float = clampf(
			remap(
				_pitch_drop_rate,
				deg_to_rad(WHEELIE_LAND_DROP_MIN_DEG),
				deg_to_rad(WHEELIE_LAND_DROP_MAX_DEG),
				0.0,
				1.0
			),
			0.0,
			1.0
		)
		_trauma = minf(_trauma + WHEELIE_LAND_TRAUMA * landing, 1.0)


## Local rider only. Called by SpawnManager.near_miss_player.
func on_near_miss():
	_trauma = minf(_trauma + NEAR_MISS_TRAUMA, 1.0)


#endregion


## Cycles near → far → FPS.
func _on_cam_switch_pressed():
	var next := {CameraMode.TPS: CameraMode.TPS_FAR, CameraMode.TPS_FAR: CameraMode.FPS}
	var new_cam_mode: int = next.get(current_cam_mode, CameraMode.TPS)
	player_entity.settings_manager.update_setting("cam_mode", new_cam_mode, true, true)


func _on_reset_cam_pressed():
	_orbit_yaw = 0.0
	_orbit_pitch = _default_orbit_pitch
	_no_input_timer = 0.0
	_fps_yaw_offset = 0.0
	_fps_pitch_offset = 0.0


func _load_cam_settings():
	var settings := player_entity.settings_manager.current_settings
	_mouse_cam_sens = settings["mouse_cam_sens"] * MOUSE_SENS_SCALE
	_joy_cam_sens = settings["joy_cam_sens"] * JOY_SENS_SCALE
	invert_cam = settings["invert_cam"]

	current_cam_mode = _int_to_cam_mode(settings["cam_mode"])
	switch_to_cam(current_cam_mode)


func _int_to_cam_mode(inp: int) -> CameraMode:
	match inp:
		0:
			return CameraMode.TPS
		1:
			return CameraMode.FPS
		2:
			return CameraMode.TPS_FAR
	return CameraMode.NONE


func _on_setting_updated(key: String, _value: Variant):
	if key in ["mouse_cam_sens", "joy_cam_sens", "invert_cam"]:
		_load_cam_settings()


func _get_configuration_warnings() -> PackedStringArray:
	var issues = []

	if fps_cam == null:
		issues.append("fps_cam must not be empty")
	if tps_cam == null:
		issues.append("tps_cam must not be empty")
	if fps_marker == null:
		issues.append("fps_marker must not be empty")
	if tps_marker == null:
		issues.append("tps_marker must not be empty")
	if tps_far_marker == null:
		issues.append("tps_far_marker must not be empty")
	if tps_trick_marker == null:
		issues.append("tps_trick_marker must not be empty")
	if player_entity == null:
		issues.append("player_entity must not be empty")
	if input_controller == null:
		issues.append("input_controller must not be empty")

	return issues

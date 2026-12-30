@tool
class_name InputController extends Node3D

# Local oneshot signals
signal cam_switch_pressed
signal reset_cam_pressed

@export var player_entity: PlayerEntity
const VIBRATION_DURATION: float = 0.15

## Automatic transmission thresholds (RPM ratio, 0-1). Upshift sits just under the rev
## limiter's 0.98 cut so the auto box shifts instead of bouncing off it.
const AUTO_UPSHIFT_RPM_RATIO: float = 0.95
const AUTO_DOWNSHIFT_RPM_RATIO: float = 0.75
## Minimum seconds between automatic shifts — stops a shift from being re-evaluated before
## the RPM has settled into the new gear.
const AUTO_SHIFT_COOLDOWN: float = 0.4
## Seconds RPM must stay under the downshift ratio first, so post-upshift dips don't count.
## Skipped while braking so hard stops downshift immediately.
const AUTO_DOWNSHIFT_DELAY: float = 1.0
## Highest RPM ratio a downshift may land at, leaving headroom before the next upshift.
const AUTO_DOWNSHIFT_MAX_LANDING: float = 0.75
## Mouse travel (px) for full trick-stick deflection while trick is held.
const MOUSE_TRICK_STICK_PX: float = 60.0

var is_gamepad := false
var input_disabled := false

#region Netfox sync'd Input vars
var nfx_throttle: float = 0.0
var nfx_front_brake: float = 0.0
var nfx_rear_brake: float = 0.0
var nfx_steer: float = 0.0
var nfx_lean: float = 0.0 # TODO: check inverted

var nfx_trick_held: bool = false
var nfx_clutch_held: bool = false
var nfx_boost_held: bool = false
## Cosmetic, but synced so every peer hears the honk.
var nfx_horn_held: bool = false
var nfx_cam_x: float = 0.0
var nfx_cam_y: float = 0.0 # TODO: check inverted

## Requested gear, absolute-valued (NOT edge-triggered). Netfox reuses the latest input
## snapshot on server ticks where fresh client input hasn't arrived yet, and drops
## superseded snapshots — one-tick "pressed" flags get double-applied or lost entirely,
## desyncing the server's current_gear from the client's. An absolute target is idempotent
## under both. GearingController applies it in its rollback tick.
var nfx_target_gear: int = 1
#endregion

## Set on respawn; consumed by the next _gather() (outside the rollback loop, so the
## reset actually lands in recorded input history instead of being overwritten by it).
var _pending_gear_reset: bool = false
var _is_vibrating: bool = false
var _auto_shift_cooldown: float = 0.0
var _auto_downshift_hold: float = 0.0
var _input_state_manager: InputStateManager
## Mouse as a virtual right stick: accumulates while trick is held, recenters on release.
var _mouse_trick_stick := Vector2.ZERO


func _ready():
	if Engine.is_editor_hint():
		return
	NetworkTime.before_tick_loop.connect(_gather)
	player_entity.respawned.connect(_on_respawned)
	_input_state_manager = get_tree().get_first_node_in_group(
		UtilsConstants.GROUPS["InputStateManager"]
	)


## Netfox's input hook
## Update input vars (nfx_)
func _gather():
	if Engine.is_editor_hint() or multiplayer.multiplayer_peer == null:
		return
	if !is_multiplayer_authority():
		return
	if input_disabled:
		return

	if _pending_gear_reset:
		nfx_target_gear = 1
		_pending_gear_reset = false

	# Zeroed, not skipped: skipping would hold whatever was pressed when the menu opened
	if _is_ui_open() or is_typing():
		nfx_throttle = 0.0
		nfx_front_brake = 0.0
		nfx_rear_brake = 0.0
		nfx_steer = 0.0
		nfx_lean = 0.0
		nfx_trick_held = false
		nfx_clutch_held = false
		nfx_boost_held = false
		nfx_horn_held = false
		nfx_cam_x = 0.0
		nfx_cam_y = 0.0
		return

	nfx_throttle = Input.get_action_strength("throttle_pct")
	nfx_front_brake = Input.get_action_strength("brake_front_pct")
	nfx_rear_brake = Input.get_action_strength("brake_rear")
	nfx_steer = Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	nfx_lean = Input.get_action_strength("lean_forward") - Input.get_action_strength("lean_back")
	# On a pad, the full map pans with the sticks and zooms with the triggers.
	if (
		is_gamepad
		and _input_state_manager.current_input_state == InputStateManager.InputState.IN_MAP
	):
		nfx_throttle = 0.0
		nfx_front_brake = 0.0
		nfx_steer = 0.0
		nfx_lean = 0.0
	# Boost drives you forward even off the gas — force full throttle while boosting.
	if player_entity.boost_controller.is_boosting:
		nfx_throttle = 1.0
	nfx_trick_held = Input.is_action_pressed("trick")
	nfx_clutch_held = Input.is_action_pressed("clutch")
	nfx_boost_held = Input.is_action_pressed("boost")
	nfx_horn_held = Input.is_action_pressed("horn")
	nfx_cam_x = clampf(
		Input.get_action_strength("cam_right") - Input.get_action_strength("cam_left")
		+ _mouse_trick_stick.x,
		-1.0,
		1.0
	)
	nfx_cam_y = clampf(
		Input.get_action_strength("cam_up") - Input.get_action_strength("cam_down")
		+ _mouse_trick_stick.y,
		-1.0,
		1.0
	)
	# The stick is picking a loadout, not steering the camera or tricks.
	if _input_state_manager.is_loadout_bar_open():
		nfx_cam_x = 0.0
		nfx_cam_y = 0.0


## Reset requested gear on respawn — respawned fires from do_respawn (rollback), so defer
## the write to _gather() where it gets recorded into netfox input history.
func _on_respawned():
	if !is_multiplayer_authority():
		return
	_pending_gear_reset = true
	_auto_shift_cooldown = 0.0
	_auto_downshift_hold = 0.0


## Local input
func _process(delta):
	if Engine.is_editor_hint() or multiplayer.multiplayer_peer == null:
		return
	if !is_multiplayer_authority():
		return
	if is_typing():
		return

	var in_menu := _is_ui_open()
	if !in_menu and Input.is_action_just_pressed("switch_cam"):
		cam_switch_pressed.emit()
	if !in_menu and Input.is_action_just_pressed("reset_cam"):
		reset_cam_pressed.emit()

	if !in_menu and Input.is_action_just_pressed("gear_up"):
		nfx_target_gear += 1
	if !in_menu and Input.is_action_just_pressed("gear_down"):
		nfx_target_gear -= 1

	# Boosting always drives the auto box, whatever the setting says — a boost spent bouncing
	# off the rev limiter in the wrong gear is a wasted boost.
	if (
		player_entity.boost_controller.is_boosting
		or player_entity.settings_manager.current_settings["auto_transmission"]
	):
		_auto_shift(delta)

	nfx_target_gear = clampi(nfx_target_gear, 1, player_entity.bike_definition.num_gears)


## Automatic transmission: shift up at redline, down just under where an upshift lands.
##
## Lives here rather than in GearingController because nfx_target_gear is a netfox INPUT
## property owned by the local client — the server must never write it. Driving the same
## absolute-valued var the manual shift keys use means the auto box inherits the whole
## existing sync path for free, including its immunity to stale-input reuse.
func _auto_shift(delta: float):
	# Clutch in = free-revving; RPM tracks throttle, not road speed. Shifting here walks the
	# box up through gears while the bike sits still — let the rev limiter handle the blip.
	if nfx_clutch_held:
		return

	var rpm_ratio := player_entity.gearing_controller.get_rpm_ratio()
	if rpm_ratio <= AUTO_DOWNSHIFT_RPM_RATIO:
		_auto_downshift_hold += delta
	else:
		_auto_downshift_hold = 0.0

	_auto_shift_cooldown = maxf(_auto_shift_cooldown - delta, 0.0)
	var cooled := _auto_shift_cooldown <= 0.0

	var num_gears := player_entity.bike_definition.num_gears
	var braking := nfx_front_brake > 0.0 or nfx_rear_brake > 0.0
	# Braking skips both waits; the landing cap below is what stops it hunting
	var downshift_due := braking or (cooled and _auto_downshift_hold >= AUTO_DOWNSHIFT_DELAY)

	# Compared against nfx_target_gear, not GearingController.current_gear: current_gear
	# only catches up on the next rollback tick, so using it would re-request a shift that
	# is already in flight.
	if cooled and rpm_ratio >= AUTO_UPSHIFT_RPM_RATIO and nfx_target_gear < num_gears:
		nfx_target_gear += 1
		_auto_shift_cooldown = AUTO_SHIFT_COOLDOWN
	elif rpm_ratio <= AUTO_DOWNSHIFT_RPM_RATIO and downshift_due and nfx_target_gear > 1:
		# Drop straight to the gear road speed calls for (one gear per cooldown lags hard
		# stops), but never into one that would land above AUTO_DOWNSHIFT_MAX_LANDING.
		var gearing := player_entity.gearing_controller
		var speed := player_entity.velocity.length()
		while nfx_target_gear > 1:
			var rpm_here := speed / gearing.get_gear_max_speed(nfx_target_gear)
			var rpm_below := speed / gearing.get_gear_max_speed(nfx_target_gear - 1)
			if rpm_here > AUTO_DOWNSHIFT_RPM_RATIO or rpm_below > AUTO_DOWNSHIFT_MAX_LANDING:
				break
			nfx_target_gear -= 1
		_auto_downshift_hold = 0.0
		_auto_shift_cooldown = AUTO_SHIFT_COOLDOWN


## A menu or the event picker owns input.
func _is_ui_open() -> bool:
	return (
		_input_state_manager.is_menu_open()
		or _input_state_manager.current_input_state == InputStateManager.InputState.IN_EVENT_PICKER
	)


## True when the console is open or a text field has keyboard focus (e.g. username/code entry) —
## game input polls global Input and bypasses GUI focus, so block it while typing.
func is_typing() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return Console.is_visible() or focused is LineEdit or focused is TextEdit


#region KBM/Gamepad switching
func _unhandled_input(event: InputEvent):
	if !player_entity.is_local_client:
		return
	_detect_gamepad_or_kbm(event)


func _input(event: InputEvent):
	if Engine.is_editor_hint() or !player_entity.is_local_client:
		return
	if event.is_action_released("trick"):
		_mouse_trick_stick = Vector2.ZERO
	elif event is InputEventMouseMotion and Input.is_action_pressed("trick"):
		var rel := Vector2(event.relative.x, -event.relative.y) / MOUSE_TRICK_STICK_PX
		_mouse_trick_stick = (_mouse_trick_stick + rel).limit_length(1.0)


func _detect_gamepad_or_kbm(event: InputEvent):
	if event is InputEventKey or event is InputEventMouse:
		is_gamepad = false
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		is_gamepad = true


#endregion


#region controller vibration
## Add vibration intensity. Call this each frame vibration is needed.
func add_vibration(weak: float, strong: float):
	if weak > 0.01 or strong > 0.01:
		_is_vibrating = true
		Input.start_joy_vibration(
			0, clamp(weak, 0.0, 1.0), clamp(strong, 0.0, 1.0), VIBRATION_DURATION
		)
	elif _is_vibrating:
		# Only our own rumble: stopping every idle frame would cut off the menu rumble.
		stop_vibration()


func stop_vibration():
	_is_vibrating = false
	Input.stop_joy_vibration(0)


#endregion


func _get_configuration_warnings() -> PackedStringArray:
	var issues = []

	if player_entity == null:
		issues.append("player_entity must not be empty")

	return issues

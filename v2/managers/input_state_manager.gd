@tool
## Manages InputState (in menu or in game) + sends input signals
class_name InputStateManager extends BaseManager

signal input_state_changed(new_state: InputState)
signal pause_requested
signal unpause_requested
## A tap (release before the hold threshold) fired a quick in-place respawn. Lets the HUD flash
## its "Respawning..." text even for a tap too brief to observe via the hold timer.
signal respawn_quick_fired
## The loadout bar's highlighted slot moved, or -1 when the bar closed.
signal loadout_pick_changed(index: int)
## Last input flipped between gamepad and keyboard/mouse. For UI with no player to ask.
signal device_changed(is_gamepad: bool)
## ui_accept while riding. Opens the event picker inside an event circle.
signal accept_pressed

enum InputState {
	IN_MENU,
	IN_GAME,
	IN_GAME_PAUSED,
	IN_MAP,
	DISABLED,
	## Cursor-driven 3D minigame (fuel-up) — cursor shown, riding input ignored.
	IN_MINIGAME,
	## A TourManager overlay is open; it handles its own input.
	IN_TOUR,
	## The event picker is open over a frozen rider; GamemodeEventHUDState handles its own input.
	IN_EVENT_PICKER,
}

@export var menu_manager: MenuManager
@export var save_manager: SaveManager
@export var spawn_manager: SpawnManager
@export var item_manager: ItemManager
@export var hud_manager: HUDManager
## Read for current_event: events only allow same-bike loadout swaps.
@export var gamemode_manager: GamemodeManager

# @export var debug_mobile := true
@export var debug_mobile := false

## Hold the respawn action at least this long for a full respawn; a shorter tap is an
## in-place quick respawn.
const RESPAWN_HOLD_THRESHOLD: float = 0.5
## Menu rumble strength and length (seconds) for moving the selection vs pressing a button.
const MENU_SELECT_RUMBLE: float = 0.5
const MENU_SELECT_RUMBLE_SECS: float = 0.1
const MENU_PRESS_RUMBLE: float = 0.8
const MENU_PRESS_RUMBLE_SECS: float = 0.12

var current_input_state = InputState.IN_MENU:
	set(val):
		current_input_state = val
		showhide_mouse_cursor()
		input_state_changed.emit(val)

var is_mobile := false
## Same split as InputController._detect_gamepad_or_kbm, which only runs while riding.
var is_gamepad: bool = false

## Respawn tap/hold tracking for the local player. Full respawn fires once the hold crosses
## the threshold; a release before then is a tap → quick in-place respawn.
var _respawn_hold_time: float = 0.0
## This press already did its action (full respawn or set point), so its release is no tap.
var _respawn_press_spent: bool = false
## Last tap's release; a press within TrickController.DOUBLE_TAP_WINDOW of it sets the respawn point.
var _respawn_tapped_msec: int = -1
## Last trick-button release; a press within TrickController.DOUBLE_TAP_WINDOW of it uses the held item.
var _trick_released_msec: int = -1
## Last horn release; a honk within the same window discards the held item.
var _horn_released_msec: int = -1
## Loadout bar's highlighted slot while the loadouts action is held, else -1.
var _loadout_pick: int = -1


func _ready():
	add_to_group(UtilsConstants.GROUPS["InputStateManager"], true)
	if !Engine.is_editor_hint():
		# Device detection keeps tour icons live while a tutorial tour pauses the game (IN_TOUR is inert).
		process_mode = Node.PROCESS_MODE_ALWAYS
		get_viewport().gui_focus_changed.connect(_on_gui_focus_changed)
		Console.add_command(
			"dbg_gamepad_prompts", _toggle_gamepad_prompts, [], 0, "Toggle gamepad glyphs on keyboard/mouse"
		)

	if (
		(OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"))
		or debug_mobile
	):
		is_mobile = true


func _input(event: InputEvent):
	var gamepad := is_gamepad
	if event is InputEventKey or event is InputEventMouse:
		gamepad = false
	elif ControlBindings.is_gamepad(event):
		gamepad = true
	gamepad = gamepad or DebugUtils.gamepad_prompts
	if gamepad != is_gamepad:
		is_gamepad = gamepad
		device_changed.emit(gamepad)
	_rumble_menu_press(event)
	# Web browsers require mouse capture to happen inside an input event callback
	if event is InputEventMouseButton and event.pressed:
		showhide_mouse_cursor()


#region menu rumble
func _can_rumble_menu() -> bool:
	return is_gamepad and current_input_state not in [InputState.IN_GAME, InputState.DISABLED]


func _rumble_menu_press(event: InputEvent):
	if not _can_rumble_menu():
		return
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel"):
		Input.start_joy_vibration(0, MENU_PRESS_RUMBLE, MENU_PRESS_RUMBLE, MENU_PRESS_RUMBLE_SECS)
	elif _tab_dir(event) != 0:
		_rumble_menu_select()


func _rumble_menu_select():
	Input.start_joy_vibration(0, MENU_SELECT_RUMBLE, 0.0, MENU_SELECT_RUMBLE_SECS)


func _on_gui_focus_changed(_control: Control):
	# Menus also grab focus as they open, which would cut the stronger press rumble short.
	var navigating := ["ui_up", "ui_down", "ui_left", "ui_right"].any(
		func(action: String) -> bool: return Input.is_action_pressed(action)
	)
	if navigating and _can_rumble_menu():
		_rumble_menu_select()


#endregion


## Respawn tap vs hold vs double tap. Polled here rather than in _unhandled_input because the hold
## needs per-frame timing: crossing the threshold fires a full respawn immediately, and releasing
## before it fires a quick in-place respawn. A second tap saves that spot as the respawn point.
func _process(delta: float):
	if current_input_state != InputState.IN_GAME or Console.is_visible():
		_respawn_hold_time = 0.0
		_respawn_press_spent = false
		_close_loadout_bar()
		return
	_poll_loadout_bar()
	if (
		Input.is_action_just_pressed("respawn")
		and Time.get_ticks_msec() - _respawn_tapped_msec <= TrickController.DOUBLE_TAP_WINDOW * 1000.0
	):
		_respawn_press_spent = true
		spawn_manager.request_set_respawn_point.rpc_id(1)
	if Input.is_action_pressed("respawn") and not _respawn_press_spent:
		_respawn_hold_time += delta
		if _respawn_hold_time >= RESPAWN_HOLD_THRESHOLD:
			_respawn_press_spent = true
			spawn_manager.request_respawn.rpc_id(1)
	if Input.is_action_just_released("respawn"):
		if not _respawn_press_spent:
			spawn_manager.request_respawn_in_place.rpc_id(1)
			respawn_quick_fired.emit()
			_respawn_tapped_msec = Time.get_ticks_msec()
		_respawn_hold_time = 0.0
		_respawn_press_spent = false


## Seconds the respawn action has been held (0 when not held). Polled by RidingHUDState to
## drive the hold-progress bar toward RESPAWN_HOLD_THRESHOLD.
func get_respawn_hold_time() -> float:
	return _respawn_hold_time


## Hold loadouts to open the bar, cam up/down (or scroll wheel, in _unhandled_input) to pick, release to swap.
func _poll_loadout_bar():
	if Input.is_action_just_pressed("loadouts"):
		_loadout_pick = save_manager.get_player_definition().active_loadout_index
		loadout_pick_changed.emit(_loadout_pick)
		showhide_mouse_cursor()
	if _loadout_pick < 0:
		return
	if Input.is_action_just_released("loadouts"):
		_switch_loadout(_loadout_pick)
		_close_loadout_bar()
		return
	_step_loadout_pick(int(Input.is_action_just_pressed("cam_down")) - int(Input.is_action_just_pressed("cam_up")))


## Move the bar's highlight by step (-1 up, 1 down), stopping at the ends.
func _step_loadout_pick(step: int):
	var last := save_manager.get_player_definition().loadouts.size() - 1
	if step != 0 and clampi(_loadout_pick + step, 0, last) != _loadout_pick:
		_loadout_pick += step
		loadout_pick_changed.emit(_loadout_pick)


## A clicked slot (LoadoutBar.slot_clicked); release still swaps.
func pick_loadout(idx: int):
	_step_loadout_pick(idx - _loadout_pick)


func _close_loadout_bar():
	if _loadout_pick >= 0:
		_loadout_pick = -1
		loadout_pick_changed.emit(-1)
		showhide_mouse_cursor()


## The loadout bar owns the camera stick while it's open.
func is_loadout_bar_open() -> bool:
	return _loadout_pick >= 0


## Events only swap skins: the loadout must share the base bike you're riding.
func can_swap_loadout(idx: int) -> bool:
	if gamemode_manager.current_event == null:
		return true
	var bike := save_manager.get_player_definition().loadouts[idx].bike
	return bike.get_base_path() == hud_manager.local_player.bike_definition.get_base_path()


#region InputState (in game vs in menu)
func _unhandled_input(event: InputEvent):
	# Gamepad and mouse presses get past the console's focused LineEdit.
	if Console.is_visible():
		return
	match current_input_state:
		InputState.DISABLED, InputState.IN_TOUR, InputState.IN_EVENT_PICKER:
			return
		InputStateManager.InputState.IN_GAME:
			if is_loadout_bar_open() and event is InputEventMouseButton:
				if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
					_step_loadout_pick(-1)
				elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					_step_loadout_pick(1)
				# The cursor is out for the bar and profile card; a stray click isn't an item use.
				return
			if event.is_action_pressed("pause"):
				pause_requested.emit()
			elif event.is_action_pressed("open_map"):
				# Live overlay, coordinates no other manager — so unlike pause this state owns
				# its own toggle. The HUD expands the minimap off the input_state_changed signal.
				current_input_state = InputState.IN_MAP
			elif event.is_action_released("trick"):
				_trick_released_msec = Time.get_ticks_msec()
			elif event.is_action_pressed("trick"):
				_try_use_item()
			elif event.is_action_pressed("use_item"):
				item_manager.request_use_item.rpc_id(1)
			elif event.is_action_released("horn"):
				_horn_released_msec = Time.get_ticks_msec()
			elif event.is_action_pressed("horn"):
				_try_drop_item()
			elif event.is_action_pressed("ui_accept"):
				accept_pressed.emit()
		InputStateManager.InputState.IN_GAME_PAUSED:
			var menu_state := menu_manager.state_machine.current_state as MenuState
			if event.is_action_pressed("pause"):
				unpause_requested.emit()
			# Results/event HUDs share this state with no menu up — don't drive the stale menu.
			elif menu_state.ui.visible:
				if event.is_action_pressed("ui_cancel"):
					menu_state.on_cancel_key_pressed()
				elif _tab_dir(event) != 0:
					menu_state.on_tab_key_pressed(_tab_dir(event))
		InputStateManager.InputState.IN_MAP:
			if event.is_action_pressed("open_map") or event.is_action_pressed("ui_cancel"):
				current_input_state = InputState.IN_GAME
		InputStateManager.InputState.IN_MINIGAME:
			var hud_state := hud_manager.state_machine.current_state as HUDState
			# Esc is both; pause wins so keyboard can always reach Cancel Event.
			if event.is_action_pressed("pause"):
				pause_requested.emit()
			elif event.is_action_pressed("ui_cancel"):
				hud_state.on_cancel_key_pressed()
			elif _tab_dir(event) != 0:
				hud_state.on_tab_key_pressed(_tab_dir(event))
		InputStateManager.InputState.IN_MENU:
			var current_state = menu_manager.state_machine.current_state as MenuState
			if event.is_action_pressed("ui_cancel"):
				if current_state:
					current_state.on_cancel_key_pressed()
			elif _tab_dir(event) != 0:
				if current_state:
					current_state.on_tab_key_pressed(_tab_dir(event))


## -1 / 1 for ui_tab_prev / ui_tab_next presses, else 0.
func _tab_dir(event: InputEvent) -> int:
	if event.is_action_pressed("ui_tab_prev"):
		return -1
	if event.is_action_pressed("ui_tab_next"):
		return 1
	return 0


## Double-tap the trick button to use the held item — timed like the trick stick's double tap.
func _try_use_item():
	if Time.get_ticks_msec() - _trick_released_msec <= TrickController.DOUBLE_TAP_WINDOW * 1000.0:
		item_manager.request_use_item.rpc_id(1)


## Double-tap the horn to discard the held item.
func _try_drop_item():
	if Time.get_ticks_msec() - _horn_released_msec <= TrickController.DOUBLE_TAP_WINDOW * 1000.0:
		item_manager.request_drop_item.rpc_id(1)


## Make loadout idx active. Reuses the customize menu's active-loadout path, which syncs the
## swap to every peer via SpawnManager.update_skins.
func _switch_loadout(idx: int):
	var player_def := save_manager.get_player_definition()
	# Already active, or locked by the event — nothing to do.
	if idx == player_def.active_loadout_index or !can_swap_loadout(idx):
		return
	player_def.active_loadout_index = idx
	save_manager.update_save("player_definition", player_def, true, true)


## Pause or a menu opened from it is on screen. Event prompts and results are HUD, not menus.
func is_menu_open() -> bool:
	var menu := menu_manager.state_machine.current_state as MenuState
	return menu != null and menu.ui.visible


## Shows or hides mouse cursor depending on current_input_state
func showhide_mouse_cursor():
	match current_input_state:
		InputStateManager.InputState.IN_MENU, InputStateManager.InputState.IN_GAME_PAUSED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		InputState.IN_MAP, InputState.IN_MINIGAME, InputState.IN_TOUR, InputState.IN_EVENT_PICKER:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		InputStateManager.InputState.IN_GAME, InputStateManager.InputState.DISABLED:
			if is_loadout_bar_open():
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			elif !is_mobile:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

#endregion


func _toggle_gamepad_prompts() -> void:
	DebugUtils.gamepad_prompts = !DebugUtils.gamepad_prompts
	is_gamepad = DebugUtils.gamepad_prompts
	device_changed.emit(is_gamepad)
	Console.print_line("dbg_gamepad_prompts: %s" % DebugUtils.gamepad_prompts)

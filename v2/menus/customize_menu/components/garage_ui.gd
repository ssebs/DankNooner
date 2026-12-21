## GTA-style garage list: an All tab (profile defaults), a tab per loadout and a `+` tab, each with a page stack.
## Focusing (or hovering) a row previews it; accepting applies or buys it. Edits and purchases
## mutate the in-memory PlayerDefinition and commit() saves them in one push. Hosts
## (CustomizeMenuState, GarageHUDState) wire preview_changed and pose_requested to a GarageSet and
## route back/tab input to go_back()/cycle_tab(). The first open plays the Customize tour.
class_name GarageUI extends Control

## is_character: a character page, so the rider previews off the bike.
signal preview_changed(bike_def: BikeSkinDefinition, char_def: CharacterSkinDefinition, is_character: bool)
signal pose_requested
## Back was pressed on a tab's root page.
signal exit_requested

enum Page { ROOT, BIKE, BIKE_COLORS, BIKE_MODS, MOD_TEXTURES, MOD_ATTACHMENTS, CHARACTER, CHARACTER_COLORS, HORN }

const GARAGE_ROW := preload("res://menus/customize_menu/components/garage_row.tscn")
const UNREAD_DOT := preload("res://utils/components/unread_dot.tscn")
const BIKE_SKINS_DIR := "res://resources/bikes/skins/"
const CHARACTER_SKINS_DIR := PlayerDefinition.CHARACTER_SKINS_DIR
## Smaller than the shared theme's default, so the list stays out of the way of the preview.
const FONT_SIZE: int = 16
## The list scrolls past this, otherwise the panel fits its rows.
const MAX_LIST_HEIGHT: float = 480
## Longer loadout names ellipsize; the tab strip scrolls.
const TAB_MAX_WIDTH: float = 200
## Between the list panel and a locked mod's challenge card.
const REWARD_GAP: float = 12

## Clickable only in CustomizeMenuState (see its scene).
@onready var save_card: ProfileCard = %SaveCard
@onready var _panel: PanelContainer = %Panel
@onready var _profile_tab: Button = %ProfileTab
@onready var _tab_scroll: ScrollContainer = %TabScroll
@onready var _tabs: HBoxContainer = %Tabs
@onready var _add_tab_btn: Button = %AddTabBtn
@onready var _prev_tab_prompt: InputPrompt = %PrevTabPrompt
@onready var _next_tab_prompt: InputPrompt = %NextTabPrompt
@onready var _money: MoneyLabel = save_card.money_label
@onready var _title: Label = %Title
@onready var _count: Label = %Count
@onready var _back_btn: Button = %BackBtn
@onready var _set_active_btn: Button = %SetActiveBtn
@onready var _active_label: Label = %ActiveLabel
@onready var _delete_btn: Button = %DeleteBtn
@onready var _leave_btn: Button = %LeaveBtn
@onready var _pose_btn: Button = %PoseBtn
@onready var _scroll: ScrollContainer = %Scroll
@onready var _rows: VBoxContainer = %Rows
@onready var _color_panel: Control = %ColorPanel
@onready var _picker: ColorPicker = %Picker
@onready var _confirm_box: Control = %ConfirmBox
@onready var _confirm_label: Label = %ConfirmLabel
@onready var _confirm_yes_btn: Button = %ConfirmYesBtn
@onready var _confirm_no_btn: Button = %ConfirmNoBtn
@onready var _reward_box: Control = %RewardBox
@onready var _tour: Tour = %CustomizeTour
@onready var _profile_step: TourStep = %ProfileStep
@onready var _loadouts_step: TourStep = %LoadoutsStep
@onready var _add_step: TourStep = %AddStep
@onready var _recolor_step: TourStep = %RecolorStep
@onready var _set_active_step: TourStep = %SetActiveStep

var _save_manager: SaveManager
var _audio_manager: AudioManager
var _input_state_manager: InputStateManager
var _tour_manager: TourManager
var _player_def: PlayerDefinition
## skin_name -> res path
var _bikes: Dictionary = {}
var _characters: Dictionary = {}
var _horns: Dictionary = {}
## The horn a focused row is previewing, cut when the page changes.
var _horn_preview: SoundEvent
## 0 = Profile, n = loadouts[n - 1].
var _tab: int = 0
var _pages: Array[Page] = []
## The unique-slot colors a *_COLORS page edits; _color_slot is the one in the picker.
var _colors: Array[Color] = []
## The slot behind each _colors entry; glow slots get the picker's intensity slider.
var _color_slots: Array[SkinSlot] = []
var _color_slot: int = -1
## The bike or character def the open picker writes to.
var _color_target: Resource
## Runs on the confirm box's Yes.
var _on_confirm: Callable
## Row focused when the confirm box opened.
var _confirm_return_index: int = -1


func _ready():
	theme = theme.duplicate()
	theme.default_font_size = FONT_SIZE
	_profile_tab.pressed.connect(_switch_tab.bind(0))
	_add_tab_btn.pressed.connect(_add_loadout)
	# TabButton's focus style is empty; the pad reaches + by focus (cycle_tab), so it must show.
	_add_tab_btn.add_theme_stylebox_override("focus", _add_tab_btn.get_theme_stylebox("pressed"))
	_add_tab_btn.add_theme_color_override("font_focus_color", UtilsConstants.UI_BLUE)
	_back_btn.pressed.connect(go_back)
	_set_active_btn.pressed.connect(func(): _set_active(_tab))
	_delete_btn.pressed.connect(_on_delete_pressed)
	_leave_btn.pressed.connect(exit_requested.emit)
	_pose_btn.pressed.connect(pose_requested.emit)
	for color in UtilsConstants.SKIN_COLOR_PRESETS:
		if color not in _picker.get_presets():
			_picker.add_preset(color)
	_picker.color_changed.connect(_on_picker_color_changed)
	_confirm_yes_btn.pressed.connect(_on_confirm_yes)
	_confirm_no_btn.pressed.connect(_close_confirm)


## Start on the active loadout's tab.
func open(
	save_manager: SaveManager,
	audio_manager: AudioManager,
	input_state_manager: InputStateManager,
	tour_manager: TourManager,
):
	_save_manager = save_manager
	_audio_manager = audio_manager
	_input_state_manager = input_state_manager
	_tour_manager = tour_manager
	_input_state_manager.device_changed.connect(_show_tab_prompts)
	_show_tab_prompts(_input_state_manager.is_gamepad)
	_player_def = save_manager.get_player_definition()
	save_card.show_save(save_manager.save_slot, save_manager.current_save, _player_def)
	_bikes = SkinScanner.scan_skin_dir(BIKE_SKINS_DIR)
	_characters = _sorted_skins(SkinScanner.scan_skin_dir(CHARACTER_SKINS_DIR))
	_horns = _sorted_skins(SkinScanner.scan_skin_dir(HornDefinition.SKINS_DIR))
	_fill_saved_colors()
	_color_panel.hide()
	_confirm_box.hide()
	_switch_tab(_player_def.active_loadout_index + 1)
	_audio_manager.set_music_ducked(self, true)
	_play_tour()


## LB/RB beside the tab strip. Pad only: the mouse clicks the tabs.
func _show_tab_prompts(gamepad: bool):
	_prev_tab_prompt.refresh(true)
	_next_tab_prompt.refresh(true)
	_prev_tab_prompt.visible = gamepad
	_next_tab_prompt.visible = gamepad


## The tour has the player add a loadout and recolor it, then explains the active marker.
func _play_tour():
	_profile_step.target = _profile_tab
	_loadouts_step.target = _tabs
	_add_step.target = _add_tab_btn
	_recolor_step.target = _panel
	_set_active_step.target = _tabs
	var loadout_count := _player_def.loadouts.size()
	# The new loadout starts as a copy of the active one.
	var source_colors := _player_def.loadouts[_player_def.active_loadout_index].bike.colors.duplicate()
	# At the cap, + is hidden and there's nothing to add.
	_add_step.done_when = func():
		return (
			_player_def.loadouts.size() > loadout_count
			or loadout_count >= PlayerDefinition.MAX_LOADOUTS
		)
	_recolor_step.done_when = func(): return _player_def.loadouts.back().bike.colors != source_colors
	# Deferred past FreeRoamActivity._start_session switching to IN_MINIGAME, which would replace IN_TOUR.
	_tour_manager.play_once.call_deferred(_tour)


## One save: one lobby push, one skin sync.
func commit():
	# Backing out mid-tour is only possible during an action step, and counts as a skip.
	if _tour_manager.is_open():
		_tour_manager.skip()
	_input_state_manager.device_changed.disconnect(_show_tab_prompts)
	_stop_horn_preview()
	_audio_manager.set_music_ducked(self, false)
	_save_manager.update_save("player_definition", _player_def, true, true)


## Closes the topmost thing: confirm box, color panel, page, then the garage.
func go_back():
	if _confirm_box.visible:
		_close_confirm()
	elif _color_panel.visible:
		_close_color_panel()
	elif _pages.size() > 1:
		_pages.pop_back()
		_rebuild()
	else:
		exit_requested.emit()


## Only focuses the `+` tab, so cycling never creates a loadout by itself.
func cycle_tab(dir: int):
	if _confirm_box.visible or _color_panel.visible:
		return
	var last := _player_def.loadouts.size()
	# The pad reaches + by cycling past the last tab, where accept presses it.
	if _add_tab_btn.has_focus():
		_switch_tab(last if dir < 0 else 0)
	elif dir > 0 and _tab == last and _add_tab_btn.visible:
		_add_tab_btn.grab_focus()
	else:
		_switch_tab(wrapi(_tab + dir, 0, last + 1))


#region tabs
func _switch_tab(tab: int):
	# A mouse click can switch tabs under an open overlay.
	_color_panel.hide()
	_confirm_box.hide()
	_tab = tab
	_pages = [Page.ROOT]
	_rebuild()


func _rebuild_tabs():
	for child in _tabs.get_children():
		_tabs.remove_child(child)
		child.queue_free()
	_profile_tab.button_pressed = _tab == 0
	var unread_types := _unread_bike_types()
	for i in _player_def.loadouts.size():
		var loadout := _player_def.loadouts[i]
		var label := loadout.name if loadout.name != "" else str(i + 1)
		var tab_btn := _add_tab(label, i + 1)
		if loadout.bike.bike_type in unread_types:
			var dot: Control = UNREAD_DOT.instantiate()
			tab_btn.add_child(dot)
			dot.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 4)
		# The active loadout's name in the same blue as the Saves menu's "(active)".
		if i == _player_def.active_loadout_index:
			for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
				tab_btn.add_theme_color_override(state, UtilsConstants.UI_BLUE)
	_add_tab_btn.visible = _player_def.loadouts.size() < PlayerDefinition.MAX_LOADOUTS


func _add_tab(label: String, tab: int) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.theme_type_variation = &"TabButton"
	btn.toggle_mode = true
	btn.button_pressed = tab == _tab
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(_switch_tab.bind(tab))
	btn.gui_input.connect(_on_tab_input.bind(tab))
	btn.tooltip_text = tr("GARAGE_TAB_TOOLTIP")
	_tabs.add_child(btn)
	btn.custom_minimum_size.x = minf(btn.get_minimum_size().x, TAB_MAX_WIDTH)
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if tab == _tab:
		# Deferred so the strip has laid out the new tabs.
		_tab_scroll.ensure_control_visible.call_deferred(btn)
	return btn


## Right-click makes a loadout active without switching to it.
func _on_tab_input(event: InputEvent, tab: int):
	var mouse := event as InputEventMouseButton
	if mouse != null and mouse.pressed and mouse.button_index == MOUSE_BUTTON_RIGHT:
		_set_active(tab)


## Copy of the active loadout.
func _add_loadout():
	var loadout := Loadout.new()
	loadout.from_dict(_player_def.loadouts[_player_def.active_loadout_index].to_dict())
	loadout.name = str(_player_def.loadouts.size() + 1)
	_player_def.loadouts.append(loadout)
	_switch_tab(_player_def.loadouts.size())


#endregion


#region pages
func _push(page: Page):
	_pages.append(page)
	_rebuild()


## Rebuild the current page's rows, focusing `focus_index` (-1 = the first button row).
func _rebuild(focus_index: int = -1):
	_stop_horn_preview()
	_money.text = MoneyLabel.format(_player_def.money)
	_back_btn.visible = _pages.size() > 1
	var is_loadout_root := _tab != 0 and _pages.size() == 1
	_set_active_btn.visible = is_loadout_root
	_delete_btn.visible = is_loadout_root
	_active_label.visible = false
	_rebuild_tabs()
	for child in _rows.get_children():
		# Not free(): this can run inside a row's own pressed signal.
		_rows.remove_child(child)
		child.queue_free()
	match _pages.back():
		Page.ROOT:
			if _tab == 0:
				_build_profile_root()
			else:
				_build_loadout_root()
		Page.BIKE:
			_build_bike_page()
		Page.BIKE_COLORS:
			_build_colors_page(tr("GARAGE_BIKE_COLORS"), _loadout().bike.mesh_res, _loadout().bike.colors)
		Page.BIKE_MODS:
			_build_mods_page()
		Page.MOD_TEXTURES:
			_build_mod_list_page("GARAGE_MOD_TEXTURES", TextureMod)
		Page.MOD_ATTACHMENTS:
			_build_mod_list_page("GARAGE_MOD_ATTACHMENTS", AttachmentMod)
		Page.CHARACTER:
			_build_character_page()
		Page.CHARACTER_COLORS:
			var character := _edited_character()
			_build_colors_page(tr("GARAGE_CHARACTER_COLORS"), character.mesh_res, character.colors)
		Page.HORN:
			_build_horn_page()
	_scroll.custom_minimum_size.y = minf(_rows.get_combined_minimum_size().y, MAX_LIST_HEIGHT)
	# Before focusing, so the focused row's own preview wins.
	_preview_current()
	# follow_focus would scroll to the new row before it's laid out (y = 0), snapping the list to the top.
	_scroll.follow_focus = focus_index < 0
	_focus_row(focus_index)
	_scroll.follow_focus = true


func _focus_row(index: int):
	if index < 0:
		for child in _rows.get_children():
			if child is GarageRow:
				child.grab_focus()
				return
	var row := _rows.get_child(mini(index, _rows.get_child_count() - 1))
	# A text row is a Label + LineEdit box.
	(row if row is GarageRow else row.get_child(1)).grab_focus()


func _build_profile_root():
	_title.text = tr("GARAGE_PROFILE_TAB")
	_add_row(
		tr("GARAGE_CHARACTER"),
		skin_label(_player_def.default_character.skin_name) + " >",
		_push.bind(Page.CHARACTER)
	)
	_add_row(tr("GARAGE_CHARACTER_COLORS"), ">", _push.bind(Page.CHARACTER_COLORS))
	_add_row(tr("GARAGE_HORN"), skin_label(_player_def.default_horn.skin_name) + " >", _push.bind(Page.HORN))


func _build_loadout_root():
	var loadout := _loadout()
	_title.text = loadout.name
	_add_text_row(tr("NAME_LABEL"), loadout.name, _on_loadout_name_changed)
	_add_row(
		tr("GARAGE_BIKE"),
		skin_label(_bikes.find_key(loadout.bike.base_res_path)) + " >",
		_push.bind(Page.BIKE)
	)
	_add_row(tr("GARAGE_BIKE_COLORS"), ">", _push.bind(Page.BIKE_COLORS))
	_add_row(tr("GARAGE_BIKE_MODS"), ">", _push.bind(Page.BIKE_MODS)).set_unread(
		!_save_manager.unread_mods().is_empty()
	)
	var character_label := tr("GARAGE_PROFILE_DEFAULT")
	if loadout.character != null:
		character_label = skin_label(loadout.character.skin_name)
	_add_row(tr("GARAGE_CHARACTER"), character_label + " >", _push.bind(Page.CHARACTER))
	if loadout.character != null:
		_add_row(tr("GARAGE_CHARACTER_COLORS"), ">", _push.bind(Page.CHARACTER_COLORS))
	var horn_label := tr("GARAGE_PROFILE_DEFAULT")
	if loadout.horn != null:
		horn_label = skin_label(loadout.horn.skin_name)
	_add_row(tr("GARAGE_HORN"), horn_label + " >", _push.bind(Page.HORN))
	var is_active := _tab - 1 == _player_def.active_loadout_index
	# Status, not dead buttons: the active loadout gets a label, the last one can't be deleted.
	_set_active_btn.visible = !is_active
	_active_label.visible = is_active
	_delete_btn.visible = _player_def.loadouts.size() > 1


func _build_bike_page():
	_title.text = tr("GARAGE_BIKE")
	var loadout := _loadout()
	var names := _bikes.keys()
	# Unlocked first, then by SaveManager.bike_types order, then name.
	var rank := func(skin_name: String) -> int:
		var path: String = _bikes[skin_name]
		var type_index := _save_manager.bike_types.find(load(path).bike_type)
		return type_index + (_save_manager.bike_types.size() if _save_manager.is_locked(path) else 0)
	names.sort_custom(
		func(a: String, b: String) -> bool:
			var a_rank: int = rank.call(a)
			var b_rank: int = rank.call(b)
			return a_rank < b_rank if a_rank != b_rank else a < b
	)
	for skin_name in names:
		var path: String = _bikes[skin_name]
		var def := load(path) as BikeSkinDefinition
		_add_skin_row(
			skin_name,
			path,
			def.price,
			loadout.bike.base_res_path == path,
			_preview.bind(def, _shown_character()),
			_apply_bike.bind(path),
			false,
			_bike_lock_text(def) if _save_manager.is_locked(path) else PackedStringArray()
		)


## [right label, tooltip] for a locked bike: the rider level gate first, then the mastery gate.
func _bike_lock_text(def: BikeSkinDefinition) -> PackedStringArray:
	var price := MoneyLabel.format(def.price)
	if _player_def.level() < def.unlock_level:
		return [
			tr("GARAGE_LOCKED_LEVEL") % [def.unlock_level, price],
			tr("GARAGE_LOCKED_TOOLTIP") % def.unlock_level,
		]
	var type_name := tr(def.bike_type.name_key)
	var done := _save_manager.mastery(def.bike_type)
	return [
		tr("GARAGE_LOCKED_MASTERY").format(
			{"type": type_name, "done": done, "count": def.unlock_mastery, "price": price}
		),
		tr("GARAGE_LOCKED_MASTERY_TOOLTIP").format({"type": type_name, "count": def.unlock_mastery}),
	]


func _build_character_page():
	_title.text = tr("GARAGE_CHARACTER")
	var current_name := ""
	if _tab == 0:
		current_name = _player_def.default_character.skin_name
	else:
		var loadout := _loadout()
		current_name = loadout.character.skin_name if loadout.character != null else ""
		_add_row(
			tr("GARAGE_PROFILE_DEFAULT"),
			skin_label(_player_def.default_character.skin_name),
			_apply_character.bind(""),
			_preview.bind(loadout.bike, _player_def.default_character),
			loadout.character == null
		)
	for skin_name in _characters:
		var path: String = _characters[skin_name]
		var def := load(path) as CharacterSkinDefinition
		_add_skin_row(
			skin_name,
			path,
			def.price,
			skin_name == current_name,
			_preview.bind(_loadout().bike, def),
			_apply_character.bind(path),
			def.demo_locked
		)


func _build_horn_page():
	_title.text = tr("GARAGE_HORN")
	var current := _player_def.default_horn
	if _tab != 0:
		var loadout := _loadout()
		current = loadout.horn
		_add_row(
			tr("GARAGE_PROFILE_DEFAULT"),
			skin_label(_player_def.default_horn.skin_name),
			_apply_horn.bind(null),
			_preview_horn.bind(_player_def.default_horn),
			loadout.horn == null
		)
	for skin_name in _horns:
		var path: String = _horns[skin_name]
		var def := load(path) as HornDefinition
		_add_skin_row(
			skin_name,
			path,
			def.price,
			def == current,
			_preview_horn.bind(def),
			_apply_horn.bind(def),
			def.demo_locked
		)


## Textures fit one at a time, attachments stack, so each gets its own page.
func _build_mods_page():
	_title.text = tr("GARAGE_BIKE_MODS")
	var unread := _save_manager.unread_mods()
	var unread_mods := _save_manager.mod_rewards().map(func(r): return r["mod"]).filter(
		func(mod): return mod.resource_path in unread
	)
	var texture: Array = _loadout().bike.mods.filter(func(mod): return mod is TextureMod)
	var texture_label := ">" if texture.is_empty() else skin_label(GarageUI.mod_file_name(texture[0])) + " >"
	_add_row(tr("GARAGE_MOD_TEXTURES"), texture_label, _push.bind(Page.MOD_TEXTURES)).set_unread(
		unread_mods.any(func(mod): return mod is TextureMod)
	)
	_add_row(tr("GARAGE_MOD_ATTACHMENTS"), ">", _push.bind(Page.MOD_ATTACHMENTS)).set_unread(
		unread_mods.any(func(mod): return mod is AttachmentMod)
	)


## Every mod of `type` challenges unlock (SaveManager.mod_rewards), once each. Locked until one of
## its challenges is done, then bought like a skin; pressing an owned one fits or removes it.
func _build_mod_list_page(title_key: String, type: Script):
	_title.text = tr(title_key)
	var rewards := _save_manager.mod_rewards()
	# Earned first, each group in mod_rewards order (bike type, then challenge).
	var mods: Array[BikeMod] = []
	for earned in [true, false]:
		for reward in rewards:
			var mod: BikeMod = reward["mod"]
			if reward["earned"] == earned and is_instance_of(mod, type) and mod not in mods:
				mods.append(mod)
	var fitted := _loadout().bike.mods
	for mod in mods:
		var sources := rewards.filter(func(reward): return reward["mod"] == mod)
		var mod_name := GarageUI.mod_file_name(mod)
		# Hover tries it on (a fitted one shows as is); _toggle_mod shows the real result after a press.
		var preview := _preview.bind(
			_loadout().bike if mod in fitted else _with_mod_toggled(mod), _shown_character()
		)
		if mod.demo_locked and UtilsConstants.is_demo_build():
			_add_locked_row(mod_name, tr("DEMO_LOCKED_LABEL"), tr("DEMO_LOCKED_TOOLTIP"), preview)
			continue
		if !sources.any(func(reward): return reward["earned"]):
			var source: Dictionary = sources[0]
			var right := tr("GARAGE_LOCKED_MOD").format(
				{"type": tr(source["bike_type"].name_key), "price": MoneyLabel.format(mod.price)}
			)
			var row := _add_locked_row(mod_name, right, "", preview)
			row.focus_entered.connect(_show_reward.bind(source, row))
			row.focus_exited.connect(_reward_box.hide)
			continue
		var path := mod.resource_path
		var owned := _save_manager.is_owned(path)
		var right := MoneyLabel.format(mod.price)
		if owned:
			right = tr("GARAGE_FITTED") if mod in fitted else tr("GARAGE_OWNED")
		var row := _add_row(
			skin_label(mod_name),
			right,
			_on_skin_pressed.bind(mod_name, path, mod.price, _toggle_mod.bind(mod)),
			preview,
			mod in fitted
		)
		if owned:
			row.set_right_color(GarageRow.OWNED_COLOR)
		elif _player_def.money < mod.price:
			row.set_right_color(GarageRow.UNAFFORDABLE_COLOR)
		if path in _save_manager.unread_mods():
			row.set_unread(true)
			row.focus_entered.connect(_mark_mod_read.bind(row, path), CONNECT_ONE_SHOT)


## One row per unique slot of `mesh_res`; pressing one opens the picker on it.
func _build_colors_page(title: String, mesh_res: PackedScene, colors: Array[Color]):
	_title.text = title
	_colors = SkinColor.get_unique_slot_colors(mesh_res, colors)
	_color_slots = SkinColor.get_unique_slots(mesh_res)
	for i in _colors.size():
		var slot_name := _color_slots[i].display_name
		var label := tr(slot_name) if slot_name else tr("GARAGE_COLOR_SLOT") % (i + 1)
		var row := _add_row(label, "", _open_color_panel.bind(i))
		row.set_swatch(_colors[i])


#endregion


#region rows
func _add_row(
	label: String, right: String, on_press: Callable, preview := Callable(), is_current := false
) -> GarageRow:
	var row: GarageRow = GARAGE_ROW.instantiate()
	_rows.add_child(row)
	row.setup(label, right, is_current)
	row.pressed.connect(on_press)
	_wire_focus(row, preview)
	return row


func _add_text_row(label: String, text: String, on_changed: Callable):
	var box := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = label
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Line up with GarageRow's label, which sits inside the button's content margin.
	var indent := StyleBoxEmpty.new()
	indent.content_margin_left = get_theme_stylebox("normal", "GarageRowButton").content_margin_left
	name_label.add_theme_stylebox_override("normal", indent)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var entry := LineEdit.new()
	entry.text = text
	entry.max_length = 32
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.text_changed.connect(on_changed)
	box.add_child(name_label)
	box.add_child(entry)
	# Inset the entry's right edge like the label's left, in line with GarageRow's right-hand values.
	var spacer := Control.new()
	spacer.custom_minimum_size.x = indent.content_margin_left
	box.add_theme_constant_override("separation", 0)
	box.add_child(spacer)
	_rows.add_child(box)
	_wire_focus(entry, Callable())


## Hover focuses, so mouse and gamepad share one preview path.
func _wire_focus(control: Control, preview: Callable):
	control.mouse_entered.connect(control.grab_focus)
	control.focus_entered.connect(_on_row_focused.bind(control, preview))


func _add_skin_row(
	skin_name: String,
	path: String,
	price: int,
	is_current: bool,
	preview: Callable,
	apply: Callable,
	demo_locked := false,
	lock_text := PackedStringArray()
):
	# Locked rows still preview on focus, so riders can see what unlocks next.
	if demo_locked and UtilsConstants.is_demo_build():
		_add_locked_row(skin_name, tr("DEMO_LOCKED_LABEL"), tr("DEMO_LOCKED_TOOLTIP"), preview)
		return
	if !lock_text.is_empty():
		_add_locked_row(skin_name, lock_text[0], lock_text[1], preview)
		return
	var owned := _save_manager.is_owned(path)
	# Re-picking the current one would reset its colors.
	var on_press := (func(): pass) if is_current else _on_skin_pressed.bind(skin_name, path, price, apply)
	var row := _add_row(
		skin_label(skin_name),
		tr("GARAGE_OWNED") if owned else MoneyLabel.format(price),
		on_press,
		preview,
		is_current
	)
	if owned:
		row.set_right_color(GarageRow.OWNED_COLOR)
	elif _player_def.money < price:
		row.set_right_color(GarageRow.UNAFFORDABLE_COLOR)


## Saved with the next commit().
func _mark_mod_read(row: GarageRow, path: String):
	_save_manager.unread_mods().erase(path)
	row.set_unread(false)


## Bike types with an earned mod not yet focused in the Bike Mods page.
func _unread_bike_types() -> Array:
	var unread := _save_manager.unread_mods()
	return _save_manager.mod_rewards().filter(func(r): return r["mod"].resource_path in unread).map(
		func(r): return r["bike_type"]
	)


## Rows are direct children of _rows, except a text row's LineEdit.
func _on_row_focused(control: Control, preview: Callable):
	var row: Node = control if control.get_parent() == _rows else control.get_parent()
	_count.text = "%d / %d" % [row.get_index() + 1, _rows.get_child_count()]
	if preview.is_valid():
		preview.call()
	else:
		_preview_current()


func _add_locked_row(skin_name: String, right: String, tooltip: String, preview: Callable) -> GarageRow:
	var row := _add_row(skin_label(skin_name), right, func(): pass, preview)
	row.disabled = true
	row.tooltip_text = tooltip
	return row


func _on_skin_pressed(skin_name: String, path: String, price: int, apply: Callable):
	if _save_manager.is_owned(path):
		apply.call()
		_rebuild(_focused_index())
		return
	if _player_def.money < price:
		return
	_open_confirm(
		tr("GARAGE_BUY_CONFIRM") % [skin_label(skin_name), MoneyLabel.format(price)],
		tr("GARAGE_BUY"),
		func():
			_save_manager.purchase(path, price)
			apply.call()
			# Deferred so it centers on the label after _close_confirm's rebuild resizes it.
			_money.pop_spent.call_deferred(price)
	)


#endregion


#region edits
func _on_loadout_name_changed(text: String):
	_loadout().name = text
	_title.text = text
	_rebuild_tabs()


func _apply_bike(path: String):
	# Via the base's own dict, so its ColorMod folds into colors like the hover preview shows.
	var bike := BikeSkinDefinition.new()
	bike.from_dict(load(path).to_dict())
	_loadout().bike = bike


func _toggle_mod(mod: BikeMod):
	_loadout().bike = _with_mod_toggled(mod)
	# After the rebuild's refocus, whose hover preview would show the row's try-on instead.
	_preview_current.call_deferred()


## A copy of the loadout bike with `mod` fitted, or removed if it already is. A bike wears one
## TextureMod at a time.
func _with_mod_toggled(mod: BikeMod) -> BikeSkinDefinition:
	var bike: BikeSkinDefinition = _loadout().bike.duplicate()
	var mods: Array[BikeMod] = []
	if mod in bike.mods:
		mods.assign(bike.mods.filter(func(fitted): return fitted != mod))
	else:
		mods.assign(bike.mods.filter(func(fitted): return !(mod is TextureMod and fitted is TextureMod)))
		mods.append(mod)
	bike.mods = mods
	return bike


## "" = back to the profile default (loadout tabs only).
func _apply_character(path: String):
	var character: CharacterSkinDefinition = null
	if path != "":
		# A copy, so color edits never touch the shared res:// def.
		character = CharacterSkinDefinition.new()
		character.from_dict(load(path).to_dict())
	if _tab == 0:
		_player_def.default_character = character
	else:
		_loadout().character = character


## null = back to the profile default (loadout tabs only).
func _apply_horn(horn: HornDefinition):
	if _tab == 0:
		_player_def.default_horn = horn
	else:
		_loadout().horn = horn


func _set_active(tab: int):
	_player_def.active_loadout_index = tab - 1
	_rebuild()


func _on_delete_pressed():
	_open_confirm(tr("GARAGE_DELETE_CONFIRM") % _loadout().name, tr("DELETE_LABEL"), _delete_loadout)


func _delete_loadout():
	var index := _tab - 1
	_player_def.loadouts.remove_at(index)
	if _player_def.active_loadout_index >= index:
		_player_def.active_loadout_index = maxi(_player_def.active_loadout_index - 1, 0)
	_switch_tab(mini(_tab, _player_def.loadouts.size()))


#endregion


#region color panel
func _open_color_panel(slot: int):
	_color_target = _loadout().bike if _pages.back() == Page.BIKE_COLORS else _edited_character()
	_color_slot = slot
	_picker.edit_intensity = _color_slots[slot].is_glow()
	_picker.color = _colors[slot]
	_color_panel.show()


func _on_picker_color_changed(color: Color):
	_colors[_color_slot] = color
	_color_target.colors = _colors.duplicate()
	# Slot rows are the colors page's only rows.
	(_rows.get_child(_color_slot) as GarageRow).set_swatch(color)
	# A copy, since GarageSet skips a def it's already showing.
	var painted := _color_target.duplicate()
	painted.colors = _colors.duplicate()
	if painted is BikeSkinDefinition:
		_preview(painted, _shown_character())
	else:
		_preview(_loadout().bike, painted)


func _close_color_panel():
	_color_panel.hide()
	_rebuild(_color_slot)


#endregion


#region confirm box
func _open_confirm(text: String, yes_text: String, on_confirm: Callable):
	_on_confirm = on_confirm
	_confirm_return_index = _focused_index()
	_confirm_label.text = text
	_confirm_yes_btn.text = yes_text
	_confirm_box.show()
	_confirm_no_btn.grab_focus()


func _on_confirm_yes():
	_on_confirm.call()
	_close_confirm()


func _close_confirm():
	_confirm_box.hide()
	_rebuild(_confirm_return_index)


#endregion


#region reward box
## The Career tab's card for a locked mod's challenge (a mod_rewards entry), beside its row like a
## tooltip. Focus-driven rather than a real tooltip, so the pad sees it too.
func _show_reward(source: Dictionary, row: GarageRow):
	var bike_type: BikeTypeDefinition = source["bike_type"]
	var challenges := bike_type.challenges
	var index := challenges.size() - 1 if source["challenge"] == null else challenges.find(source["challenge"])
	for child in _reward_box.get_children():
		_reward_box.remove_child(child)
		child.queue_free()
	SavesMenuState.add_challenge_card(
		_reward_box, _save_manager, bike_type, index, SavesMenuState.base_skin(bike_type)
	)
	# Display only: the pad must not walk onto it.
	_reward_box.get_child(0).focus_mode = Control.FOCUS_NONE
	_reward_box.reset_size()
	var y := minf(row.global_position.y, get_viewport_rect().size.y - _reward_box.size.y)
	_reward_box.global_position = Vector2(_panel.get_global_rect().end.x + REWARD_GAP, y)
	_reward_box.show()


#endregion


#region preview
## The real selection for the current tab.
func _preview_current():
	_preview(_loadout().bike, _shown_character())


func _preview(bike: BikeSkinDefinition, character: CharacterSkinDefinition):
	preview_changed.emit(bike, character, _pages.back() in [Page.CHARACTER, Page.CHARACTER_COLORS])


## Plays once over the current bike preview.
func _preview_horn(horn: HornDefinition):
	_preview_current()
	_stop_horn_preview()
	_horn_preview = _audio_manager.get_sound_event(horn.sfx)
	_horn_preview.play()


func _stop_horn_preview():
	if _horn_preview != null:
		_horn_preview.stop()
		_horn_preview = null


## Saved colors can be partial (a migrated variant). Full ones let GarageSet repaint instead of
## rebuilding, and a 1-color array would broadcast to every slot there.
func _fill_saved_colors():
	var defs: Array[Resource] = [_player_def.default_character]
	for loadout in _player_def.loadouts:
		defs.append(loadout.bike)
		if loadout.character != null:
			defs.append(loadout.character)
	for def in defs:
		if !def.colors.is_empty():
			def.colors = SkinColor.get_unique_slot_colors(def.mesh_res, def.colors)


#endregion


## Profile tab shows the active loadout.
func _loadout() -> Loadout:
	return _player_def.loadouts[_player_def.active_loadout_index if _tab == 0 else _tab - 1]


## Profile tab shows the profile default.
func _shown_character() -> CharacterSkinDefinition:
	var character := _loadout().character
	if _tab == 0 or character == null:
		return _player_def.default_character
	return character


## The character a CHARACTER_COLORS page edits.
func _edited_character() -> CharacterSkinDefinition:
	return _player_def.default_character if _tab == 0 else _loadout().character


func _focused_index() -> int:
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or !_rows.is_ancestor_of(focused):
		return 0
	return (focused if focused.get_parent() == _rows else focused.get_parent()).get_index()


## "naked_default" -> "Naked"
## A mod's name, from its file (arrow_blue_mod.tres -> arrow_blue).
static func mod_file_name(mod: BikeMod) -> String:
	return mod.resource_path.get_file().get_basename().trim_suffix("_mod")


static func skin_label(skin_name: String) -> String:
	return skin_name.trim_suffix("_default").capitalize()


## Demo-locked last, then alphabetical by label.
static func _sorted_skins(skins: Dictionary) -> Dictionary:
	var is_demo := UtilsConstants.is_demo_build()
	var names := skins.keys()
	names.sort_custom(
		func(a: String, b: String) -> bool:
			var a_locked: bool = is_demo and load(skins[a]).demo_locked
			var b_locked: bool = is_demo and load(skins[b]).demo_locked
			if a_locked != b_locked:
				return b_locked
			return skin_label(a).naturalnocasecmp_to(skin_label(b)) < 0
	)
	var sorted: Dictionary = {}
	for skin_name in names:
		sorted[skin_name] = skins[skin_name]
	return sorted


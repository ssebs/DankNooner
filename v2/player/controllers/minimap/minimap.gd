@tool
## Client-side HUD minimap: follows the local player camera-up, with racer blips drawn as a 2D
## overlay on top. Levels with traffic get MapDrawing's simplified map and the GPS (GpsRoute);
## the rest render the live World3D through an orthographic top-down Camera3D in a SubViewport.
##
## Dormant until activate() — only the local player's HUD turns it on
## (see HUDController.show_hud), so remote player instances never render it.
class_name Minimap extends PanelContainer

## Camera ortho size — world units across the minimap view (zoom).
@export var zoom: float = 250.0
## Camera height above the player, in metres.
@export var height: float = 80.0
@export var dot_radius: float = 7.0
## Icon marker diameter (you, checkpoint, event, garage, gas station); players / NPCs stay dots.
@export var icon_size: float = 24.0
## Black ring thickness around each blip.
@export var border_width: float = 2.0
## Length of the edge pointer triangle for off-map racers.
@export var arrow_size: float = 6.0

@export_group("Full Map")
## Ortho size (world units across) the full map opens at — much more zoomed out than the minimap.
@export var full_zoom: float = 500.0
@export var full_zoom_min: float = 150.0
@export var full_zoom_max: float = 1500.0
## Gamepad pan rate, as a fraction of the current view height per second (scales with zoom).
@export var map_pan_rate: float = 0.6
## Gamepad zoom rate at full trigger; higher is faster.
@export var map_zoom_rate: float = 1.2
## icon_size on the full map (and its legend).
@export var full_icon_size: float = 40.0
## Mouse travel in pixels that makes a left click a pan instead of a waypoint.
@export var click_slop: float = 6.0

const COLOR_SELF := Color.WHITE
## Each blip matches its thing's colour in the world or the HUD.
const COLOR_PLAYER := UtilsConstants.UI_BLUE
## Race bots: rivals.
const COLOR_NPC := UtilsConstants.UI_RED
const COLOR_CHECKPOINT := UtilsConstants.UI_MAGENTA
const COLOR_EVENT := UtilsConstants.UI_GREEN
## No palette match; the only orange on the map.
const COLOR_GARAGE := Color(1.0, 0.55, 0.1)
const COLOR_GAS_STATION := UtilsConstants.UI_GOLD
const COLOR_BONUS_RAMP := UtilsConstants.UI_GOLD
const COLOR_WAYPOINT := UtilsConstants.UI_MAGENTA
const ICON_SELF := preload("res://resources/img/Icons/arrowUp.png")
const ICON_CHECKPOINT := preload("res://resources/img/Icons/target.png")
const ICON_EVENT := preload("res://resources/img/Icons/star.png")
const ICON_GARAGE := preload("res://resources/img/Icons/wrench.png")
const ICON_GAS_STATION := preload("res://resources/img/Icons/fuel.svg")
## Other players' names on the full map and the CompassStrip.
const COLOR_NAME_TAG := UtilsConstants.UI_GREEN
const NAME_TAG_FONT_SIZE: int = 16
## Full-map legend: text key -> [blip color, icon or null for a dot].
const LEGEND := {
	"MAP_LEGEND_YOU": [COLOR_SELF, ICON_SELF],
	"MAP_LEGEND_PLAYER": [COLOR_PLAYER, null],
	"MAP_LEGEND_NPC": [COLOR_NPC, null],
	"MAP_LEGEND_CHECKPOINT": [COLOR_CHECKPOINT, ICON_CHECKPOINT],
	"MAP_LEGEND_EVENT": [COLOR_EVENT, ICON_EVENT],
	"MAP_LEGEND_GARAGE": [COLOR_GARAGE, ICON_GARAGE],
	"MAP_LEGEND_GAS_STATION": [COLOR_GAS_STATION, ICON_GAS_STATION],
	"MAP_LEGEND_BONUS_RAMP": [COLOR_BONUS_RAMP, ICON_EVENT],
	"MAP_LEGEND_WAYPOINT": [COLOR_WAYPOINT, ICON_CHECKPOINT],
}

@onready var _sub_viewport: SubViewport = %MinimapSubViewport
@onready var _camera: Camera3D = %MinimapCamera
@onready var _dot_overlay: Control = %DotOverlay
@onready var _legend: Control = %Legend
@onready var _legend_rows: VBoxContainer = %LegendRows
@onready var _map_drawing: MapDrawing = %MapDrawing
@onready var _gps_route: GpsRoute = %GpsRoute
@onready var _control_hints: Control = %ControlHints
@onready var _pan_icons: Control = %PanIcons
@onready var _pan_label: Label = %PanLabel
@onready var _zoom_in_prompt: InputPrompt = %ZoomInPrompt
@onready var _zoom_out_prompt: InputPrompt = %ZoomOutPrompt
@onready var _zoom_label: Label = %ZoomLabel
@onready var _close_prompt: InputPrompt = %ClosePrompt
@onready var _waypoint_hint: Control = %WaypointHint
@onready var _waypoint_prompt: InputPrompt = %WaypointPrompt
@onready var _waypoint_label: Label = %WaypointLabel

## Next-checkpoint marker for the local racer — server-fed via rpc_set_checkpoint
## (checkpoint progress is server-only), null while not racing.
var checkpoint_pos: Vector3
var has_checkpoint: bool = false
## A pre-race target (e.g. drive to the start) rather than a race checkpoint; TargetCompass
## always points at these.
var checkpoint_is_guide: bool = false
## The stunt race's current bonus ramp (BonusRampComponent), every racer's.
var bonus_ramp_pos: Vector3
var has_bonus_ramp: bool = false

var _local_player: PlayerEntity
var _active: bool = false
## Full-map state: expanded to fullscreen + free-pan (north-up) instead of camera-up follow.
var _expanded: bool = false
var _pan_center: Vector3
## Mouse travel since the left button went down on the full map.
var _drag_px: float = 0.0
## The throttle is usually held as the map opens; the triggers only zoom once let go.
var _zoom_armed: bool = false
## The level the map was last built for.
var _level_id: int = 0
## Layout snapshot restored on collapse (the minimap lives at a fixed corner offset).
var _saved_anchors: Array
var _saved_offsets: Array
var _saved_offset_transform
## move_to_front() reorders siblings; restored so the minimap keeps its slot in the HUD's row.
var _saved_index: int


func _ready():
	_camera.size = zoom
	_dot_overlay.draw.connect(_draw_dots)
	set_process(false)
	if !Engine.is_editor_hint():
		_legend.visible = false
		_control_hints.visible = false
		_build_legend()


func _build_legend() -> void:
	for key in LEGEND:
		var swatch := Control.new()
		swatch.custom_minimum_size = Vector2.ONE * full_icon_size
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.draw.connect(
			func(): draw_blip(swatch, swatch.size * 0.5, LEGEND[key][0], LEGEND[key][1])
		)
		var label := Label.new()
		label.text = tr(key)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)
		row.add_child(label)
		_legend_rows.add_child(row)


## Turn the minimap on for the local player. Called from RidingHUDState.show_ui,
## which only runs on the local client.
func activate(local_player: PlayerEntity) -> void:
	_local_player = local_player
	_setup_level(local_player.gamemode_manager.level_manager.current_level)
	_sub_viewport.render_target_update_mode = (
		SubViewport.UPDATE_DISABLED if _map_drawing.visible else SubViewport.UPDATE_WHEN_VISIBLE
	)
	_active = true
	set_process(true)


## activate() also runs on unpause, so only a new level rebuilds the map.
func _setup_level(level: LevelDefinition) -> void:
	if level.get_instance_id() == _level_id:
		return
	_level_id = level.get_instance_id()
	var network_node := level.find_traffic_network()
	var network: TrafficNetworkData = null if network_node == null else network_node.baked
	_gps_route.setup(network)
	_map_drawing.visible = network != null
	if network != null:
		_map_drawing.build(network)


## Stop following. Called from RidingHUDState.hide_ui — the local player is freed when
## leaving gameplay for a menu, so the follow camera must not keep polling its transform.
func deactivate() -> void:
	_active = false
	set_process(false)
	_local_player = null
	# A race left mid-way never sends the clear; races resend it every frame anyway.
	has_checkpoint = false
	has_bonus_ramp = false
	_gps_route.clear_waypoint()
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


## Toggle between the corner minimap (camera-up follow) and the fullscreen pannable
## map (north-up). Driven by HUDController off the IN_MAP input state.
func set_expanded(on: bool) -> void:
	if on == _expanded:
		return
	_expanded = on
	_legend.visible = on
	_control_hints.visible = on
	if on:
		_zoom_armed = false
		_pan_center = _local_player.global_position
		_camera.size = clampf(full_zoom, full_zoom_min, full_zoom_max)
		_saved_anchors = [anchor_left, anchor_top, anchor_right, anchor_bottom]
		_saved_offsets = [offset_left, offset_top, offset_right, offset_bottom]
		_saved_offset_transform = get("offset_transform_enabled")
		set("offset_transform_enabled", false)
		# Escape the parent container, else its next re-sort (e.g. move_to_front) snaps us back.
		top_level = true
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_saved_index = get_index()
		move_to_front()
	else:
		_camera.size = zoom
		get_parent().move_child(self, _saved_index)
		top_level = false
		set("offset_transform_enabled", _saved_offset_transform)
		anchor_left = _saved_anchors[0]
		anchor_top = _saved_anchors[1]
		anchor_right = _saved_anchors[2]
		anchor_bottom = _saved_anchors[3]
		offset_left = _saved_offsets[0]
		offset_top = _saved_offsets[1]
		offset_right = _saved_offsets[2]
		offset_bottom = _saved_offsets[3]


## Full-map only: left-drag pans, wheel zooms. HUD controls are mouse-filter IGNORE, so
## these events fall through to here rather than being eaten by the overlay.
func _unhandled_input(event: InputEvent) -> void:
	if !_expanded or !_active:
		return
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		# Grab-drag: screen pixels → world units (ortho size is the view's vertical extent).
		# Screen-up is world -Z, so drag moves the view opposite the cursor.
		var world_per_px := _camera.size / _sub_viewport.size.y
		_pan_center.x -= event.relative.x * world_per_px
		_pan_center.z -= event.relative.y * world_per_px
		_drag_px += event.relative.length()
	elif event.is_action_pressed("ui_accept"):
		_toggle_waypoint(_dot_overlay.size * 0.5)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_drag_px = 0.0
		elif _drag_px <= click_slop:
			_toggle_waypoint(_dot_overlay.get_local_mouse_position())
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_full_map(0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_full_map(1.1)


func _zoom_full_map(factor: float) -> void:
	_camera.size = clampf(_camera.size * factor, full_zoom_min, full_zoom_max)


## Set the waypoint at a spot on the full map, or clear it when that's where it already is.
func _toggle_waypoint(map_pos: Vector2) -> void:
	if !_can_set_waypoint():
		return
	if (
		_gps_route.has_waypoint
		and map_pos.distance_to(_camera.unproject_position(_gps_route.waypoint)) < full_icon_size
	):
		_gps_route.clear_waypoint()
		return
	_gps_route.set_waypoint(_camera.project_position(map_pos, height), _local_player)


func _can_set_waypoint() -> bool:
	return _gps_route.can_route() and _is_free_roam()


func _is_free_roam() -> bool:
	return _local_player.gamemode_manager.current_game_mode == GameModeType.Kind.FREE_ROAM


func _update_control_hints() -> void:
	_waypoint_hint.visible = _can_set_waypoint()
	var gamepad := _local_player.input_controller.is_gamepad or DebugUtils.gamepad_prompts
	# The mouse drags, scrolls and clicks, so its labels say so instead of showing a key.
	for prompt: InputPrompt in [_zoom_in_prompt, _zoom_out_prompt, _waypoint_prompt]:
		prompt.refresh(gamepad)
		prompt.visible = prompt.visible and gamepad
		prompt.set_held(Input.is_action_pressed(prompt.action))
	_close_prompt.refresh(gamepad)
	_pan_icons.visible = gamepad
	_pan_label.text = tr("MAP_PAN" if gamepad else "MAP_PAN_DRAG")
	_zoom_label.text = tr("MAP_ZOOM" if gamepad else "MAP_ZOOM_SCROLL")
	_waypoint_label.text = tr("MAP_WAYPOINT_SET" if gamepad else "MAP_WAYPOINT_CLICK")


func _process(delta: float):
	if !_active:
		return

	# Events bring their own checkpoints.
	if _gps_route.has_waypoint and !_is_free_roam():
		_gps_route.clear_waypoint()
	_gps_route.track(_local_player, delta)

	if _expanded:
		_update_full_map_camera(delta)
		_update_control_hints()
	else:
		_update_follow_camera()
	_map_drawing.follow(_camera)

	_dot_overlay.queue_redraw()


## Camera-up follow: look straight down at the player; the gameplay camera's facing becomes screen-up.
func _update_follow_camera() -> void:
	var game_cam := get_viewport().get_camera_3d().global_basis
	# Adding cam-up keeps a horizontal heading even when the camera looks straight down.
	var cam_fwd := -game_cam.z + game_cam.y
	cam_fwd.y = 0.0
	var cam_pos := _local_player.global_position + Vector3.UP * height
	_camera.look_at_from_position(cam_pos, _local_player.global_position, cam_fwd)


## North-up free-pan: look straight down at the pan target, world -Z as screen-up.
## Gamepad pans via either stick and zooms via gas / front brake (reused); mouse drag/scroll is in _unhandled_input.
func _update_full_map_camera(delta: float) -> void:
	var stick := Vector2(
		Input.get_axis("cam_left", "cam_right"), Input.get_axis("cam_up", "cam_down")
	)
	# Gamepad only: the keyboard keeps riding the bike (see InputController._gather).
	if _local_player.input_controller.is_gamepad:
		var trigger := Input.get_axis("throttle_pct", "brake_front_pct")
		if _zoom_armed:
			_zoom_full_map(exp(trigger * map_zoom_rate * delta))
		elif is_zero_approx(trigger):
			_zoom_armed = true
		stick += Vector2(
			Input.get_axis("steer_left", "steer_right"), Input.get_axis("lean_forward", "lean_back")
		)
		stick = stick.limit_length(1.0)
	_pan_center += Vector3(stick.x, 0.0, stick.y) * map_pan_rate * _camera.size * delta
	var target := Vector3(_pan_center.x, 0.0, _pan_center.z)
	_camera.look_at_from_position(target + Vector3.UP * height, target, Vector3.FORWARD)


## Runs during the overlay's draw pass (connected to its `draw` signal), so the
## draw calls target the overlay canvas item on top of the SubViewport.
func _draw_dots() -> void:
	# The overlay fires `draw` once on layout before activate() (and never
	# activates on remote instances) — nothing to plot without a local player.
	if !_active:
		return
	for m in get_markers(_expanded):
		var pos := _draw_marker(m.pos, m.color, m.icon, 0.0, m.pin)
		if _expanded and m.name != "":
			draw_name_tag(_dot_overlay, m.name, pos)
	if _expanded and _waypoint_prompt.visible and _can_set_waypoint():
		_draw_crosshair()

	# Last so it sits on top. Heading taken in screen space, so it reads right both camera-up
	# and north-up.
	var self_pos := _local_player.global_position
	var screen_fwd := (
		_camera.unproject_position(self_pos - _local_player.global_basis.z)
		- _camera.unproject_position(self_pos)
	)
	_draw_marker(self_pos, COLOR_SELF, ICON_SELF, Vector2.UP.angle_to(screen_fwd))


## Where a gamepad drops the waypoint.
func _draw_crosshair() -> void:
	var center := _dot_overlay.size * 0.5
	for arm: Vector2 in [Vector2.RIGHT * dot_radius * 2.0, Vector2.DOWN * dot_radius * 2.0]:
		_dot_overlay.draw_line(center - arm, center + arm, Color.BLACK, border_width * 3.0)
		_dot_overlay.draw_line(center - arm, center + arm, Color.WHITE, border_width)


## Everything worth navigating to, besides yourself: {pos, color, icon, pin, name}. Shared with
## CompassStrip. Unpinned markers are only drawn while in view.
func get_markers(expanded: bool) -> Array[Dictionary]:
	var markers: Array[Dictionary] = []
	var self_pos := _local_player.global_position
	for racer in get_tree().get_nodes_in_group(UtilsConstants.GROUPS["Racers"]):
		# Ambient traffic isn't something you navigate by, and at 100+ riders plotting it
		# was most of this pass — and most of them pin to the map edge as arrows anyway.
		if racer.is_in_group(UtilsConstants.GROUPS["Traffic"]) or racer == _local_player:
			continue
		var tag := ""
		if racer is PlayerEntity:
			tag = "%s · %dm" % [racer.username, self_pos.distance_to(racer.global_position)]
		markers.append(
			marker(
				racer.global_position,
				COLOR_NPC if racer is NPCRiderEntity else COLOR_PLAYER,
				null,
				true,
				tag
			)
		)

	# Event start circles (local level nodes), garages and gas stations.
	# Only in free roam; a race hides them so its checkpoint marker stands alone.
	if _is_free_roam():
		for circle in get_tree().get_nodes_in_group(UtilsConstants.GROUPS["EventCircles"]):
			markers.append(marker(circle.global_position, COLOR_EVENT, ICON_EVENT, expanded))
		_append_nearest_pinned(
			markers,
			get_tree().get_nodes_in_group(UtilsConstants.GROUPS["FreeRoamActivities"]).filter(
				func(a): return a is GarageActivity
			),
			COLOR_GARAGE,
			ICON_GARAGE,
			expanded
		)
		_append_nearest_pinned(
			markers,
			get_tree().get_nodes_in_group(UtilsConstants.GROUPS["GasStations"]),
			COLOR_GAS_STATION,
			ICON_GAS_STATION,
			expanded
		)

	if _gps_route.has_waypoint:
		markers.append(marker(_gps_route.waypoint, COLOR_WAYPOINT, ICON_CHECKPOINT))
	if has_checkpoint:
		markers.append(marker(checkpoint_pos, COLOR_CHECKPOINT, ICON_CHECKPOINT))
	if has_bonus_ramp:
		markers.append(marker(bonus_ramp_pos, COLOR_BONUS_RAMP, ICON_EVENT))
	return markers


static func marker(
	pos: Vector3, color: Color, icon: Texture2D, pin: bool = true, tag: String = ""
) -> Dictionary:
	return {"pos": pos, "color": color, "icon": icon, "pin": pin, "name": tag}


## Off the corner map they'd crowd its edge, so only the nearest keeps a pointer there.
func _append_nearest_pinned(
	markers: Array[Dictionary], nodes: Array, color: Color, icon: Texture2D, expanded: bool
) -> void:
	var self_pos := _local_player.global_position
	var nearest: Node3D = null
	for node in nodes:
		if (
			nearest == null
			or self_pos.distance_squared_to(node.global_position)
			< self_pos.distance_squared_to(nearest.global_position)
		):
			nearest = node
	for node in nodes:
		markers.append(marker(node.global_position, color, icon, expanded or node == nearest))


## Plot a world position onto the overlay: clamp off-map points to the edge box
## with an outward pointer, then draw the bordered blip. Unpinned points are just
## skipped off-map. Returns where the blip landed (Vector2.INF if skipped).
func _draw_marker(
	world_pos: Vector3,
	color: Color,
	icon: Texture2D = null,
	angle: float = 0.0,
	pin: bool = true
) -> Vector2:
	var radius := blip_radius(icon)
	var center := _dot_overlay.size * 0.5
	# Inset the clamp box so a pinned blip + border + arrow stays fully on-screen.
	var half := center - Vector2.ONE * (radius + arrow_size)
	# unproject gives SubViewport pixels; the overlay is sized 1:1 over it.
	var pos := _camera.unproject_position(world_pos)
	var offset := pos - center
	if absf(offset.x) > half.x or absf(offset.y) > half.y:
		if !pin:
			return Vector2.INF
		# Off-map: clamp onto the edge box along the ray from center, then
		# add an outward pointer toward the real position.
		var t := 1.0
		if absf(offset.x) > 0.001:
			t = minf(t, half.x / absf(offset.x))
		if absf(offset.y) > 0.001:
			t = minf(t, half.y / absf(offset.y))
		pos = center + offset * t
		draw_edge_arrow(_dot_overlay, pos, offset.normalized(), radius, color)
	draw_blip(_dot_overlay, pos, color, icon, angle)
	return pos


## A rider's name above their blip, kept inside `canvas`.
func draw_name_tag(canvas: Control, text: String, pos: Vector2) -> void:
	var font := canvas.get_theme_font("font", &"Label")
	var width := (
		font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_TAG_FONT_SIZE).x
	)
	var lift := blip_radius(null) + font.get_descent(NAME_TAG_FONT_SIZE)
	var baseline := (pos - Vector2(width * 0.5, lift)).clamp(
		Vector2(0.0, font.get_ascent(NAME_TAG_FONT_SIZE)), canvas.size - Vector2(width, 0.0)
	)
	canvas.draw_string_outline(
		font,
		baseline,
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		NAME_TAG_FONT_SIZE,
		canvas.get_theme_constant("outline_size", &"Label"),
		canvas.get_theme_color("font_outline_color", &"Label")
	)
	canvas.draw_string(
		font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_TAG_FONT_SIZE, COLOR_NAME_TAG
	)


## Outer radius, black ring included.
func blip_radius(icon: Texture2D) -> float:
	if icon == null:
		return dot_radius + border_width
	return (full_icon_size if _expanded else icon_size) * 0.5


## A dot, or a pin: black glyph on a `color` disc, ringed white then black so it reads on
## both dark and light ground.
func draw_blip(
	canvas: CanvasItem, pos: Vector2, color: Color, icon: Texture2D = null, angle: float = 0.0
) -> void:
	var radius := blip_radius(icon)
	canvas.draw_circle(pos, radius, Color.BLACK)
	if icon == null:
		canvas.draw_circle(pos, dot_radius, color)
		return
	canvas.draw_circle(pos, radius - border_width, Color.WHITE)
	var disc := radius - border_width * 2.0
	canvas.draw_circle(pos, disc, color)
	# The icons pad their glyph, so a rect the disc's size still fits inside it.
	canvas.draw_set_transform(pos, angle)
	canvas.draw_texture_rect(
		icon, Rect2(Vector2.ONE * -disc, Vector2.ONE * disc * 2.0), false, Color.BLACK
	)
	canvas.draw_set_transform(Vector2.ZERO)


func draw_edge_arrow(
	canvas: CanvasItem, pos: Vector2, dir: Vector2, radius: float, color: Color
) -> void:
	var perp := Vector2(-dir.y, dir.x)
	var base := pos + dir * radius
	var tip := base + dir * arrow_size
	canvas.draw_colored_polygon(
		PackedVector2Array([tip, base + perp * arrow_size, base - perp * arrow_size]), color
	)


## Server -> owning client: set (or clear) the local racer's next-checkpoint
## marker. Sent each frame while racing by the race gamemodes.
@rpc("authority", "call_local", "unreliable")
func rpc_set_checkpoint(pos: Vector3, has_target: bool, is_guide: bool) -> void:
	checkpoint_pos = pos
	has_checkpoint = has_target
	checkpoint_is_guide = is_guide

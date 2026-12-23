extends Node3D
## Marketing key-art studio. F6 freezes a TrickDemo wheelie over Stunt City, renders separate layers
## to out_dir/layers/ and quits: two backgrounds, the rider (every `poses` x `angles`, transparent,
## plus its glow), halo, vignette and logo. layout.json places them for every FORMATS entry, and
## contact_sheet.png previews that layout (one row per rider variant) at Steam's display sizes.
## Photoshop: build_psds.jsx turns layout.json into layered PSDs, export_pngs.jsx flattens them.
## Frame the background by moving SubViewport/Camera3D. StuntCity is key_art_backdrop.tscn: only the
## Stunt City pieces this camera sees, so a new angle needs the missing pieces copied from the level.
## Lighting is the level's: StuntCity's environment and sun match stunt_city.tscn, so keep them in
## step and add no studio lights. The sun is LIGHT_ONLY and MoonLight SKY_ONLY, so placing the moon
## never backlights the rider.

@export var bike_definition: BikeSkinDefinition
@export var bike_colors: ColorMod
@export var character_definition: CharacterSkinDefinition
## Per-slot overrides, TRANSPARENT skips (same as CharacterSkinDefinition.colors).
@export var character_colors: Array[Color] = []
## Rider poses to render, each from every angle.
@export var poses: Array[TrickController.Trick] = [
	TrickController.Trick.HIGH_CHAIR, TrickController.Trick.WHEELIE_SITTING
]
## Rider camera angles by name: (yaw from the bike's nose, pitch; negative looks up), degrees.
@export var angles: Dictionary[String, Vector2] = {
	"front_left": Vector2(40, -8),
	"front_right": Vector2(-40, -8),
	"side": Vector2(90, -4),
}
## Run time to freeze at.
@export var freeze_time: float = 2.0
## Bike centre above the rig origin, along the rig's up.
@export var subject_height: float = 0.7
## Half-width of what the rider camera sees, in metres. Raise it if a pose gets cut off.
@export var subject_radius: float = 2.0
@export var subject_distance: float = 5.0
## Background render size.
@export var master_size := Vector2i(6144, 3072)
## How far each format zooms into the background past just covering it.
@export var background_zoom: float = 1.4
## night_sky.gdshader uniforms to override for the shoot (keep the Stunt City palette).
@export var sky_overrides: Dictionary = {}
## Moon position relative to the rider, in degrees of camera right / up.
@export var moon_offset_deg := Vector2(5, 7)
## Soft light behind the rider that lifts them off the background.
@export var halo_color: Color = UtilsConstants.UI_BLUE
@export var logo: Texture2D
@export_dir var out_dir: String = "res://resources/img/marketing/key_art"

const STEAM_BG := Color("1b2838")
## Preview renders at master_size / this; only captures pay for full res.
const PREVIEW_DIVISOR := 4
const SIMPLE_SKY := {"cloud_coverage_min": 0.0, "cloud_coverage_max": 0.0}
## Fixed layer sizes, so a re-render drops into an existing PSD without changing scale.
const SUBJECT_RENDER_PX := 4096
const SUBJECT_PX := 2048
const GLOW_PX := 1024
const RADIAL_PX := 256
## Rider layers are this much wider than the rider, leaving room for the glow.
const GLOW_ROOM := 1.25
## Simulated time for a pose to settle, and the steps it's ticked in.
const POSE_SECS := 0.8
const POSE_STEPS := 16
const HALO_SCALE := 1.2
const HALO_OPACITY := 0.6
## Edge darkening: starts at VIGNETTE_START of the way to the edge midpoints, VIGNETTE_STRENGTH at
## the corners.
const VIGNETTE_START := 0.4
const VIGNETTE_STRENGTH := 0.85
## "sheet": contact-sheet sizes (Steam display sizes). "layout" overrides the aspect-based one;
## "hero" centres the rider and leaves the logo off.
const FORMATS := [
	{"name": "store_capsule_header", "size": Vector2i(920, 430), "sheet": [Vector2i(460, 215)]},
	{
		"name": "store_capsule_small",
		"size": Vector2i(462, 174),
		"sheet": [Vector2i(231, 87), Vector2i(184, 69), Vector2i(120, 45)],
		"layout": "small",
	},
	{"name": "store_capsule_main", "size": Vector2i(1232, 706), "sheet": [Vector2i(616, 353)]},
	{"name": "store_capsule_vertical", "size": Vector2i(748, 896), "sheet": [Vector2i(374, 448)]},
	{"name": "library_capsule", "size": Vector2i(600, 900), "sheet": [Vector2i(300, 450)]},
	# Steam lays the library logo over the hero.
	{"name": "library_hero", "size": Vector2i(3840, 1240), "layout": "hero"},
	{"name": "event_cover", "size": Vector2i(800, 450)},
	{"name": "event_header", "size": Vector2i(1920, 622)},
	{"name": "social_16x9", "size": Vector2i(1920, 1080)},
	{"name": "social_1x1", "size": Vector2i(1080, 1080)},
	{"name": "social_4x5", "size": Vector2i(1080, 1350)},
	{"name": "social_9x16", "size": Vector2i(1080, 1920)},
	{"name": "itch_cover", "size": Vector2i(630, 500)},
]

@onready var _viewport: SubViewport = %SubViewport
@onready var _camera: Camera3D = %Camera3D
@onready var _preview: TextureRect = %Preview
@onready var _city: Node3D = $StuntCity
@onready var _env: WorldEnvironment = $StuntCity/WorldEnvironment
@onready var _demo: TrickDemo = $TrickDemoLevel/%TrickDemo
@onready var _anims: AnimationPlayer = $TrickDemoLevel/%DemoAnims
@onready var _rig: Node3D = $TrickDemoLevel/%Rig
@onready var _rider: RiderVisual = $TrickDemoLevel/%RiderVisual
@onready var _moon_light: DirectionalLight3D = %MoonLight

## Layer images by file name, as saved to layers/.
var _layers := {}
var _sky_mat: ShaderMaterial
## SIMPLE_SKY's uniforms as the full background has them.
var _full_sky := {}
var _frozen := false


func _ready() -> void:
	# Runtime edits of shared resources never reach disk, so the game's sky is safe.
	_sky_mat = _env.environment.sky.sky_material as ShaderMaterial
	for uniform: String in sky_overrides:
		_sky_mat.set_shader_parameter(uniform, sky_overrides[uniform])
	for uniform: String in SIMPLE_SKY:
		_full_sky[uniform] = _sky_mat.get_shader_parameter(uniform)

	_viewport.size = master_size / PREVIEW_DIVISOR
	_preview.texture = _viewport.get_texture()

	var bike := bike_definition.duplicate() as BikeSkinDefinition
	var mods: Array[BikeMod] = [bike_colors]
	bike.mods = mods
	var character := character_definition.duplicate() as CharacterSkinDefinition
	character.colors = character_colors
	_demo.show_rider(bike, character)
	_demo.play(TrickController.Trick.WHEELIE_SITTING, TrickController.TrickState.WHEELIE)


func _process(_delta: float) -> void:
	if _frozen or _anims.current_animation_position < freeze_time:
		return
	_anims.pause()
	_anims.seek(freeze_time, true)
	_frozen = true
	_capture()


func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir.path_join("layers")))
	var center := _rig.global_position + _rig.global_basis.y * subject_height
	var moon_px := await _render_backgrounds(center)
	var variants := await _render_riders(center)

	_save_layer("vignette", _make_radial(Color.BLACK, VIGNETTE_START, Vector2.ONE.length(), VIGNETTE_STRENGTH))
	_save_layer("halo", _make_radial(halo_color, 1.0, 0.0, HALO_OPACITY))
	var logo_img := logo.get_image()
	logo_img.decompress()
	logo_img.convert(Image.FORMAT_RGBA8)
	_save_layer("logo", logo_img.get_region(logo_img.get_used_rect()))

	_save_layout(variants, moon_px)
	var sheet_path := out_dir.path_join("contact_sheet.png")
	_contact_sheet(variants, moon_px).save_png(ProjectSettings.globalize_path(sheet_path))
	DebugUtils.DebugMsg("Key art written to %s" % ProjectSettings.globalize_path(out_dir))
	get_tree().quit()


## Full and cloudless sky with the rider hidden. Returns the moon's pixel position in them.
func _render_backgrounds(center: Vector3) -> Vector2:
	# Before unprojecting: pixel coords come from the viewport's current size.
	_viewport.size = master_size
	var cam_basis := _camera.global_basis
	var moon_dir := (center - _camera.global_position).normalized()
	moon_dir = moon_dir.rotated(cam_basis.y, deg_to_rad(-moon_offset_deg.x))
	moon_dir = moon_dir.rotated(cam_basis.x, deg_to_rad(moon_offset_deg.y))
	# Sky shaders put the moon along the light's +Z.
	_moon_light.global_basis = Basis.looking_at(-moon_dir)
	var moon_px := _camera.unproject_position(_camera.global_position + moon_dir * 100.0)

	_rig.visible = false
	var skies := {"background": _full_sky, "background_simple": SIMPLE_SKY}
	for layer: String in skies:
		for uniform: String in skies[layer]:
			_sky_mat.set_shader_parameter(uniform, skies[layer][uniform])
		var img := await _render()
		img.convert(Image.FORMAT_RGB8)
		_save_layer(layer, img)
	# The rider reflects the sky, so give it the level's clouds back.
	for uniform: String in _full_sky:
		_sky_mat.set_shader_parameter(uniform, _full_sky[uniform])
	_rig.visible = true
	return moon_px


## Every pose from every angle, with the scenery gone. Returns the variant names.
func _render_riders(center: Vector3) -> Array[String]:
	for child in _city.get_children():
		if child is Node3D and not child is Light3D:
			child.visible = false
	var env := _env.environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_enabled = false
	_viewport.size = Vector2i(SUBJECT_RENDER_PX, SUBJECT_RENDER_PX)
	_camera.fov = rad_to_deg(2.0 * atan(subject_radius / subject_distance))

	var variants: Array[String] = []
	for pose in poses:
		_pose_rider(pose)
		for angle: String in angles:
			_aim_rider_camera(center, angles[angle])
			var variant := "%s_%s" % [TrickController.trick_to_str(pose).to_lower(), angle]
			await _render_rider(variant)
			variants.append(variant)
	return variants


## The demo stops ticking the rider while its run is paused, so tick it here.
func _pose_rider(pose: TrickController.Trick) -> void:
	_rider.stop_tricks()
	_rider.start_trick(pose)
	for i in POSE_STEPS:
		_rider.update_tricks(POSE_SECS / POSE_STEPS)


func _aim_rider_camera(center: Vector3, angle: Vector2) -> void:
	var nose := _rig.global_basis.z
	var dir := Vector3(nose.x, 0.0, nose.z).normalized().rotated(Vector3.UP, deg_to_rad(angle.x))
	dir = dir.rotated(dir.cross(Vector3.UP).normalized(), deg_to_rad(angle.y))
	_camera.global_position = center + dir * subject_distance
	_camera.look_at(center)


## Two shots: a clean cutout, and the bloom over black (glow never reaches a transparent alpha).
func _render_rider(variant: String) -> void:
	var env := _env.environment
	env.glow_enabled = false
	_viewport.transparent_bg = true
	var cutout := await _render()
	env.glow_enabled = true
	_viewport.transparent_bg = false
	var glow := await _render()

	cutout.convert(Image.FORMAT_RGBA8)
	glow.convert(Image.FORMAT_RGBA8)
	var used := cutout.get_used_rect()
	var side := ceili(maxi(used.size.x, used.size.y) * GLOW_ROOM)
	var crop := Rect2i(used.get_center() - Vector2i(side, side) / 2, Vector2i(side, side))
	cutout = cutout.get_region(crop)
	cutout.resize(SUBJECT_PX, SUBJECT_PX, Image.INTERPOLATE_LANCZOS)
	glow = glow.get_region(crop)
	glow.resize(GLOW_PX, GLOW_PX, Image.INTERPOLATE_LANCZOS)
	_black_to_alpha(glow)
	_save_layer("rider_" + variant, cutout)
	_save_layer("glow_" + variant, glow)


func _render() -> Image:
	# Frames for the pose and camera changes to draw, the last one to read back.
	for i in 3:
		await RenderingServer.frame_post_draw
	return _viewport.get_texture().get_image()


## Light on black becomes the same light on transparency, so it works as a Normal layer.
func _black_to_alpha(img: Image) -> void:
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var alpha := maxf(c.r, maxf(c.g, c.b))
			if alpha > 0.0:
				img.set_pixel(x, y, Color(c.r / alpha, c.g / alpha, c.b / alpha, alpha))
			else:
				img.set_pixel(x, y, Color.TRANSPARENT)


## Radial fade from 0 alpha at `from` to `opacity` at `to`, where 1 is the edge midpoints.
func _make_radial(color: Color, from: float, to: float, opacity: float) -> Image:
	var img := Image.create_empty(RADIAL_PX, RADIAL_PX, false, Image.FORMAT_RGBA8)
	for y in RADIAL_PX:
		for x in RADIAL_PX:
			var dist := ((Vector2(x, y) + Vector2(0.5, 0.5)) / RADIAL_PX * 2.0 - Vector2.ONE).length()
			img.set_pixel(x, y, Color(color, smoothstep(from, to, dist) * opacity))
	return img


func _save_layer(layer: String, img: Image) -> void:
	var file := layer + ".png"
	_layers[file] = img
	img.save_png(ProjectSettings.globalize_path(out_dir.path_join("layers").path_join(file)))


## Where the rider and logo go: logo top left of the rider on wide formats, above them on tall.
## An empty logo rect means no logo.
func _layout(size: Vector2i, layout: String) -> Dictionary:
	var canvas := Vector2(size)
	var logo_img: Image = _layers["logo.png"]
	var logo_aspect := float(logo_img.get_width()) / logo_img.get_height()
	var side: float
	var rider_at: Vector2
	var logo_w := 0.0
	var logo_at := Vector2.ZERO
	if layout == "small":
		side = 1.1 * canvas.y
		rider_at = Vector2(0.85, 0.5)
		logo_w = 0.68 * canvas.x
		logo_at = Vector2(0.36, 0.5)
	elif layout == "hero":
		side = 0.95 * canvas.y
		rider_at = Vector2(0.5, 0.5)
	elif canvas.x / canvas.y >= 1.4:
		side = 0.95 * canvas.y
		rider_at = Vector2(0.74, 0.52)
		logo_w = minf(0.52 * canvas.x, 0.3 * canvas.y * logo_aspect)
		logo_at = Vector2(0.3, 0.25)
	else:
		side = minf(0.95 * canvas.x, 0.68 * canvas.y)
		rider_at = Vector2(0.5, 0.63)
		logo_w = minf(0.9 * canvas.x, 0.24 * canvas.y * logo_aspect)
		logo_at = Vector2(0.5, 0.16)
	var logo_size := Vector2(logo_w, logo_w / logo_aspect)
	return {
		"rider": Rect2(canvas * rider_at - Vector2(side, side) / 2.0, Vector2(side, side)),
		"logo": Rect2(canvas * logo_at - logo_size / 2.0, logo_size),
	}


## Bottom-to-top layers of one format, with rider variant `shown` visible.
func _format_layers(format: Dictionary, variants: Array[String], moon_px: Vector2, shown: int) -> Array:
	var canvas := Vector2(format.size)
	var lay := _layout(format.size, format.get("layout", ""))
	var rider: Rect2 = lay.rider
	# Cover the canvas, with the moon behind the rider as far as the edges allow.
	var master := Vector2(master_size)
	var bg_scale := maxf(canvas.x / master.x, canvas.y / master.y) * background_zoom
	var bg_size := master * bg_scale
	var bg_at := (rider.get_center() - moon_px * bg_scale).clamp(canvas - bg_size, Vector2.ZERO)
	var bg := Rect2(bg_at, bg_size)

	var layers := [
		_layer("background", bg),
		_layer("background_simple", bg, false),
		_layer("vignette", Rect2(Vector2.ZERO, canvas)),
		_layer("halo", rider.grow(rider.size.x * (HALO_SCALE - 1.0) / 2.0)),
	]
	for i in variants.size():
		layers.append(_layer("glow_" + variants[i], rider, i == shown, variants[i]))
		layers.append(_layer("rider_" + variants[i], rider, i == shown, variants[i]))
	var logo_rect: Rect2 = lay.logo
	if logo_rect.has_area():
		layers.append(_layer("logo", logo_rect))
	return layers


func _layer(layer: String, rect: Rect2, on := true, group := "") -> Dictionary:
	return {
		"name": layer,
		"file": layer + ".png",
		"x": roundi(rect.position.x),
		"y": roundi(rect.position.y),
		"w": roundi(rect.size.x),
		"h": roundi(rect.size.y),
		"visible": on,
		"group": group,
	}


func _save_layout(variants: Array[String], moon_px: Vector2) -> void:
	var formats := []
	for format: Dictionary in FORMATS:
		var size: Vector2i = format.size
		var layers := _format_layers(format, variants, moon_px, 0)
		formats.append({"name": format.name, "w": size.x, "h": size.y, "layers": layers})
	var file := FileAccess.open(out_dir.path_join("layout.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"formats": formats}, "\t"))


## Flattens the visible layers the way Photoshop will show them.
func _compose(size: Vector2i, layers: Array) -> Image:
	var out := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	for layer: Dictionary in layers:
		if not layer.visible:
			continue
		var img: Image = _layers[layer.file]
		var rect := Rect2(layer.x, layer.y, layer.w, layer.h)
		var shown := rect.intersection(Rect2(Vector2.ZERO, size))
		var to_source := Vector2(img.get_size()) / rect.size
		var source := Rect2((shown.position - rect.position) * to_source, shown.size * to_source)
		var part := img.get_region(Rect2i(source))
		part.convert(Image.FORMAT_RGBA8)
		part.resize(roundi(shown.size.x), roundi(shown.size.y), Image.INTERPOLATE_LANCZOS)
		out.blend_rect(part, Rect2i(Vector2i.ZERO, part.get_size()), Vector2i(shown.position))
	out.convert(Image.FORMAT_RGB8)
	return out


## One row per rider variant of every format's "sheet" sizes, on Steam's page background.
func _contact_sheet(variants: Array[String], moon_px: Vector2) -> Image:
	const GAP := 24
	var rows: Array = []
	for i in variants.size():
		var row: Array[Image] = []
		for format: Dictionary in FORMATS:
			if not format.has("sheet"):
				continue
			var shot := _compose(format.size, _format_layers(format, variants, moon_px, i))
			for sheet_size: Vector2i in format.sheet:
				var thumb := shot.duplicate() as Image
				thumb.resize(sheet_size.x, sheet_size.y, Image.INTERPOLATE_LANCZOS)
				row.append(thumb)
		rows.append(row)

	var width := GAP
	var row_h := 0
	for thumb: Image in rows[0]:
		width += thumb.get_width() + GAP
		row_h = maxi(row_h, thumb.get_height())
	var sheet := Image.create_empty(width, GAP + rows.size() * (row_h + GAP), false, Image.FORMAT_RGB8)
	sheet.fill(STEAM_BG)
	var y := GAP
	for row: Array in rows:
		var x := GAP
		for thumb in row:
			sheet.blit_rect(thumb, Rect2i(Vector2i.ZERO, thumb.get_size()), Vector2i(x, y))
			x += thumb.get_width() + GAP
		y += row_h + GAP
	return sheet

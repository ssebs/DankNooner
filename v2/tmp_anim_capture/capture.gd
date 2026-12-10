extends Node3D
# TEMP: renders each trick anim on a static RiderVisual into a contact sheet. Delete when done.

const DT := 1.0 / 30.0
var STEP := 2
var COLS := 8
var THUMB := Vector2i(320, 240)
const OUT := "C:/Users/ssebs/AppData/Local/Temp/claude/s/818765881216/scratchpad/sheets/"
const T := TrickController.Trick
# [trick, hold seconds (0 = one-shot)]
var jobs := [
	[T.HEEL_CLICKER, 0.0], [T.HIGH_CHAIR, 0.8], [T.TWO_LEFT_FEET, 0.0], [T.KICKFLIP, 0.0],
	[T.HEELFLIP, 0.0], [T.BS_SHUVIT, 0.0], [T.TRE_FLIP, 0.0], [T.BUNNY_HOP, 0.0],
	[T.SPREAD_EAGLE, 0.0], [T.SUPERMAN, 0.0], [T.T_POSE, 0.8], [T.KNEE_KNOCKER, 0.8], [T.SPREAD_EM_WHEELIE, 0.8],
]
var cam_pos: Vector3
var _view: String

@onready var _demo: TrickDemo = $TrickDemoLevel/%TrickDemo
@onready var _anims: AnimationPlayer = $TrickDemoLevel/%DemoAnims
@onready var _rig: Node3D = $TrickDemoLevel/%Rig
@onready var _rider: RiderVisual = $TrickDemoLevel/%RiderVisual
@onready var _cam: Camera3D = $Cam


func _ready() -> void:
	# args: <view> [trick names...]; views: front, side, close (3/4 front), closeside, top
	var args := OS.get_cmdline_user_args()
	var views := {"front": Vector3(2.6, 1.7, -2.4), "side": Vector3(-4.0, 1.4, 0.0),
		"close": Vector3(2.0, 1.6, 1.4), "closeside": Vector3(2.8, 1.4, 0.0), "top": Vector3(0.4, 3.4, 1.6)}
	_view = args[0] if args.size() > 0 else "front"
	if "big" in args:
		STEP = 6
		COLS = 4
		THUMB = Vector2i(640, 480)
	cam_pos = views.get(_view, views["front"])
	if args.size() > 1:
		jobs = jobs.filter(func(j): return String(TrickController.trick_to_str(j[0])).to_lower() in args.slice(1))
	DirAccess.make_dir_recursive_absolute(OUT)
	_demo.show_rider(load("res://resources/bikes/skins/sport_default_skin_definition.tres"), load("res://resources/player/skins/squid_default_skin_definition.tres"))
	_anims.stop()
	_rig.position = Vector3.ZERO
	_rig.rotation = Vector3.ZERO
	_cam.position = _rig.global_position + cam_pos
	_cam.look_at(_rig.global_position + Vector3(0, 1.3, 0.1))
	_cam.make_current()
	await get_tree().process_frame
	await get_tree().process_frame
	if _view == "poses":
		await _poses(args[1], Array(args.slice(2)).map(func(x): return float(x)), views)
		get_tree().quit()
		return
	for job in jobs:
		await _run(job[0], job[1])
	get_tree().quit()


func _run(trick: TrickController.Trick, hold: float) -> void:
	_rider.stop_tricks()
	for i in 4:
		_rider.update_tricks(DT)
		await RenderingServer.frame_post_draw
	var anim_name := String(TrickController.trick_to_str(trick)).to_lower()
	var entry_len: float = _rider._tricks._by_trick[trick].anim.length
	var total := 0.2 + entry_len + hold + (entry_len if hold > 0.0 else 0.0) + 0.45
	var frames: Array[Image] = []
	var f := 0
	var started := false
	var ended := false
	while f * DT < total:
		var t := f * DT
		if not started and t >= 0.2:
			started = true
			_rider.start_trick(trick)
		if hold > 0.0 and not ended and t >= 0.2 + entry_len + hold:
			ended = true
			_rider.end_trick(trick)
		_rider.update_tricks(DT)
		await RenderingServer.frame_post_draw
		if f % STEP == 0:
			var img := get_viewport().get_texture().get_image()
			img.resize(THUMB.x, THUMB.y, Image.INTERPOLATE_BILINEAR)
			frames.append(img)
		f += 1
	var rows := ceili(frames.size() / float(COLS))
	var sheet := Image.create(THUMB.x * COLS, THUMB.y * rows, false, frames[0].get_format())
	for i in frames.size():
		sheet.blit_rect(frames[i], Rect2i(Vector2i.ZERO, THUMB), Vector2i(i % COLS, i / COLS) * THUMB)
	var suffix := "_" + _view + ("_big" if COLS == 4 else "")
	sheet.save_png(OUT + anim_name + suffix + ".png")
	print("saved ", anim_name, " frames=", frames.size())


## Rows = times, cols = views. Each cell: trick advanced to time t from rest.
func _poses(trick_name: String, times: Array, views: Dictionary) -> void:
	var trick: TrickController.Trick = jobs.filter(func(j): return String(TrickController.trick_to_str(j[0])).to_lower() == trick_name)[0][0]
	var cams := [views["closeside"], Vector3(2.2, 1.9, 2.2), Vector3(0.0, 1.6, 3.0), Vector3(-2.2, 1.9, 1.2)]
	var cell := Vector2i(400, 400)
	var sheet: Image = null
	for r in times.size():
		_rider.stop_tricks()
		for i in 3:
			_rider.update_tricks(DT)
		_rider.start_trick(trick)
		var t := 0.0
		while t < times[r] - 0.001:
			_rider.update_tricks(DT)
			t += DT
		for c in cams.size():
			_cam.position = _rig.global_position + cams[c] * 0.8
			_cam.look_at(_rig.global_position + Vector3(0, 1.1, 0.1))
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			var side := mini(img.get_width(), img.get_height())
			img = img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))
			img.resize(cell.x, cell.y, Image.INTERPOLATE_BILINEAR)
			if sheet == null:
				sheet = Image.create(cell.x * cams.size(), cell.y * times.size(), false, img.get_format())
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, cell), Vector2i(c, r) * cell)
	sheet.save_png(OUT + trick_name + "_poses.png")
	print("saved poses ", trick_name)

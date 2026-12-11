## Lite rider animation for NPCRiderEntity — seats the rider via its RiderVisual,
## then drives cosmetic lean / wheelie pitch / flips on VisualRoot, plays the bot's trick anims
## through RiderVisual, and ragdolls the rider on a crash. No netfox. Runs locally on every
## peer — it derives purely from the synced transform, npc_state and trick_controller.current_trick.
##
## NOTE: unlike the player scene, IKTargets is a CHILD of VisualRoot here, so
## the markers lean/pitch together with the bike — the rider stays glued on.
class_name NPCAnimationController extends Node

@export var npc: NPCRiderEntity
@export var max_lean_angle_deg: float = 30.0
## How much yaw rate (rad/s) maps to lean angle.
@export var lean_per_yaw_rate: float = 0.5
@export var wheelie_pitch_deg: float = 35.0
@export var crash_roll_deg: float = 80.0
## Cars flip onto their roof instead of falling on their side.
@export var car_crash_roll_deg: float = 180.0
@export var rotation_blend_speed: float = 6.0
## Past this distance from the active camera the rider's rig stops updating — limb IK is
## cosmetic, so a distant rider holding its last pose reads fine. The bike keeps driving,
## colliding and syncing; only the skeleton work stops, which is why this is safe during
## races where culling the simulation would not be. Same idea as the VisibleOnScreenEnabler3D
## approach in the Godot 3D perf docs, by distance so it doesn't pop as the camera swings.
@export var rig_cull_distance: float = 60.0
## How often the distance check runs. It's cheap, but there's no reason to do it per tick.
@export var rig_cull_check_interval: float = 0.5

const MAX_CLIMB_PITCH: float = deg_to_rad(60.0)

## Item anims, under the same names as AnimationController's so ItemManager / SpawnManager can call
## either rider's animation_controller. The anims themselves live on RiderVisual.
var shotgun_held: bool:
	get:
		return npc.visual_root.shotgun_held
	set(value):
		npc.visual_root.shotgun_held = value

var _initialized: bool = false
var _was_crashed: bool = false
var _prev_yaw: float = 0.0
var _yaw_rate: float = 0.0
var _prev_pos: Vector3
## Pitch (rad) of the rider's travel, + = climbing. The synced pose is yaw-only, so without it a bot
## rides up a ramp and flies off it dead level.
var _climb: float = 0.0
## VisualRoot pitch before the flip spin is added on top.
var _pitch: float = 0.0
## The trick RiderVisual is playing, and how far into it (s) — a flip spins over FLIP_SECS.
var _shown_trick: TrickController.Trick = TrickController.Trick.NONE
var _trick_time: float = 0.0

## Rig LOD state — see rig_cull_distance.
var _ik_ctrl: IKController
var _rig_active: bool = true
var _rig_next_check_ms: int = 0


## Called from NPCRiderEntity._ready after skins are applied. Same sequence as
## PlayerEntity._init_ik().
func initialize() -> void:
	_prev_yaw = npc.rotation.y
	_initialized = true
	# A car has no rider to seat
	if npc.vehicle_type == NPCRiderEntity.VehicleType.CAR:
		return
	_ik_ctrl = npc.character_skin.ik_controller
	npc.visual_root.seat()


func _physics_process(delta: float):
	if !_initialized:
		return
	var t := Time.get_ticks_usec()  # PROF: temp
	# A car has no rig to pose and doesn't lean: it pitches with the road and flips when it crashes
	if npc.vehicle_type == NPCRiderEntity.VehicleType.CAR:
		_update_climb(delta)
		_apply_car_flip(delta)
		DebugUtils.Prof("npc.anim", t)  # PROF: temp
		return
	var crashed := npc.npc_state == NPCRiderEntity.NPCState.CRASHED
	if crashed != _was_crashed:
		_was_crashed = crashed
		if crashed:
			_start_ragdoll()
		else:
			_stop_ragdoll()
	# The ragdoll owns the rig until the respawn
	if !crashed:
		_update_trick(delta)
		_update_rig_lod()
		# Lean/pitch stays on at any distance — it's two lerps on one node, and a bike that
		# stops leaning through corners is obvious in a way a frozen wrist isn't.
		if _rig_active:
			if npc.visual_root.is_animating():
				npc.visual_root.update_tricks(delta)
			else:
				npc.visual_root.sync_targets()
	_update_yaw_rate(delta)
	_update_climb(delta)
	_apply_visual_root_rotation(delta)
	DebugUtils.Prof("npc.anim", t)  # PROF: temp


## Toggle the cosmetic rider rig by distance from the active camera. Runs on every peer
## against its own view — the rig is local cosmetics, nothing here is synced or authoritative.
##
## Note this cuts Process time as much as Physics: Skeleton3D runs its modifiers (the
## FABRIK3D solve) on the idle callback by default, so switching the modifier off lands in
## a different budget than the target writes below.
func _update_rig_lod() -> void:
	var now := Time.get_ticks_msec()
	if now < _rig_next_check_ms:
		return
	_rig_next_check_ms = now + int(rig_cull_check_interval * 1000.0)

	var cam := get_viewport().get_camera_3d()
	# No camera yet while a level is still loading — leave the rig as it is until there is one.
	if cam == null:
		return
	var active := (
		npc.global_position.distance_squared_to(cam.global_position)
		< rig_cull_distance * rig_cull_distance
	)
	if active == _rig_active:
		return
	_rig_active = active
	# enable_ik/disable_ik already own the modifier + hip-placement flags.
	if active:
		_ik_ctrl.enable_ik()
	else:
		_ik_ctrl.disable_ik()
	_ik_ctrl.set_physics_process(active)


func play_bat_swing(duration: float) -> void:
	npc.visual_root.play_bat_swing(duration)


func play_shotgun_fire(has_hit: bool, hit_pos: Vector3) -> void:
	npc.visual_root.play_shotgun_fire()
	(npc.get_node("%ShotgunTracers") as ShotgunTracers).fire(has_hit, hit_pos)


## Same as the player's crash: the rider drops off the bike under physics, no launch. Item anims
## are dropped like AnimationController.start_ragdoll does, or a mid-swing bat would freeze in view.
func _start_ragdoll() -> void:
	npc.visual_root.stop_tricks()
	_shown_trick = TrickController.Trick.NONE
	npc.character_skin.disable_ik()
	npc.character_skin.start_ragdoll()


## Rebuilding the character resets the bones the ragdoll left off their base pose, like
## PlayerEntity._exit_crash_visuals.
func _stop_ragdoll() -> void:
	npc.character_skin.stop_ragdoll()
	npc.character_skin.apply_definition()
	npc.visual_root.seat()
	# seat() turns IK on, so start from an active rig and let the next check cull a far rider
	_ik_ctrl.set_physics_process(true)
	_rig_active = true
	_rig_next_check_ms = 0


## Follow the synced trick: RiderVisual's anims take the same start / end calls as the player's
## trick_started / trick_ended.
func _update_trick(delta: float) -> void:
	_trick_time += delta
	var trick := npc.trick_controller.current_trick
	if trick == _shown_trick:
		return
	npc.visual_root.end_trick(_shown_trick)
	npc.visual_root.start_trick(trick)
	_shown_trick = trick
	_trick_time = 0.0


## The flip in progress as a pitch (rad), negative = nose up like the wheelie. 0 outside a flip.
func _flip_angle() -> float:
	var direction := 0.0
	match _shown_trick:
		TrickController.Trick.BACKFLIP:
			direction = -1.0
		TrickController.Trick.FRONTFLIP:
			direction = 1.0
	return direction * TAU * minf(_trick_time / NPCTrickController.FLIP_SECS, 1.0)


## From the pose's movement, so it reads the same on clients, which only get position.
func _update_climb(delta: float) -> void:
	var moved := npc.global_position - _prev_pos
	_prev_pos = npc.global_position
	var horizontal := Vector2(moved.x, moved.z).length()
	# Barely moving says nothing about the slope, and a teleport isn't a climb
	var target := _climb
	if horizontal > 0.01 and moved.length() < NPCRiderEntity.NET_SNAP_DISTANCE:
		target = clampf(atan2(moved.y, horizontal), -MAX_CLIMB_PITCH, MAX_CLIMB_PITCH)
	_climb = lerpf(_climb, target, 10.0 * delta)


func _update_yaw_rate(delta: float) -> void:
	var yaw := npc.rotation.y
	var raw_rate := wrapf(yaw - _prev_yaw, -PI, PI) / delta
	_prev_yaw = yaw
	# Smooth — on clients yaw arrives stepwise at network rate.
	_yaw_rate = lerpf(_yaw_rate, raw_rate, 10.0 * delta)


## visual_root.rotation.z = lean, .x = wheelie pitch + climb (negative x pitches the
## front up — same mapping as AnimationController._apply_pitch_ground).
func _apply_visual_root_rotation(delta: float) -> void:
	var target_roll: float = 0.0
	var target_pitch: float = 0.0
	match npc.npc_state:
		NPCRiderEntity.NPCState.CRASHED:
			target_roll = deg_to_rad(crash_roll_deg)
		NPCRiderEntity.NPCState.WHEELIE:
			target_pitch = -deg_to_rad(wheelie_pitch_deg) - _climb
			target_roll = _lean_target()
		_:
			target_pitch = -_climb
			target_roll = _lean_target()

	var vr := npc.visual_root
	var blend := rotation_blend_speed * delta
	vr.rotation.z = lerp_angle(vr.rotation.z, target_roll, blend)
	# The flip goes on top of the eased pitch; easing it would cut the spin short
	_pitch = lerp_angle(_pitch, target_pitch, blend)
	vr.rotation.x = _pitch + _flip_angle()


func _apply_car_flip(delta: float) -> void:
	var crashed := npc.npc_state == NPCRiderEntity.NPCState.CRASHED
	var target_roll := deg_to_rad(car_crash_roll_deg) if crashed else 0.0
	var vr := npc.visual_root
	vr.rotation.z = lerp_angle(vr.rotation.z, target_roll, rotation_blend_speed * delta)
	vr.rotation.x = -_climb
	# Rolling about the base would bury the roof, so lift it as rolling about the hitbox centre would
	vr.position.y = npc.collision_shape_3d.position.y * (1.0 - cos(vr.rotation.z))


func _lean_target() -> float:
	var max_lean := deg_to_rad(max_lean_angle_deg)
	# Turning left (+yaw rate) leans left (-z roll).
	return clampf(-_yaw_rate * lean_per_yaw_rate, -max_lean, max_lean)


func _get_configuration_warnings() -> PackedStringArray:
	var issues := PackedStringArray()
	if npc == null:
		issues.append("npc must not be empty")
	return issues

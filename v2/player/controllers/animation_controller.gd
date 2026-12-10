@tool
## Central API for all rider animation - procedural dynamics, polish animations, and tricks.
class_name AnimationController extends Node

signal state_changed(new_state: RiderState)

enum RiderState {
	RIDING, # Procedural active, IK enabled
	IDLE, # Procedural paused, playing idle anims
	# TRICK,  # IK disabled, skeleton anim playing
	RAGDOLL, # Everything disabled
}

@export var player_entity: PlayerEntity
@export var visual_root: Node3D
@export var character_skin: CharacterSkin
@export var bike_skin: BikeSkin
@export var movement_controller: MovementController
@export var trick_controller: TrickController
@export var input_controller: InputController
@export var ik_anim_player: AnimationPlayer
@export var rider_vfx: RiderVFX

@export_tool_button("Init IK from Bike") var init_ik_btn = _editor_init_ik_from_bike
@export_tool_button("Save Default Pose") var save_pose_btn = _editor_save_default_pose
@export_tool_button("Play Default Pose") var reset_pose_btn = _editor_reset_to_default_pose

const IDLE_TIMEOUT: float = 0.1
const MAX_BUTT_OFFSET := 0.2
## Max chest yaw (deg) when leaning into a turn — chest twists toward turn direction.
const MAX_CHEST_YAW_DEG: float = 30.0
## Slow-turn counterweight: the bike leans away from the turn by this fraction of roll, peaking
## at COUNTER_LEAN_PEAK_SPEED (fades out toward a stop) and blending into a normal lean-in by
## COUNTER_LEAN_END_SPEED.
const COUNTER_LEAN_RATIO: float = 0.6
const COUNTER_LEAN_PEAK_SPEED: float = 2.0
const COUNTER_LEAN_END_SPEED: float = 10.0
## Max chest pitch (deg) when leaning fwd/back. Negate to flip direction.
const MAX_CHEST_LEAN_PITCH_DEG: float = -15.0
## Max chest z shift when leaning fwd/back. Negate to flip direction.
const MAX_CHEST_Z_OFFSET: float = 0.2
## Max butt z shift when leaning fwd/back. Negate to flip direction.
const MAX_BUTT_Z_OFFSET: float = 0.1
## Tank-slapper handlebar shake: Hz, peak bar angle (deg) at the crash angle, bar lerp while shaking.
const SLAPPER_BAR_FREQ: float = 7.0
const SLAPPER_BAR_MAX_DEG: float = 30.0
const SLAPPER_BAR_LERP_SPEED: float = 60.0
## Belly grinds ride a grind spot on the rail instead of the wheels: Vector2i(spot, tilt).
## spot: -1 rear, 1 front, 0 midpoint. tilt: -1 nose down, 1 tail down, 0 level, by
## BELLY_GRIND_TILT_DEG on top of the lean's pitch.
const BELLY_GRIND_TILT_DEG: float = 20.0
const BELLY_GRINDS: Dictionary = {
	TrickController.Trick.SMITH: Vector2i(-1, -1),
	TrickController.Trick.FEEBLE: Vector2i(-1, -1),
	TrickController.Trick.WILLY: Vector2i(1, 1),
	TrickController.Trick.OVER_WILLY: Vector2i(1, 1),
	TrickController.Trick.CROOKED: Vector2i(1, -1),
	TrickController.Trick.OVERCROOK: Vector2i(1, -1),
	TrickController.Trick.BOARDSLIDE: Vector2i(0, 0),
	TrickController.Trick.LIPSLIDE: Vector2i(0, 0),
	TrickController.Trick.SUSKI: Vector2i(-1, 1),
	TrickController.Trick.SALAD: Vector2i(-1, 1),
}
## Their anims pop the rider off the bike already, so the shuvit pose sits them out.
const FLIP_POSE_TRICKS: Array[TrickController.Trick] = [
	TrickController.Trick.KICKFLIP,
	TrickController.Trick.HEELFLIP,
	TrickController.Trick.TRE_FLIP,
	TrickController.Trick.LAZERFLIP,
]

# Animation track paths (relative to visual_root, which is anim root_node).
# Cached as NodePaths so CustomAnimPlayer.find_track lookups are cheap.
const _PATH_VISUAL_ROOT_ROT := ^":rotation"
const _PATH_BUTT_POS := ^"IKTargets/ButtTarget:position"
const _PATH_CHEST_POS := ^"IKTargets/ChestTarget:position"
const _PATH_CHEST_ROT := ^"IKTargets/ChestTarget:rotation"
const _PATH_HEAD_POS := ^"IKTargets/HeadTarget:position"
const _PATH_HEAD_ROT := ^"IKTargets/HeadTarget:rotation"
const _PATH_LHAND_POS := ^"IKTargets/LeftHandTarget:position"
const _PATH_LHAND_ROT := ^"IKTargets/LeftHandTarget:rotation"
const _PATH_RHAND_POS := ^"IKTargets/RightHandTarget:position"
const _PATH_RHAND_ROT := ^"IKTargets/RightHandTarget:rotation"
const _PATH_LFOOT_POS := ^"IKTargets/LeftFootTarget:position"
const _PATH_LFOOT_ROT := ^"IKTargets/LeftFootTarget:rotation"
const _PATH_RFOOT_POS := ^"IKTargets/RightFootTarget:position"
const _PATH_RFOOT_ROT := ^"IKTargets/RightFootTarget:rotation"
const _PATH_LARM_MAGNET_POS := ^"IKTargets/LeftArmMagnet:position"
const _PATH_LARM_MAGNET_ROT := ^"IKTargets/LeftArmMagnet:rotation"
const _PATH_RARM_MAGNET_POS := ^"IKTargets/RightArmMagnet:position"
const _PATH_RARM_MAGNET_ROT := ^"IKTargets/RightArmMagnet:rotation"
const _PATH_LLEG_MAGNET_POS := ^"IKTargets/LeftLegMagnet:position"
const _PATH_LLEG_MAGNET_ROT := ^"IKTargets/LeftLegMagnet:rotation"
const _PATH_RLEG_MAGNET_POS := ^"IKTargets/RightLegMagnet:position"
const _PATH_RLEG_MAGNET_ROT := ^"IKTargets/RightLegMagnet:rotation"

## Allowlist of track paths handled by the additive pose pipeline. Any track in a played
## animation whose path is NOT in this set is auto-applied raw to its node by
## CustomAnimPlayer.apply_to_nodes — animators can drop new tracks (VFX emitting flags,
## particle positions, materials, etc.) without touching this file.
## shotgun_fire is 0.2s — the default fade-in would swallow the recoil.
const _SHOTGUN_FIRE_FADE_SPEED := 20.0

const _POSE_PIPELINE_PATHS := {
	_PATH_VISUAL_ROOT_ROT: true,
	_PATH_BUTT_POS: true,
	_PATH_CHEST_POS: true,
	_PATH_CHEST_ROT: true,
	_PATH_HEAD_POS: true,
	_PATH_HEAD_ROT: true,
	_PATH_LHAND_POS: true,
	_PATH_LHAND_ROT: true,
	_PATH_RHAND_POS: true,
	_PATH_RHAND_ROT: true,
	_PATH_LFOOT_POS: true,
	_PATH_LFOOT_ROT: true,
	_PATH_RFOOT_POS: true,
	_PATH_RFOOT_ROT: true,
	_PATH_LARM_MAGNET_POS: true,
	_PATH_LARM_MAGNET_ROT: true,
	_PATH_RARM_MAGNET_POS: true,
	_PATH_RARM_MAGNET_ROT: true,
	_PATH_LLEG_MAGNET_POS: true,
	_PATH_LLEG_MAGNET_ROT: true,
	_PATH_RLEG_MAGNET_POS: true,
	_PATH_RLEG_MAGNET_ROT: true,
}

## Shotgun pickup held: equip pose holds while true, reverses to hidden when cleared. Set on every
## peer by ItemManager; outlives a crash so the next riding frame re-equips.
var shotgun_held: bool = false
var current_state: RiderState = RiderState.RIDING:
	set(value):
		if current_state != value:
			current_state = value
			state_changed.emit(value)

#region Internal State
var _base_butt_pos: Vector3
var _base_chest_pos: Vector3
var _base_chest_rot: Vector3
var _base_head_pos: Vector3
var _base_head_rot: Vector3
var _base_visual_root_position: Vector3
var _base_visual_root_rotation: Vector3
# visual_root's rest transform is structural (scene default), not bike-dependent. Capture it
# once — re-capturing in a later initialize() (e.g. update_skins during a crash/wheelie) would
# bake the displaced live position in as the "base" and permanently offset the bike.
var _visual_root_base_captured: bool = false
var _base_left_arm_magnet_pos: Vector3
var _base_left_arm_magnet_rot: Vector3
var _base_right_arm_magnet_pos: Vector3
var _base_right_arm_magnet_rot: Vector3
var _base_left_leg_magnet_pos: Vector3
var _base_left_leg_magnet_rot: Vector3
var _base_right_leg_magnet_pos: Vector3
var _base_right_leg_magnet_rot: Vector3
var _idle_timer: float = 0.0
var _procedural_enabled: bool = true
var _targets_synced_from_bike: bool = true
# Eases the wheel-contact pivot back in after a flip's airborne suppression releases, so a
# pitched landing rises to its resting pivot offset over a few frames instead of popping there.
var _pivot_blend: float = 1.0
var _pivot_suppressed_last: bool = false
var _slapper_phase: float = 0.0
var _grind_hinge_offset: Vector3 = Vector3.ZERO

# Cached refs (set in initialize)
var _ik_ctrl: IKController
var _bd: BikeSkinDefinition
var _anim_runner: CustomAnimPlayer
var _idle_anim: Animation
var _idle_layer: CustomAnimPlayer.Layer
# Trick anims: to add a trick, append one row to TrickAnimator._build_entries().
var _tricks: TrickAnimator
var _back_up_start_anim: Animation
var _back_up_loop_anim: Animation
var _back_up_start_layer: CustomAnimPlayer.Layer
var _back_up_loop_layer: CustomAnimPlayer.Layer
var _was_reversing: bool = false
# Bat pickup swing (rider pose + %BaseballBat mesh). Looping visual, self-stopped after a few sec.
var _bat_swing_anim: Animation
var _bat_swing_layer: CustomAnimPlayer.Layer
var _shotgun_equip_anim: Animation
var _shotgun_fire_anim: Animation
var _shotgun_equip_layer: CustomAnimPlayer.Layer
# Wheelie cam: reframes the FPS/TPS cam markers while in the balance point. Local only.
var _wheelie_cam_anim: Animation
var _wheelie_cam_layer: CustomAnimPlayer.Layer
var _was_in_balance_point: bool = false
var _shuvit_bs_anim: Animation
var _shuvit_fs_anim: Animation
var _shuvit_layer: CustomAnimPlayer.Layer
## shuv_yaw steps at the tick rate; this chases it per frame (see _update_shuvit_anim).
var _shuv_visual_yaw: float = 0.0

# Proc pose carried between frames (no anim deltas applied). Keeping this separate
# from what gets committed to the nodes prevents anim-delta drift across frames —
# the lerps inside proc need their own continuous state to read from.
var _proc_pose: _RiderPose
## Editor: the mirror_x mod previews, re-placed every frame (see _follow_mod_mirrors).
var _mod_mirrors: Array[Node3D] = []

#endregion


func _ready():
	if Engine.is_editor_hint():
		call_deferred("editor_auto_init")
		return


func _process(delta: float):
	if Engine.is_editor_hint():
		_follow_mod_mirrors()
		# Proxies are owned by the editor / AnimationPlayer — never auto-sync in editor.
		return
	if not _procedural_enabled:
		return

	match current_state:
		RiderState.IDLE:
			_update_idle(delta)
		RiderState.RIDING:
			_update_riding(delta)
		RiderState.RAGDOLL:
			pass


#region Procedural Animation — pose pipeline
## Each frame builds a _RiderPose, runs it through proc → anim deltas → commit.
## Proc/anim never write directly to nodes; only _commit_pose() does.


func _update_idle(delta: float) -> void:
	var pose := _next_proc_pose()
	# Ease wheelie/stoppie pitch back to 0 so the bike settles to ground.
	var blend = clampf(5.0 * delta, 0.0, 1.0)
	pose.visual_root_rot.x = lerp_angle(pose.visual_root_rot.x, 0.0, blend)
	pose.visual_root_rot.x = wrapf(pose.visual_root_rot.x, -PI, PI)

	_apply_riding_common(pose, delta, blend, movement_controller.roll_angle)

	_apply_pivot_offset_to_pose(pose)
	_proc_pose = pose
	var final_pose := pose.duplicate()
	_apply_anim_deltas(final_pose, delta)
	_commit_pose(final_pose)
	_anim_runner.apply_to_nodes(player_entity, _POSE_PIPELINE_PATHS)
	_update_shotgun_anim()
	_update_idle_timer(delta)


func _update_riding(delta: float) -> void:
	var blend := clampf(5.0 * delta, 0.0, 1.0)
	var roll := movement_controller.roll_angle
	var pitch := movement_controller.pitch_angle

	var pose := _next_proc_pose()
	if _targets_synced_from_bike:
		_apply_bike_to_pose(pose)

	# Reversing: handlebars still turn (driven by roll_angle via bike_skin.rotate_steering
	# below) and the body rotates in _steer_calc, but suppress visual lean / chest yaw /
	# weight shift so the bike stays upright.
	var pose_roll := 0.0 if movement_controller.is_reversing else roll
	_apply_riding_common(pose, delta, blend, pose_roll)

	# Only a genuine flip sweeps rot_x through extreme angles, where the wheel-contact-arc pivot
	# would shove visual_root up ~1m at the 90° points (reads as a teleport). Suppress it there
	# and spin around the origin. air_pitch_total resets to 0 on takeoff/landing, so held
	# wheelie/stoppie curb-hops AND the brief floor-bounce on landing keep the normal pivot.
	var suppress_pivot := (
		not movement_controller.is_on_floor
		and movement_controller.air_pitch_total > deg_to_rad(30.0)
	)
	var grind := TrickController.Trick.NONE
	if movement_controller.is_grinding:
		grind = trick_controller.grind_pose_trick()
	var belly_grind := BELLY_GRINDS.has(grind)
	var belly: Vector2i = BELLY_GRINDS.get(grind, Vector2i.ZERO)
	if belly_grind:
		_apply_pitch_ground(pose, blend, pitch + belly.y * deg_to_rad(BELLY_GRIND_TILT_DEG))
	elif not movement_controller.is_on_floor:
		_apply_pitch_air(pose, blend, pitch)
	else:
		_apply_pitch_ground(pose, blend, pitch)

	if suppress_pivot:
		pose.visual_root_pos = _base_visual_root_position
	else:
		# Just released from flip suppression (e.g. landing pitched) — restart the ease so the
		# pivot offset grows in over a few frames instead of popping the rig up in one.
		if _pivot_suppressed_last:
			_pivot_blend = 0.0
		_pivot_blend = minf(_pivot_blend + blend, 1.0)
		_apply_pivot_offset_to_pose(pose)
		pose.visual_root_pos = _base_visual_root_position.lerp(pose.visual_root_pos, _pivot_blend)
	_pivot_suppressed_last = suppress_pivot

	# The rail runs through the body origin, so move the grind spot onto it.
	var hinge_offset := Vector3.ZERO
	if belly_grind:
		var spot := _bd.grind_spot_rear_position.lerp(
			_bd.grind_spot_front_position, (belly.x + 1) * 0.5
		)
		hinge_offset = - (Basis.from_euler(pose.visual_root_rot) * spot) - pose.visual_root_pos
	_grind_hinge_offset = _grind_hinge_offset.lerp(hinge_offset, blend)
	pose.visual_root_pos += _grind_hinge_offset

	# Steering + wheels run direct on bike_skin — they're not part of the rider pose.
	# Reverse inverts roll_angle (so the body rotates the correct way for input), but the
	# handlebars should still visually point in the input direction — un-invert here.
	# Drift keeps roll-driven bars — the slide, not the bike-model turn, sets its heading.
	var bars := roll if movement_controller.is_drifting else _bar_angle(roll)
	var steer_input := bars if _targets_synced_from_bike else 0.0
	if movement_controller.is_reversing:
		steer_input = - steer_input
	# Tank-slapper: bars shake lock-to-lock on their own, harder as the wobble nears the crash angle.
	# Amplitude, not is_wobbling: it's from synced state (valid on remote peers) and steady mid-swing.
	var swing := player_entity.wobble_controller.get_amplitude()
	var bar_lerp := BikeSkin.STEERING_LERP_SPEED
	if swing > WobbleController.WOBBLE_EPS:
		var severity := clampf(swing / deg_to_rad(WobbleController.WOBBLE_CRASH_ANGLE_DEG), 0.0, 1.0)
		_slapper_phase = fmod(_slapper_phase + TAU * SLAPPER_BAR_FREQ * delta, TAU)
		steer_input += sin(_slapper_phase) * deg_to_rad(SLAPPER_BAR_MAX_DEG) * sqrt(severity)
		bar_lerp = SLAPPER_BAR_LERP_SPEED
	bike_skin.rotate_steering(steer_input, delta, bar_lerp)
	# Rear breaks loose in a drift/burnout — spin it by throttle so it keeps lighting up even at 0
	# road speed (a standstill burnout), where the road-speed spin would read as stopped.
	var rear_speed := movement_controller.speed
	if movement_controller.is_drifting:
		rear_speed = maxf(absf(rear_speed), input_controller.nfx_throttle * player_entity.bike_definition.max_speed)
	bike_skin.rotate_wheels(movement_controller.speed, rear_speed, delta, trick_controller.is_in_wheelie())
	bike_skin.update_brake_light(maxf(input_controller.nfx_front_brake, input_controller.nfx_rear_brake))

	_update_reverse_anim()
	_update_wheelie_cam_anim()
	_update_shotgun_anim()
	_update_shuvit_anim(delta)

	# Snapshot proc-only state for next frame, then layer anim deltas onto a copy.
	_proc_pose = pose
	var final_pose := pose.duplicate()
	_apply_anim_deltas(final_pose, delta)
	_commit_pose(final_pose)
	_anim_runner.apply_to_nodes(player_entity, _POSE_PIPELINE_PATHS)
	# After the anims, whose flip roll track writes the whole rotation. Euler YXZ, so a flip's roll
	# turns with the spin.
	bike_skin.rotation.y = _shuv_visual_yaw
	bike_skin.pivot_spin()

	_update_idle_timer(delta)


## Returns the proc pose to mutate this frame. Carries proc state across frames so
## lerps are continuous; anim deltas are NOT in here (they're layered after).
## First call seeds from authored defaults / current bike-derived hand-foot positions.
func _next_proc_pose() -> _RiderPose:
	if _proc_pose != null:
		return _proc_pose.duplicate()
	var pose := _RiderPose.new()
	pose.visual_root_pos = _base_visual_root_position
	pose.visual_root_rot = _base_visual_root_rotation
	pose.butt_pos = _base_butt_pos
	pose.chest_pos = _base_chest_pos
	pose.chest_rot = _base_chest_rot
	pose.head_pos = _base_head_pos
	pose.head_rot = _base_head_rot
	pose.left_hand_pos = player_entity.left_hand_target.position
	pose.left_hand_rot = player_entity.left_hand_target.rotation
	pose.right_hand_pos = player_entity.right_hand_target.position
	pose.right_hand_rot = player_entity.right_hand_target.rotation
	pose.left_foot_pos = player_entity.left_foot_target.position
	pose.left_foot_rot = player_entity.left_foot_target.rotation
	pose.right_foot_pos = player_entity.right_foot_target.position
	pose.right_foot_rot = player_entity.right_foot_target.rotation
	return pose


## Compute hand/foot local transforms from BikeSkinDefinition + handlebar/peg parents,
## then convert into IKTargets-parent local space (the marker's parent), so anim deltas
## (which are local) layer cleanly on top.
func _apply_bike_to_pose(pose: _RiderPose) -> void:
	var hb_parent := bike_skin.steering_handlebar_marker.get_parent() as Node3D
	var peg_parent: Node3D = bike_skin
	var def: BikeSkinDefinition = _bd if _bd else bike_skin.skin_definition
	if def == null:
		return

	_set_pose_local_from_bike(
		pose, "left_hand", hb_parent, def.left_hand_position, def.left_hand_rotation
	)
	_set_pose_local_from_bike(
		pose, "right_hand", hb_parent, def.right_hand_position, def.right_hand_rotation
	)
	_set_pose_local_from_bike(
		pose, "left_foot", peg_parent, def.left_foot_position, def.left_foot_rotation
	)
	_set_pose_local_from_bike(
		pose, "right_foot", peg_parent, def.right_foot_position, def.right_foot_rotation
	)


## Helper: write `<key>_pos`/`<key>_rot` on pose, converted from the bike's parent space
## (handlebar parent for hands, bike_skin for feet) into the marker's own parent space.
func _set_pose_local_from_bike(
	pose: _RiderPose, key: String, bike_parent: Node3D, local_pos: Vector3, local_rot: Vector3
) -> void:
	var bike_global := (
		bike_parent.global_transform * Transform3D(Basis.from_euler(local_rot), local_pos)
	)
	# Marker's actual parent — IKTargets node — is what marker.position/.rotation are relative to.
	var marker: Node3D = player_entity.get(key + "_target")
	var marker_parent := marker.get_parent() as Node3D
	var local := marker_parent.global_transform.affine_inverse() * bike_global
	pose.set(key + "_pos", local.origin)
	pose.set(key + "_rot", local.basis.get_euler())


## Lean (Z), chest yaw, butt/chest X+Z weight shift. Reads + writes pose only —
## NEVER touch the live nodes here, they hold post-anim values from last frame.
func _apply_riding_common(pose: _RiderPose, _delta: float, blend: float, roll: float) -> void:
	# Slow-turn counterweight: the bike leans away from the turn and the rider leans in, keeping
	# their combined lean at `lean`.
	var lean := _visual_lean(roll)
	var spd := absf(movement_controller.speed)
	var t := smoothstep(0.0, COUNTER_LEAN_END_SPEED, spd)
	var fade_in := smoothstep(MovementController.MIN_STEER_SPEED, COUNTER_LEAN_PEAK_SPEED, spd)
	var bike_lean := lerpf(-roll * COUNTER_LEAN_RATIO * fade_in, lean, t)
	pose.visual_root_rot.z = lerpf(pose.visual_root_rot.z, bike_lean, blend)
	pose.chest_rot.z = lerpf(pose.chest_rot.z, _base_chest_rot.z + lean - bike_lean, blend)

	var target_chest_y = roll * deg_to_rad(MAX_CHEST_YAW_DEG)
	pose.chest_rot.y = lerpf(pose.chest_rot.y, target_chest_y, blend)

	# From roll, not bike lean — the butt scoots toward the steer even while the bike leans away.
	var lean_x_offset = clampf(roll, -MAX_BUTT_OFFSET, MAX_BUTT_OFFSET)
	pose.butt_pos.x = lerpf(pose.butt_pos.x, _base_butt_pos.x - lean_x_offset, blend)
	pose.chest_pos.x = lerpf(pose.chest_pos.x, _base_chest_pos.x - lean_x_offset, blend)

	var lean_input = input_controller.nfx_lean
	var target_chest_pitch = _base_chest_rot.x - lean_input * deg_to_rad(MAX_CHEST_LEAN_PITCH_DEG)
	pose.chest_rot.x = lerpf(pose.chest_rot.x, target_chest_pitch, blend)
	# Forward shift only: rest pose is already at arm's reach, so shifting back drops the bars.
	var shift_input := maxf(lean_input, 0.0)
	pose.chest_pos.z = lerpf(
		pose.chest_pos.z, _base_chest_pos.z + shift_input * MAX_CHEST_Z_OFFSET, blend
	)
	pose.butt_pos.z = lerpf(
		pose.butt_pos.z, _base_butt_pos.z + shift_input * MAX_BUTT_Z_OFFSET, blend
	)


## Real bikes barely lean at a crawl, so cap lean at what the turn needs: atan(v·ω / g).
## At speed roll already sits under the cap, so high-speed lean is unchanged.
func _visual_lean(roll: float) -> float:
	var yaw_rate := absf(roll * movement_controller.get_turn_rate())
	var needed := atan(absf(movement_controller.speed) * yaw_rate / MovementController.FALL_GRAVITY)
	return signf(roll) * minf(absf(roll), needed)


## Bicycle-model steer angle for the turn: atan(wheelbase·ω / v). Big at a crawl, near straight at
## speed. Capped by roll so the bars never exceed their old roll-driven angle (and settle when stopped).
func _bar_angle(roll: float) -> float:
	var yaw_rate := absf(roll * movement_controller.get_turn_rate())
	var wheelbase := _bd.front_wheel_ground_position.distance_to(_bd.rear_wheel_ground_position)
	var bar := atan2(wheelbase * yaw_rate, absf(movement_controller.speed))
	return signf(roll) * minf(absf(roll), bar)


func _apply_pitch_ground(pose: _RiderPose, blend: float, pitch: float) -> void:
	enable_target_sync()
	var max_wheelie_rad = deg_to_rad(_bd.max_wheelie_angle_deg)
	var max_stoppie_rad = deg_to_rad(_bd.max_stoppie_angle_deg)
	var target = - clampf(pitch, -max_stoppie_rad, max_wheelie_rad)
	pose.visual_root_rot.x = lerp_angle(pose.visual_root_rot.x, target, blend)
	# Keep bounded so a flip's accumulated visual angle can't wind through the ground on landing.
	pose.visual_root_rot.x = wrapf(pose.visual_root_rot.x, -PI, PI)


func _apply_pitch_air(pose: _RiderPose, blend: float, pitch: float) -> void:
	disable_target_sync()
	pose.visual_root_rot.x = lerp_angle(pose.visual_root_rot.x, -pitch, blend)
	pose.visual_root_rot.x = wrapf(pose.visual_root_rot.x, -PI, PI)


## Pivot visual_root around the tire contact arc — same logic as before but writes
## into pose.visual_root_pos rather than the node directly.
##
## Pivot wheel is picked by the SIGN of rot_x, not by trick state. _apply_pitch_ground
## maps wheelie target → negative rot_x and stoppie target → positive rot_x, so sign
## always matches the visible rotation. Picking by trick state instead caused under-ground
## clipping during wheelie↔stoppie transitions: trick flips instantly but rot_x lerps,
## so for ~0.2s the wrong wheel pivots through the ground.
func _apply_pivot_offset_to_pose(pose: _RiderPose) -> void:
	var rot_x := pose.visual_root_rot.x
	var pitch_ratio = clampf(absf(rot_x) / (PI / 2.0), 0.0, 1.0)
	var use_rear := rot_x < 0.0

	var pivot: Vector3
	if use_rear:
		pivot = _bd.rear_wheel_ground_position.lerp(_bd.rear_wheel_back_position, pitch_ratio)
	else:
		pivot = _bd.front_wheel_ground_position.lerp(_bd.front_wheel_front_position, pitch_ratio)
	var rotated_pivot = Basis(Vector3.RIGHT, rot_x) * pivot
	pose.visual_root_pos = _base_visual_root_position + pivot - rotated_pivot


## Sample every active CustomAnimPlayer layer, add its delta-from-default into the pose.
## Anim tracks key local position/rotation, so deltas just sum into pose fields.
func _apply_anim_deltas(pose: _RiderPose, delta: float) -> void:
	_anim_runner.tick(delta)
	if _anim_runner.get_layers().is_empty():
		return
	pose.visual_root_rot += _anim_runner.sample_vec3(_PATH_VISUAL_ROOT_ROT)
	var torso_offset := _tricks.torso_offset()
	pose.butt_pos += _anim_runner.sample_vec3(_PATH_BUTT_POS) + torso_offset
	pose.chest_pos += _anim_runner.sample_vec3(_PATH_CHEST_POS) + torso_offset
	pose.chest_rot += _anim_runner.sample_vec3(_PATH_CHEST_ROT)
	pose.head_pos += _anim_runner.sample_vec3(_PATH_HEAD_POS) + torso_offset
	pose.head_rot += _anim_runner.sample_vec3(_PATH_HEAD_ROT)
	pose.left_hand_pos += _anim_runner.sample_vec3(_PATH_LHAND_POS)
	pose.left_hand_rot += _anim_runner.sample_vec3(_PATH_LHAND_ROT)
	pose.right_hand_pos += _anim_runner.sample_vec3(_PATH_RHAND_POS)
	pose.right_hand_rot += _anim_runner.sample_vec3(_PATH_RHAND_ROT)
	pose.left_foot_pos += _anim_runner.sample_vec3(_PATH_LFOOT_POS)
	pose.left_foot_rot += _anim_runner.sample_vec3(_PATH_LFOOT_ROT)
	pose.right_foot_pos += _anim_runner.sample_vec3(_PATH_RFOOT_POS)
	pose.right_foot_rot += _anim_runner.sample_vec3(_PATH_RFOOT_ROT)


## Single point of contact with the actual nodes.
func _commit_pose(pose: _RiderPose) -> void:
	visual_root.position = pose.visual_root_pos
	visual_root.rotation = pose.visual_root_rot
	_ik_ctrl.butt_pos.position = pose.butt_pos
	player_entity.chest_target.position = pose.chest_pos
	player_entity.chest_target.rotation = pose.chest_rot
	player_entity.head_target.position = pose.head_pos
	player_entity.head_target.rotation = pose.head_rot
	player_entity.left_hand_target.position = pose.left_hand_pos
	player_entity.left_hand_target.rotation = pose.left_hand_rot
	player_entity.right_hand_target.position = pose.right_hand_pos
	player_entity.right_hand_target.rotation = pose.right_hand_rot
	player_entity.left_foot_target.position = pose.left_foot_pos
	player_entity.left_foot_target.rotation = pose.left_foot_rot
	player_entity.right_foot_target.position = pose.right_foot_pos
	player_entity.right_foot_target.rotation = pose.right_foot_rot
	# Magnets — no procedural state, just base + anim delta
	player_entity.left_arm_magnet.position = (
		_base_left_arm_magnet_pos + _anim_runner.sample_vec3(_PATH_LARM_MAGNET_POS)
	)
	player_entity.left_arm_magnet.rotation = (
		_base_left_arm_magnet_rot + _anim_runner.sample_vec3(_PATH_LARM_MAGNET_ROT)
	)
	player_entity.right_arm_magnet.position = (
		_base_right_arm_magnet_pos + _anim_runner.sample_vec3(_PATH_RARM_MAGNET_POS)
	)
	player_entity.right_arm_magnet.rotation = (
		_base_right_arm_magnet_rot + _anim_runner.sample_vec3(_PATH_RARM_MAGNET_ROT)
	)
	player_entity.left_leg_magnet.position = (
		_base_left_leg_magnet_pos + _anim_runner.sample_vec3(_PATH_LLEG_MAGNET_POS)
	)
	player_entity.left_leg_magnet.rotation = (
		_base_left_leg_magnet_rot + _anim_runner.sample_vec3(_PATH_LLEG_MAGNET_ROT)
	)
	player_entity.right_leg_magnet.position = (
		_base_right_leg_magnet_pos + _anim_runner.sample_vec3(_PATH_RLEG_MAGNET_POS)
	)
	player_entity.right_leg_magnet.rotation = (
		_base_right_leg_magnet_rot + _anim_runner.sample_vec3(_PATH_RLEG_MAGNET_ROT)
	)


## Drive back_up_start + back_up_loop layers off movement_controller.is_reversing.
## Enter: play start one-shot (settles + holds). Once it finishes, layer the loop on top.
## Exit: stop the loop (fades), reverse-play the start back to t=0 (auto-fades).
func _update_reverse_anim() -> void:
	var reversing := movement_controller.is_reversing
	if reversing and not _was_reversing:
		if _back_up_start_anim:
			_back_up_start_layer = _anim_runner.play_one_shot(_back_up_start_anim, 1.0)
	elif not reversing and _was_reversing:
		if _back_up_loop_layer != null and _back_up_loop_layer.is_playing():
			_anim_runner.stop(_back_up_loop_layer)
			_back_up_loop_layer = null
		if _back_up_start_layer != null and _back_up_start_layer.is_playing():
			_back_up_start_layer.speed = -1.0
			_back_up_start_layer.hold_at_end = false
			_back_up_start_layer.target_weight = 1.0

	# While reversing, kick off the loop once the start anim has settled.
	if reversing and _back_up_loop_anim and _back_up_start_layer != null:
		var loop_running := _back_up_loop_layer != null and _back_up_loop_layer.is_playing()
		if not loop_running and _back_up_start_layer.time >= _back_up_start_layer.get_duration():
			_back_up_loop_layer = _anim_runner.play(_back_up_loop_anim, 1.0, true)

	_was_reversing = reversing


## Reframe the camera on entering the wheelie balance point; unwind on exit. Local only — the
## anim drives the FPS/TPS cam markers, which only the owning client's camera reads. Mirrors the
## back_up enter/exit edge (play_one_shot + hold, reverse to t=0).
func _update_wheelie_cam_anim() -> void:
	if not player_entity.is_local_client or _wheelie_cam_anim == null:
		return
	var in_bp := movement_controller.in_balance_point
	if in_bp and not _was_in_balance_point:
		# Re-entered while a reverse-out is mid-flight — flip it forward instead of a new layer.
		if _wheelie_cam_layer != null and _wheelie_cam_layer.is_playing():
			_wheelie_cam_layer.speed = 1.0
			_wheelie_cam_layer.hold_at_end = true
			_wheelie_cam_layer.target_weight = 1.0
		else:
			_wheelie_cam_layer = _anim_runner.play_one_shot(_wheelie_cam_anim, 1.0)
	elif not in_bp and _was_in_balance_point:
		if _wheelie_cam_layer != null and _wheelie_cam_layer.is_playing():
			_wheelie_cam_layer.speed = -1.0
			_wheelie_cam_layer.hold_at_end = false
			_wheelie_cam_layer.target_weight = 1.0
	_was_in_balance_point = in_bp


## Rider pops off the pegs while the bike turns under them, scrubbed by the turn so the pose holds
## wherever the spin stops. Sits out a flip, whose pose already has them up.
func _update_shuvit_anim(delta: float) -> void:
	var yaw := movement_controller.shuv_yaw
	# Chase the synced yaw a bit faster than it spins; the short way round makes the whole-turn
	# resets (2π -> 0) free.
	var step := MovementController.SHUV_SPIN_SPEED * 1.5 * delta
	var diff := clampf(angle_difference(_shuv_visual_yaw, yaw), -step, step)
	_shuv_visual_yaw = wrapf(_shuv_visual_yaw + diff, -PI, PI)
	var anim := _shuvit_bs_anim if yaw > 0.0 else _shuvit_fs_anim
	var want := yaw != 0.0 and trick_controller.current_trick not in FLIP_POSE_TRICKS
	if _shuvit_layer != null and (not want or _shuvit_layer.anim != anim):
		_anim_runner.stop(_shuvit_layer)
		_shuvit_layer = null
	if want and _shuvit_layer == null:
		_shuvit_layer = _anim_runner.play_one_shot(anim, 0.0)
	if _shuvit_layer != null:
		var turned := _shuv_visual_yaw * signf(yaw)
		_shuvit_layer.time = fposmod(turned, TAU) / TAU * anim.length


func _update_idle_timer(delta: float) -> void:
	# Reversing keeps us in RIDING — idle anim would fight the back_up pose.
	if movement_controller.is_reversing:
		_idle_timer = 0.0
		if current_state == RiderState.IDLE:
			_transition_to_riding()
		return
	# Mostly stationary — but a standstill burnout still counts as riding, so keep the wheels alive
	if movement_controller.speed < 0.5 and abs(input_controller.nfx_steer) < 0.1 and not movement_controller.is_drifting:
		_idle_timer += delta
		if _idle_timer >= IDLE_TIMEOUT and current_state == RiderState.RIDING:
			_transition_to_idle()
	else:
		_idle_timer = 0.0
		if current_state == RiderState.IDLE:
			_transition_to_riding()


func _reset_to_base_positions() -> void:
	_ik_ctrl.butt_pos.position = _base_butt_pos
	player_entity.chest_target.position = _base_chest_pos
	player_entity.chest_target.rotation = _base_chest_rot
	visual_root.position = _base_visual_root_position
	visual_root.rotation = _base_visual_root_rotation
	bike_skin.rotation.x = 0.0


#endregion

#region Public API


## Initialize the animation controller. Call after IK targets are set.
func initialize() -> void:
	# Required exports validated via _get_configuration_warnings()
	_ik_ctrl = character_skin.ik_controller
	_bd = player_entity.bike_definition

	_base_butt_pos = _ik_ctrl.butt_pos.position
	_base_chest_pos = player_entity.chest_target.position
	_base_chest_rot = player_entity.chest_target.rotation
	_base_head_pos = player_entity.head_target.position
	_base_head_rot = player_entity.head_target.rotation
	if not _visual_root_base_captured:
		_base_visual_root_position = visual_root.position
		_base_visual_root_rotation = visual_root.rotation
		_visual_root_base_captured = true
	_base_left_arm_magnet_pos = player_entity.left_arm_magnet.position
	_base_left_arm_magnet_rot = player_entity.left_arm_magnet.rotation
	_base_right_arm_magnet_pos = player_entity.right_arm_magnet.position
	_base_right_arm_magnet_rot = player_entity.right_arm_magnet.rotation
	_base_left_leg_magnet_pos = player_entity.left_leg_magnet.position
	_base_left_leg_magnet_rot = player_entity.left_leg_magnet.rotation
	_base_right_leg_magnet_pos = player_entity.right_leg_magnet.position
	_base_right_leg_magnet_rot = player_entity.right_leg_magnet.rotation

	ik_anim_player.root_node = ik_anim_player.get_path_to(visual_root)

	# CustomAnimPlayer is created lazily so editor + runtime share the same setup.
	if _anim_runner == null:
		_anim_runner = CustomAnimPlayer.new()
		_anim_runner.name = "AnimRunner"
		add_child(_anim_runner)
	# ik_anim_player authors into TrickAnimator.LIBRARY, so this is the same library it edits.
	_idle_anim = TrickAnimator.load_anim("idle")
	_back_up_start_anim = TrickAnimator.load_anim("back_up_start")
	_back_up_loop_anim = TrickAnimator.load_anim("back_up_loop")
	_bat_swing_anim = TrickAnimator.load_anim("bat_swing")
	_shotgun_equip_anim = TrickAnimator.load_anim("shotgun_equip")
	_shotgun_fire_anim = TrickAnimator.load_anim("shotgun_fire")
	_wheelie_cam_anim = TrickAnimator.load_anim("wheelie_cam_start")
	# Bat rests hidden — the RESET pose leaves it visible, and bat_swing shows it while swinging.
	player_entity.get_node("%BaseballBat").visible = false

	_shuvit_bs_anim = TrickAnimator.load_anim("shuvit_bs")
	_shuvit_fs_anim = TrickAnimator.load_anim("shuvit_fs")

	if _tricks == null:
		_tricks = TrickAnimator.new(_anim_runner)
		trick_controller.trick_started.connect(_on_trick_started)
		trick_controller.trick_ended.connect(_tricks.end)

	# Places the exhaust-tip marker (+ its flame VFX child) per-bike at runtime, same as the
	# editor tools do — hand/foot come from _sync_targets_from_bike below.
	_load_wheel_markers_from_definition(_bd)
	_sync_targets_from_bike()


## The player's spin is the synced shuv_yaw (_update_shuvit_anim), so the shuvit tricks skip their
## canned anims and a tre / lazer plays only its flip, a no-op if that's already running.
func _on_trick_started(trick: TrickController.Trick) -> void:
	for shuvit: TrickController.Trick in TrickController.SHUV_FLIP_PAIRS:
		var pair: Array = TrickController.SHUV_FLIP_PAIRS[shuvit]
		if trick == shuvit:
			return
		if trick == pair[1]:
			_tricks.start(pair[0])
			return
	_tricks.start(trick)


## Sync hand/foot target transforms from saved positions/rotations in BikeSkinDefinition,
## anchored to the steering handlebar's parent (so steering rotates the hands) and bike_skin
## (for feet). Called every tick while target sync is enabled.
func _sync_targets_from_bike() -> void:
	var hb_parent := bike_skin.steering_handlebar_marker.get_parent() as Node3D
	var peg_parent: Node3D = bike_skin
	# Not _bd: it's cached at _ready, so it goes stale when the editor swaps bike_definition.
	var def: BikeSkinDefinition = bike_skin.skin_definition

	var left_hand_local := Transform3D(
		Basis.from_euler(def.left_hand_rotation), def.left_hand_position
	)
	var right_hand_local := Transform3D(
		Basis.from_euler(def.right_hand_rotation), def.right_hand_position
	)
	var left_foot_local := Transform3D(
		Basis.from_euler(def.left_foot_rotation), def.left_foot_position
	)
	var right_foot_local := Transform3D(
		Basis.from_euler(def.right_foot_rotation), def.right_foot_position
	)

	player_entity.left_hand_target.global_transform = hb_parent.global_transform * left_hand_local
	player_entity.right_hand_target.global_transform = hb_parent.global_transform * right_hand_local
	player_entity.left_foot_target.global_transform = peg_parent.global_transform * left_foot_local
	player_entity.right_foot_target.global_transform = (
		peg_parent.global_transform * right_foot_local
	)


## Enable or disable procedural animation
func set_procedural_enabled(enabled: bool) -> void:
	_procedural_enabled = enabled
	if enabled:
		_reset_to_base_positions()
		_proc_pose = null # reseed from defaults next tick


## Hand ownership of the hand/foot targets back to procedural riding. Next tick's
## _sync_targets_from_bike() snaps them to the bike's handlebar/peg positions.
func enable_target_sync() -> void:
	_targets_synced_from_bike = true


## Release the hand/foot targets so an AnimationPlayer track can drive their transforms.
## Sync is skipped while disabled.
func disable_target_sync() -> void:
	_targets_synced_from_bike = false


## Start ragdoll mode
func start_ragdoll(launch_impulse: Vector3 = Vector3.ZERO) -> void:
	current_state = RiderState.RAGDOLL
	# RAGDOLL stops the pose pipeline (_process is `pass`), so any anim layer
	# mid-flight freezes — including non-pose tracks like the bat's `:visible`
	# and VFX a method key left on. Rewind to t=0 + apply, then drop.
	if _anim_runner:
		_anim_runner.stop_all_and_reset(player_entity, _POSE_PIPELINE_PATHS)
		_tricks.clear()
		bike_skin.pivot_spin()
	rider_vfx.stop_all()
	_idle_layer = null
	_back_up_start_layer = null
	_back_up_loop_layer = null
	_was_reversing = false
	_bat_swing_layer = null
	_shotgun_equip_layer = null
	_wheelie_cam_layer = null
	_shuvit_layer = null
	_was_in_balance_point = false
	character_skin.disable_ik()
	character_skin.start_ragdoll(launch_impulse)


## Stop ragdoll and return to riding
func stop_ragdoll() -> void:
	character_skin.stop_ragdoll()
	character_skin.enable_ik()
	_reset_to_base_positions()
	_proc_pose = null
	current_state = RiderState.RIDING


## Called from player_entity.gd's do_respawn
func do_reset():
	# Flush any active anim layers (heel clicker, idle, etc.) so a crash mid-trick doesn't leave
	# deltas baked into the respawn pose. Rewind-and-reset (not a bare stop_all) so latched non-pose
	# tracks revert to their t=0 value first, matching start_ragdoll; a bare clear would leave them
	# stuck through the respawn. Method keys don't rewind, so VFX (two-left-feet sparks) stop here.
	if _anim_runner:
		_anim_runner.stop_all_and_reset(player_entity, _POSE_PIPELINE_PATHS)
		_tricks.clear()
		bike_skin.pivot_spin()
	rider_vfx.stop_all()
	_idle_layer = null
	_back_up_start_layer = null
	_back_up_loop_layer = null
	_was_reversing = false
	_bat_swing_layer = null
	_shotgun_equip_layer = null
	_wheelie_cam_layer = null
	_shuvit_layer = null
	_shuv_visual_yaw = 0.0
	_was_in_balance_point = false
	_proc_pose = null


## Bat pickup: loop the authored bat_swing anim (rider pose + bat mesh) for `duration`, then fade.
## Visual only — runs on every peer; the server drives the proximity wobble. A crash mid-swing
## flushes layers via do_reset()/start_ragdoll(), so no explicit cancel is needed here.
func play_bat_swing(duration: float) -> void:
	if _bat_swing_anim == null or (_bat_swing_layer != null and _bat_swing_layer.is_playing()):
		return
	var layer := _anim_runner.play(_bat_swing_anim, 1.0, true)
	_bat_swing_layer = layer
	await get_tree().create_timer(duration).timeout
	# A re-pickup or crash reset may have replaced/flushed the layer during the wait — only clean
	# up the one this call started. Freeze on t=0 (bat hidden) so the fade-out can't re-show it.
	if layer.is_playing():
		layer.time = 0.0
		layer.speed = 0.0
		_anim_runner.stop(layer)
	if _bat_swing_layer == layer:
		_bat_swing_layer = null


## Shotgun use: fire on top of the held equip pose, then unequip. Visual only — the server resolves
## the hit and sends where it landed. The flame pops from the anim's method track.
func play_shotgun_fire(has_hit: bool, hit_pos: Vector3) -> void:
	if _shotgun_fire_anim == null:
		return
	_anim_runner.play(_shotgun_fire_anim, 1.0, false, _SHOTGUN_FIRE_FADE_SPEED)
	(player_entity.get_node("%ShotgunTracers") as ShotgunTracers).fire(has_hit, hit_pos)
	await get_tree().create_timer(_shotgun_fire_anim.length).timeout
	shotgun_held = false


## Equip and hold while shotgun_held, else reverse to t=0 (hidden) and fade. Re-plays after a crash
## flush, and flips a mid-unequip layer back forward (mirrors the HOLD_WHILE_LATCHED trick re-entry).
func _update_shotgun_anim() -> void:
	if _shotgun_equip_anim == null:
		return
	var layer := _shotgun_equip_layer
	if layer == null or not layer.is_playing():
		if shotgun_held:
			_shotgun_equip_layer = _anim_runner.play_one_shot(_shotgun_equip_anim, 1.0)
		return
	layer.speed = 1.0 if shotgun_held else -1.0
	layer.hold_at_end = shotgun_held
	if shotgun_held:
		layer.target_weight = 1.0


#endregion


#region State Transitions
func _transition_to_riding() -> void:
	DebugUtils.DebugMsg("_transition_to_riding")
	if _idle_layer != null and _idle_layer.is_playing():
		_anim_runner.stop(_idle_layer)
		_idle_layer = null
	current_state = RiderState.RIDING
	character_skin.enable_ik()
	enable_target_sync()


func _transition_to_idle() -> void:
	current_state = RiderState.IDLE
	_procedural_enabled = true
	disable_target_sync()
	if _idle_anim:
		# One-shot, holds the end pose. _transition_to_riding fades it out.
		_idle_layer = _anim_runner.play_one_shot(_idle_anim, 1.0)


#endregion


#region Editor Tools
func editor_auto_init() -> void:
	# Silent skip during editor scene load when exports aren't wired yet.
	if not _editor_refs_ready():
		return
	_editor_init_ik_from_bike()


func _editor_refs_ready() -> bool:
	return (
		bike_skin != null
		and character_skin != null
		and player_entity != null
		and character_skin.ik_controller != null
	)


func _editor_init_ik_from_bike() -> void:
	if not _editor_refs_ready():
		(
			DebugUtils
			.DebugErrMsg(
				"AnimationController: bike_skin, character_skin, player_entity, and IKController must be set"
			)
		)
		return

	var ik_ctrl = character_skin.ik_controller
	var def = bike_skin.skin_definition

	if ik_anim_player:
		ik_anim_player.stop()

	# Position butt from definition
	player_entity.butt_target.position = def.seat_marker_position

	# Pass all markers to IKController
	ik_ctrl.set_targets(
		player_entity.butt_target,
		player_entity.left_hand_target,
		player_entity.right_hand_target,
		player_entity.left_foot_target,
		player_entity.right_foot_target,
		player_entity.chest_target,
		player_entity.head_target,
		player_entity.left_arm_magnet,
		player_entity.right_arm_magnet,
		player_entity.left_leg_magnet,
		player_entity.right_leg_magnet
	)

	_sync_targets_from_bike()

	# Load rider pose from definition. ZERO means "not yet authored" — skip those.
	if def.chest_position != Vector3.ZERO:
		player_entity.chest_target.position = def.chest_position
	if def.chest_rotation != Vector3.ZERO:
		player_entity.chest_target.rotation = def.chest_rotation
	if def.head_position != Vector3.ZERO:
		player_entity.head_target.position = def.head_position
	if def.head_rotation != Vector3.ZERO:
		player_entity.head_target.rotation = def.head_rotation
	if def.left_arm_magnet_position != Vector3.ZERO:
		player_entity.left_arm_magnet.position = def.left_arm_magnet_position
	if def.right_arm_magnet_position != Vector3.ZERO:
		player_entity.right_arm_magnet.position = def.right_arm_magnet_position
	if def.left_leg_magnet_position != Vector3.ZERO:
		player_entity.left_leg_magnet.position = def.left_leg_magnet_position
	if def.right_leg_magnet_position != Vector3.ZERO:
		player_entity.right_leg_magnet.position = def.right_leg_magnet_position

	_load_wheel_markers_from_definition(def)

	ik_ctrl.create_ik()
	character_skin.enable_ik()
	disable_target_sync()


## Position the wheel-authoring markers + exhaust tip from .tres values. In editor: so the user
## sees current state. At runtime (via initialize): only the exhaust tip matters — its flame VFX
## child rides it, while the wheel markers are unused (raycasts read the .tres directly).
func _load_wheel_markers_from_definition(def: BikeSkinDefinition) -> void:
	if player_entity.front_wheel_ground_marker:
		player_entity.front_wheel_ground_marker.position = def.front_wheel_ground_position
	if player_entity.rear_wheel_ground_marker:
		player_entity.rear_wheel_ground_marker.position = def.rear_wheel_ground_position
	if player_entity.front_wheel_front_marker:
		player_entity.front_wheel_front_marker.position = def.front_wheel_front_position
	if player_entity.rear_wheel_back_marker:
		player_entity.rear_wheel_back_marker.position = def.rear_wheel_back_position
	if player_entity.exhaust_tip_marker:
		player_entity.exhaust_tip_marker.position = def.exhaust_tip_position
		player_entity.exhaust_tip_marker.rotation_degrees = def.exhaust_tip_rotation_degrees
	if player_entity.headlight_marker:
		player_entity.headlight_marker.position = def.headlight_position
		player_entity.headlight_marker.rotation_degrees = def.headlight_rotation_degrees
	if player_entity.gas_cap_marker:
		player_entity.gas_cap_marker.position = def.gas_cap_position
	if player_entity.grind_spot_rear_marker:
		player_entity.grind_spot_rear_marker.position = def.grind_spot_rear_position
	if player_entity.grind_spot_front_marker:
		player_entity.grind_spot_front_marker.position = def.grind_spot_front_position
	if player_entity.training_wheels_marker:
		player_entity.training_wheels_marker.position = def.training_wheels_marker_position
		player_entity.training_wheels_marker.rotation_degrees = def.training_wheels_marker_rotation_degrees
	if player_entity.wheelie_bar_marker:
		player_entity.wheelie_bar_marker.position = def.wheelie_bar_marker_position
		player_entity.wheelie_bar_marker.rotation_degrees = def.wheelie_bar_marker_rotation_degrees
	if player_entity.wings_marker:
		player_entity.wings_marker.position = def.wings_marker_position
		player_entity.wings_marker.rotation_degrees = def.wings_marker_rotation_degrees
	if Engine.is_editor_hint():
		_show_mod_previews()


## Editor: hang each PlayerEntity.mod_previews mesh under its marker (plus its mirror_x copy);
## texture mods overlay the bike instead.
## Unowned, so never saved.
func _show_mod_previews() -> void:
	_mod_mirrors.clear()
	for marker: Marker3D in [
		player_entity.training_wheels_marker,
		player_entity.wheelie_bar_marker,
		player_entity.wings_marker,
	]:
		for child in marker.get_children():
			child.queue_free()
	for mod in player_entity.mod_previews:
		if mod is TextureMod:
			mod.apply(bike_skin)
			continue
		var attachment := mod as AttachmentMod
		var marker: Marker3D = player_entity.training_wheels_marker
		if attachment.marker == AttachmentMod.Marker.WHEELIE_BAR:
			marker = player_entity.wheelie_bar_marker
		elif attachment.marker == AttachmentMod.Marker.WINGS:
			marker = player_entity.wings_marker
		marker.add_child(attachment.instantiate_for(bike_skin))
		if attachment.mirror_x:
			var mirrored := attachment.instantiate_for(bike_skin)
			marker.add_child(mirrored)
			_mod_mirrors.append(mirrored)
	_follow_mod_mirrors()


## Editor: keep each mirror_x preview at its marker's mirror, as AttachmentMod.apply places it.
func _follow_mod_mirrors() -> void:
	for mirrored in _mod_mirrors:
		var at: Transform3D = (mirrored.get_parent() as Node3D).transform
		mirrored.transform = at.affine_inverse() * AttachmentMod.MIRROR_X * at


## Exact inverse of _sync_targets_from_bike's `parent.global * Transform3D(from_euler(rot), pos)`:
## the full affine_inverse cancels the parent basis — scale included — so the round-trip is stable
## even when the parent is scaled (e.g. mesh_scale_multiplier). Orthonormalizing parent and marker
## bases SEPARATELY does not invert a scaled parent, so Play→Save drifted the saved rotations.
## Matches the runtime pose path (_set_pose_local_from_bike).
static func _rotation_in_parent_space(marker: Node3D, parent: Node3D) -> Vector3:
	var local := parent.global_transform.affine_inverse() * marker.global_transform
	return local.basis.get_euler()


## Express marker.global.origin in parent's local space, so that
## parent.global_transform * Transform3D(_, returned_position) reproduces marker.global.origin.
static func _position_in_parent_space(marker: Node3D, parent: Node3D) -> Vector3:
	return parent.global_transform.affine_inverse() * marker.global_transform.origin


func _editor_save_default_pose() -> void:
	var def = bike_skin.skin_definition
	if def == null:
		DebugUtils.DebugErrMsg("AnimationController: missing bike_skin definition")
		return

	def.chest_position = player_entity.chest_target.position
	def.chest_rotation = player_entity.chest_target.rotation
	def.head_position = player_entity.head_target.position
	def.head_rotation = player_entity.head_target.rotation
	def.left_arm_magnet_position = player_entity.left_arm_magnet.position
	def.right_arm_magnet_position = player_entity.right_arm_magnet.position
	def.left_leg_magnet_position = player_entity.left_leg_magnet.position
	def.right_leg_magnet_position = player_entity.right_leg_magnet.position
	# Save butt position as seat marker
	def.seat_marker_position = player_entity.butt_target.position

	# Hand/foot rotations in bike marker parent space
	var hb_parent := bike_skin.steering_handlebar_marker.get_parent() as Node3D
	var peg_parent: Node3D = bike_skin

	if player_entity.left_hand_target:
		def.left_hand_position = _position_in_parent_space(
			player_entity.left_hand_target, hb_parent
		)
		def.left_hand_rotation = _rotation_in_parent_space(
			player_entity.left_hand_target, hb_parent
		)
	if player_entity.right_hand_target:
		def.right_hand_position = _position_in_parent_space(
			player_entity.right_hand_target, hb_parent
		)
		def.right_hand_rotation = _rotation_in_parent_space(
			player_entity.right_hand_target, hb_parent
		)
	if player_entity.left_foot_target:
		def.left_foot_position = _position_in_parent_space(
			player_entity.left_foot_target, peg_parent
		)
		def.left_foot_rotation = _rotation_in_parent_space(
			player_entity.left_foot_target, peg_parent
		)
	if player_entity.right_foot_target:
		def.right_foot_position = _position_in_parent_space(
			player_entity.right_foot_target, peg_parent
		)
		def.right_foot_rotation = _rotation_in_parent_space(
			player_entity.right_foot_target, peg_parent
		)

	# Bike wheel marker positions (editor-authored, used at runtime by raycasts + pivot calc)
	if player_entity.front_wheel_ground_marker:
		def.front_wheel_ground_position = player_entity.front_wheel_ground_marker.position
	if player_entity.rear_wheel_ground_marker:
		def.rear_wheel_ground_position = player_entity.rear_wheel_ground_marker.position
	if player_entity.front_wheel_front_marker:
		def.front_wheel_front_position = player_entity.front_wheel_front_marker.position
	if player_entity.rear_wheel_back_marker:
		def.rear_wheel_back_position = player_entity.rear_wheel_back_marker.position
	if player_entity.exhaust_tip_marker:
		def.exhaust_tip_position = player_entity.exhaust_tip_marker.position
		def.exhaust_tip_rotation_degrees = player_entity.exhaust_tip_marker.rotation_degrees
	if player_entity.headlight_marker:
		def.headlight_position = player_entity.headlight_marker.position
		def.headlight_rotation_degrees = player_entity.headlight_marker.rotation_degrees
	if player_entity.gas_cap_marker:
		def.gas_cap_position = player_entity.gas_cap_marker.position
	if player_entity.grind_spot_rear_marker:
		def.grind_spot_rear_position = player_entity.grind_spot_rear_marker.position
	if player_entity.grind_spot_front_marker:
		def.grind_spot_front_position = player_entity.grind_spot_front_marker.position
	if player_entity.training_wheels_marker:
		def.training_wheels_marker_position = player_entity.training_wheels_marker.position
		def.training_wheels_marker_rotation_degrees = player_entity.training_wheels_marker.rotation_degrees
	if player_entity.wheelie_bar_marker:
		def.wheelie_bar_marker_position = player_entity.wheelie_bar_marker.position
		def.wheelie_bar_marker_rotation_degrees = player_entity.wheelie_bar_marker.rotation_degrees
	if player_entity.wings_marker:
		def.wings_marker_position = player_entity.wings_marker.position
		def.wings_marker_rotation_degrees = player_entity.wings_marker.rotation_degrees

	var err = ResourceSaver.save(def)
	if err == OK:
		DebugUtils.DebugMsg("AnimationController: Saved rider pose to %s" % def.resource_path)
	else:
		DebugUtils.DebugErrMsg(
			"AnimationController: Failed to save BikeSkinDefinition, error: %s" % err
		)


func _editor_reset_to_default_pose() -> void:
	var def = bike_skin.skin_definition
	if def == null:
		DebugUtils.DebugErrMsg("AnimationController: missing bike_skin definition")
		return

	player_entity.chest_target.position = def.chest_position
	player_entity.chest_target.rotation = def.chest_rotation
	player_entity.head_target.position = def.head_position
	player_entity.head_target.rotation = def.head_rotation
	player_entity.left_arm_magnet.position = def.left_arm_magnet_position
	player_entity.right_arm_magnet.position = def.right_arm_magnet_position
	player_entity.left_leg_magnet.position = def.left_leg_magnet_position
	player_entity.right_leg_magnet.position = def.right_leg_magnet_position
	player_entity.butt_target.position = def.seat_marker_position
	_load_wheel_markers_from_definition(def)
	_sync_targets_from_bike()


#endregion


func _get_configuration_warnings() -> PackedStringArray:
	var issues = []
	if player_entity == null:
		issues.append("player_entity must be set")
	if visual_root == null:
		issues.append("visual_root must be set")
	if character_skin == null:
		issues.append("character_skin must be set")
	if bike_skin == null:
		issues.append("bike_skin must be set")
	if movement_controller == null:
		issues.append("movement_controller must be set")
	if input_controller == null:
		issues.append("input_controller must be set")
	if ik_anim_player == null:
		issues.append("ik_anim_player must be set")
	if rider_vfx == null:
		issues.append("rider_vfx must be set")
	return issues


## Per-frame snapshot of every value the rider pose pipeline mutates. Pure data;
## stages read/write its fields and only _commit_pose() touches actual nodes.
## Hand/foot pos+rot are stored in the marker's parent local space (matches the
## animation track value space, so anim deltas just sum in).
class _RiderPose:
	var visual_root_pos: Vector3
	var visual_root_rot: Vector3
	var butt_pos: Vector3
	var chest_pos: Vector3
	var chest_rot: Vector3
	var head_pos: Vector3
	var head_rot: Vector3
	var left_hand_pos: Vector3
	var left_hand_rot: Vector3
	var right_hand_pos: Vector3
	var right_hand_rot: Vector3
	var left_foot_pos: Vector3
	var left_foot_rot: Vector3
	var right_foot_pos: Vector3
	var right_foot_rot: Vector3

	func duplicate() -> _RiderPose:
		var p := _RiderPose.new()
		p.visual_root_pos = visual_root_pos
		p.visual_root_rot = visual_root_rot
		p.butt_pos = butt_pos
		p.chest_pos = chest_pos
		p.chest_rot = chest_rot
		p.head_pos = head_pos
		p.head_rot = head_rot
		p.left_hand_pos = left_hand_pos
		p.left_hand_rot = left_hand_rot
		p.right_hand_pos = right_hand_pos
		p.right_hand_rot = right_hand_rot
		p.left_foot_pos = left_foot_pos
		p.left_foot_rot = left_foot_rot
		p.right_foot_pos = right_foot_pos
		p.right_foot_rot = right_foot_rot
		return p

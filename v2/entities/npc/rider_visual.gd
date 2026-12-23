## Bike + rider meshes and the IK targets that seat one on the other, with the same IK system as
## the player's AnimationController (set_targets → create_ik → enable_ik). Shared by
## NPCRiderEntity (as its VisualRoot), the garage preview and the tricks-menu TrickDemo. Plays trick
## anims through the same TrickAnimator as the player.
class_name RiderVisual extends Node3D

const _SHOTGUN_FIRE_FADE_SPEED := 20.0

## Null on a car NPC, which drops both skins in its _enter_tree.
@onready var bike_skin: BikeSkin = get_node_or_null("BikeSkin")
@onready var character_skin: CharacterSkin = get_node_or_null("CharacterSkin")
@onready var _butt_target: Marker3D = %ButtTarget
@onready var _chest_target: Marker3D = %ChestTarget
@onready var _head_target: Marker3D = %HeadTarget
@onready var _left_hand_target: Marker3D = %LeftHandTarget
@onready var _right_hand_target: Marker3D = %RightHandTarget
@onready var _left_foot_target: Marker3D = %LeftFootTarget
@onready var _right_foot_target: Marker3D = %RightFootTarget
@onready var _left_arm_magnet: Marker3D = %LeftArmMagnet
@onready var _right_arm_magnet: Marker3D = %RightArmMagnet
@onready var _left_leg_magnet: Marker3D = %LeftLegMagnet
@onready var _right_leg_magnet: Marker3D = %RightLegMagnet
@onready var _rider_vfx: RiderVFX = %RiderVFX

## Race bots' item anims, copied from AnimationController; they need the bat / shotgun props under
## IKTargets, which only NPCRiderEntity adds. The shotgun equip pose holds while true, reverses to
## hidden when cleared.
var shotgun_held: bool = false

## Rider pose is fixed per bike definition, so these resolve once in seat() rather
## than being rebuilt every tick — four Basis.from_euler calls plus a node lookup per
## rider per tick, all for values that never change.
var _hb_parent: Node3D
var _left_hand_local: Transform3D
var _right_hand_local: Transform3D
var _left_foot_local: Transform3D
var _right_foot_local: Transform3D

var _anim_runner: CustomAnimPlayer
var _tricks: TrickAnimator
## [marker, rest_pos, rest_rot, pos_track, rot_track] per IK marker. Hands and feet have a null rest:
## they rest wherever sync_targets() put them.
var _anim_markers: Array = []
## Track paths the markers take as deltas, so apply_to_nodes leaves them alone.
var _pose_tracks: Dictionary = {}

## Item anims, copied from AnimationController for race bots (see shotgun_held).
var _bat_swing_anim: Animation
var _bat_swing_layer: CustomAnimPlayer.Layer
var _shotgun_equip_anim: Animation
var _shotgun_fire_anim: Animation
var _shotgun_equip_layer: CustomAnimPlayer.Layer


## Seat the rider on the bike's skin_definition. Call again after either skin rebuilds.
func seat() -> void:
	var def := bike_skin.skin_definition
	var ik_ctrl: IKController = character_skin.ik_controller
	_butt_target.position = def.seat_marker_position
	ik_ctrl.set_targets(
		_butt_target,
		_left_hand_target,
		_right_hand_target,
		_left_foot_target,
		_right_foot_target,
		_chest_target,
		_head_target,
		_left_arm_magnet,
		_right_arm_magnet,
		_left_leg_magnet,
		_right_leg_magnet
	)
	_apply_rider_pose_from_definition(def)
	ik_ctrl.create_ik()
	character_skin.enable_ik()
	_init_tricks()

	_hb_parent = bike_skin.steering_handlebar_marker.get_parent() as Node3D
	_left_hand_local = Transform3D(
		Basis.from_euler(def.left_hand_rotation), def.left_hand_position
	)
	_right_hand_local = Transform3D(
		Basis.from_euler(def.right_hand_rotation), def.right_hand_position
	)
	_left_foot_local = Transform3D(
		Basis.from_euler(def.left_foot_rotation), def.left_foot_position
	)
	_right_foot_local = Transform3D(
		Basis.from_euler(def.right_foot_rotation), def.right_foot_position
	)
	sync_targets()


## Same math as AnimationController._sync_targets_from_bike: hands anchored to
## the steering rotation node, feet to the bike skin, from saved definition
## transforms.
func sync_targets() -> void:
	# Locals and the handlebar parent are cached in seat() — only the two parent
	# global_transforms actually change per tick, so read each once.
	var hb_global := _hb_parent.global_transform
	var peg_global := bike_skin.global_transform

	_left_hand_target.global_transform = hb_global * _left_hand_local
	_right_hand_target.global_transform = hb_global * _right_hand_local
	_left_foot_target.global_transform = peg_global * _left_foot_local
	_right_foot_target.global_transform = peg_global * _right_foot_local


## Rider pose from definition — ZERO means "not yet authored", skip those
## (same convention as PlayerEntity._apply_rider_pose_from_definition).
func _apply_rider_pose_from_definition(def: BikeSkinDefinition) -> void:
	if def.chest_position != Vector3.ZERO:
		_chest_target.position = def.chest_position
	if def.chest_rotation != Vector3.ZERO:
		_chest_target.rotation = def.chest_rotation
	if def.head_position != Vector3.ZERO:
		_head_target.position = def.head_position
	if def.head_rotation != Vector3.ZERO:
		_head_target.rotation = def.head_rotation
	if def.left_arm_magnet_position != Vector3.ZERO:
		_left_arm_magnet.position = def.left_arm_magnet_position
	if def.right_arm_magnet_position != Vector3.ZERO:
		_right_arm_magnet.position = def.right_arm_magnet_position
	if def.left_leg_magnet_position != Vector3.ZERO:
		_left_leg_magnet.position = def.left_leg_magnet_position
	if def.right_leg_magnet_position != Vector3.ZERO:
		_right_leg_magnet.position = def.right_leg_magnet_position


## Rest pose the trick anims add onto, captured fresh each seat() from the definition.
func _init_tricks() -> void:
	if _anim_runner == null:
		_anim_runner = CustomAnimPlayer.new()
		add_child(_anim_runner)
		_tricks = TrickAnimator.new(_anim_runner)
		_bat_swing_anim = TrickAnimator.load_anim("bat_swing")
		_shotgun_equip_anim = TrickAnimator.load_anim("shotgun_equip")
		_shotgun_fire_anim = TrickAnimator.load_anim("shotgun_fire")
	stop_tricks()

	_anim_markers.clear()
	var synced := [_left_hand_target, _right_hand_target, _left_foot_target, _right_foot_target]
	for marker: Marker3D in [
		_butt_target,
		_chest_target,
		_head_target,
		_left_arm_magnet,
		_right_arm_magnet,
		_left_leg_magnet,
		_right_leg_magnet,
	] + synced:
		var pos_track := NodePath("IKTargets/%s:position" % marker.name)
		var rot_track := NodePath("IKTargets/%s:rotation" % marker.name)
		var rested := marker not in synced
		_anim_markers.append([
			marker,
			marker.position if rested else null,
			marker.rotation if rested else null,
			pos_track,
			rot_track,
		])
		_pose_tracks[pos_track] = true
		_pose_tracks[rot_track] = true


## Drop every trick at once, back to the rest pose. Rewinds first so a trick cut mid-flight doesn't
## leave its non-pose tracks (kickflip's BikeSkin rotation) frozen, like AnimationController.
func stop_tricks() -> void:
	_anim_runner.stop_all_and_reset(self, _pose_tracks)
	_tricks.clear()
	bike_skin.pivot_spin()
	_rider_vfx.stop_all()
	_bat_swing_layer = null
	_shotgun_equip_layer = null


## Anything for update_tricks to play; otherwise sync_targets alone poses the rider.
func is_animating() -> bool:
	return shotgun_held or !_anim_runner.get_layers().is_empty()


## Same entry points as TrickController's trick_started / trick_ended.
func start_trick(trick: TrickController.Trick) -> void:
	_tricks.start(trick)


func end_trick(trick: TrickController.Trick) -> void:
	_tricks.end(trick)


## Any anim by itself, e.g. a trailer-only trick that TrickController doesn't know. Tracks add onto
## the rest pose as deltas from their t=0 key.
func play_anim(anim: Animation) -> void:
	_anim_runner.play(anim, 1.0, false)


## Advance trick anims. The owner calls it per frame while tricks can play.
func update_tricks(delta: float) -> void:
	_update_shotgun_anim()
	_anim_runner.tick(delta)
	# Rest pose off the unflipped bike, else hands and feet chase a flip's spin (the player's don't).
	bike_skin.transform = Transform3D.IDENTITY
	sync_targets()
	for entry in _anim_markers:
		var marker: Marker3D = entry[0]
		var rest_pos: Vector3 = marker.position if entry[1] == null else entry[1]
		var rest_rot: Vector3 = marker.rotation if entry[2] == null else entry[2]
		marker.position = rest_pos + _anim_runner.sample_vec3(entry[3])
		marker.rotation = rest_rot + _anim_runner.sample_vec3(entry[4])
	# Same per-trick torso shift as AnimationController._apply_anim_deltas.
	var torso_offset := _tricks.torso_offset()
	for marker: Marker3D in [_butt_target, _chest_target, _head_target]:
		marker.position += torso_offset
	_anim_runner.apply_to_nodes(self, _pose_tracks)
	bike_skin.pivot_spin()


## AnimationController.play_bat_swing: loop the bat_swing anim (rider pose + bat mesh) for
## `duration`, then fade.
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


## AnimationController.play_shotgun_fire, minus the tracers (the owner fires those): fire on top of
## the held equip pose, then unequip.
func play_shotgun_fire() -> void:
	if _shotgun_fire_anim == null:
		return
	_anim_runner.play(_shotgun_fire_anim, 1.0, false, _SHOTGUN_FIRE_FADE_SPEED)
	await get_tree().create_timer(_shotgun_fire_anim.length).timeout
	shotgun_held = false


## AnimationController._update_shotgun_anim: equip and hold while shotgun_held, else reverse to t=0
## (hidden) and fade.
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

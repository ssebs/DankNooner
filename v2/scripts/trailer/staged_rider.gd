extends Node3D
## A bike and rider for staged trailer shots: no physics (bar crash()), netcode or AI. An AnimationPlayer keys
## position / rotation (+Z is forward) and `boosting`; the public funcs below are method keys.
## Skins and rider poses only show when the shot runs.
##
## Edit a shot in shot_stunt_city.tscn: Stunt/AnimationPlayer, "shot". Keys save to
## backflip_to_smith_anims.tres. New stunt: duplicate backflip_to_smith.tscn and its anims .tres. New
## map: duplicate shot_stunt_city.tscn, swap the level instance and move the stunt. F6 previews; with
## Movie Maker on, it renders and quits when the animation ends.

@export var bike_definition: BikeSkinDefinition
@export var bike_colors: ColorMod
@export var character_definition: CharacterSkinDefinition
@export var boosting: bool = false

## Trailer-only rider anims, for tricks the game doesn't have.
const TRAILER_ANIMS: AnimationLibrary = preload("res://scripts/trailer/trailer_rider_anims.tres")

@onready var _rider: RiderVisual = %RiderVisual
@onready var _boost_trail: BoostTrail = %BoostTrail
@onready var _shotgun_tracers: ShotgunTracers = %ShotgunTracers
@onready var _prev_pos: Vector3 = global_position


func _ready() -> void:
	var bike := bike_definition.duplicate() as BikeSkinDefinition
	var mods: Array[BikeMod] = [bike_colors]
	bike.mods = mods
	_rider.bike_skin.skin_definition = bike
	_rider.character_skin.skin_definition = character_definition
	_rider.bike_skin.apply_definition()
	_rider.character_skin.apply_definition()
	_rider.seat()


func _process(delta: float) -> void:
	var speed := global_position.distance_to(_prev_pos) / delta
	_prev_pos = global_position
	_rider.bike_skin.rotate_wheels(speed, speed, delta)
	_rider.update_tricks(delta)
	_boost_trail.emitting = boosting


## Takes a TrickController.Trick name, e.g. "HEEL_CLICKER". Flips and grinds have no rider anim:
## key the rotation instead.
func start_trick(trick: String) -> void:
	_rider.start_trick(TrickController.str_to_trick(trick))


## Only tricks that hold their pose (HIGH_CHAIR, T_POSE, ...) need ending.
func end_trick(trick: String) -> void:
	_rider.end_trick(TrickController.str_to_trick(trick))


## Plays a rider anim once by name, from TRAILER_ANIMS or else the game's library (TrickAnimator).
func play_anim(anim_name: String) -> void:
	if TRAILER_ANIMS.has_animation(anim_name):
		_rider.play_anim(TRAILER_ANIMS.get_animation(anim_name))
	else:
		_rider.play_anim(TrickAnimator.load_anim(anim_name))


## Key it at least 0.3s before fire_shotgun, which puts the gun away again.
func draw_shotgun() -> void:
	_rider.shotgun_held = true


## Cosmetic: key crash() on the target just after, once the tracers reach it. `target` is relative to
## this rider, e.g. "../Pack2".
func fire_shotgun(target: NodePath) -> void:
	_rider.play_shotgun_fire()
	_shotgun_tracers.fire(true, (get_node(target) as Node3D).global_position)


## Ragdolls the rider at `launch_velocity` (m/s, world space). Key the riderless bike's fall yourself.
## Lasts until the shot ends. `spin` (rad/s, world axes) tumbles the body, else it flies stiffly.
func crash(launch_velocity: Vector3, spin := Vector3.ZERO) -> void:
	set_process(false)
	_boost_trail.emitting = false
	_rider.stop_tricks()
	await _bake_ik_pose()
	_rider.character_skin.start_ragdoll(launch_velocity)
	var ragdoll := _rider.character_skin.ragdoll_controller
	var hips := ragdoll.get_hips_global_position()
	for bone: PhysicalBone3D in ragdoll.skel_root.get_children():
		bone.linear_velocity += spin.cross(bone.global_position - hips)
		bone.angular_velocity = spin


## IK poses only exist inside the skeleton's update, so without this the ragdoll starts in a T-pose.
func _bake_ik_pose() -> void:
	var skeleton := _rider.character_skin.skel_3d
	await skeleton.skeleton_updated
	var poses: Array[Transform3D] = []
	for i in skeleton.get_bone_count():
		poses.append(skeleton.get_bone_pose(i))
	# The skeleton rolls the IK back right after this signal
	await get_tree().process_frame
	_rider.character_skin.disable_ik()
	for i in poses.size():
		skeleton.set_bone_pose(i, poses[i])
	# The physical bones pick the pose up on the next update
	await skeleton.skeleton_updated

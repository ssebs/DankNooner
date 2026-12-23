extends Node3D
## A bike and rider for staged trailer shots: no physics, netcode or AI. An AnimationPlayer keys
## position / rotation (+Z is forward) and `boosting`; start_trick / end_trick are method keys.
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

@onready var _rider: RiderVisual = %RiderVisual
@onready var _boost_trail: BoostTrail = %BoostTrail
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

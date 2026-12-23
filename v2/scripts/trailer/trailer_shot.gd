extends Node3D
## Root of a trailer shot: a real level plus a stunt. Puts the level's events in their free roam
## state (arrows, checkpoints and start zones hidden), which GamemodeManager does in the game.


func _ready() -> void:
	for circle: EventStartCircle in get_tree().get_nodes_in_group(UtilsConstants.GROUPS["EventCircles"]):
		circle.set_active_event(null)

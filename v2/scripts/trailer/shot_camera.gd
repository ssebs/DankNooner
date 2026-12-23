@tool
extends Camera3D
## Trailer camera that stays `offset` from `target` and looks at it. Key `offset` to move around the
## rider, or key `target` to cut to another. Keep it below the AnimationPlayer in the tree, or it
## trails the target by a frame.

## Leave empty to key the camera's own transform instead (static or fly-by shots).
@export var target: Node3D
@export var offset := Vector3(-5.0, 1.5, -5.0)
## Point to look at, relative to the target.
@export var look_offset := Vector3(0.0, 0.8, 0.0)


func _process(_delta: float) -> void:
	# Null is valid: the transform is keyed directly
	if target == null:
		return
	global_position = target.global_position + offset
	look_at(target.global_position + look_offset)

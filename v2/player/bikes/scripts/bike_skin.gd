@tool
class_name BikeSkin extends Node3D

@export var skin_definition: BikeSkinDefinition:
	set(value):
		skin_definition = value
		if Engine.is_editor_hint() and is_node_ready():
			apply_definition()

@export_tool_button("Save skin to u:disk") var save_skin_btn = _save_skin_to_disk
@export var skin_name_for_loading_test = "sport_default"
@export_tool_button("Load skin from u:disk") var load_skin_btn = _load_skin_to_disk

const LENGTH: float = 2.0
const WHEEL_SPIN_MULTIPLIER: float = 3.0
const STEERING_VISUAL_MULTIPLIER: float = 1.0
const STEERING_LERP_SPEED: float = 10.0
const BRAKE_LIGHT_ENERGY_MULTIPLIER: float = 2.0
## Bike-local point flip / shuvit anims spin the skin about. Its origin is the ground between the
## wheels, which would swing the bike out from under the rider.
const SPIN_PIVOT := Vector3(0.0, 0.5, 0.0)

@onready var mesh_node: Node3D = %MeshNode

var mesh_skin: SkinColor
var steering_handlebar_marker: Marker3D


func _ready():
	apply_definition()


func has_steering() -> bool:
	return mesh_skin != null and mesh_skin.steering_rotation_node != null


func get_steering_pivot_local() -> Vector3:
	var mesh_xform = mesh_node.transform * mesh_skin.transform
	return mesh_xform * mesh_skin.steering_rotation_node.position


func get_steering_rotation() -> Vector3:
	return mesh_skin.steering_rotation_node.rotation


func rotate_steering(roll_angle: float, delta: float, lerp_speed: float = STEERING_LERP_SPEED):
	if not has_steering():
		return
	var target = - mesh_skin.steering_rot_axis * roll_angle * STEERING_VISUAL_MULTIPLIER
	mesh_skin.steering_rotation_node.rotation = mesh_skin.steering_rotation_node.rotation.lerp(
		target, minf(lerp_speed * delta, 1.0)
	)


func rotate_wheels(front_speed: float, rear_speed: float, delta: float, is_in_wheelie: bool = false):
	if mesh_skin == null:
		return
	var axis = - mesh_skin.wheel_rot_axis * WHEEL_SPIN_MULTIPLIER * delta
	if mesh_skin.front_wheel_node:
		if is_in_wheelie:
			mesh_skin.front_wheel_node.rotation.x = lerpf(
				mesh_skin.front_wheel_node.rotation.x, 0.0, WHEEL_SPIN_MULTIPLIER * delta
			)
		else:
			mesh_skin.front_wheel_node.rotation += axis * front_speed
	if mesh_skin.rear_wheel_node:
		mesh_skin.rear_wheel_node.rotation += axis * rear_speed


## Call after anims write rotation: offsets position so the spin turns about SPIN_PIVOT.
func pivot_spin() -> void:
	position = SPIN_PIVOT - basis * SPIN_PIVOT


## Scales the taillight's authored emission up by brake input (0..1).
func update_brake_light(brake_amount: float):
	# Not every bike has a taillight authored yet
	if mesh_skin == null or mesh_skin.taillight_material == null:
		return
	var base_energy := mesh_skin.taillight_slot.standard_material.emission_energy_multiplier
	mesh_skin.taillight_material.emission_energy_multiplier = (
		base_energy * lerpf(1.0, BRAKE_LIGHT_ENERGY_MULTIPLIER, brake_amount)
	)


#region resource/definition
func apply_definition():
	_spawn_mesh()
	mesh_skin.update_all_colors(skin_definition.colors)
	_apply_mods()
	_create_steering_handlebar_proxy()
	if Engine.is_editor_hint():
		mesh_skin.owner = self


func _apply_mods():
	for mod in skin_definition.mods:
		if mod == null:
			continue
		mod.apply(self)


func _save_skin_to_disk():
	skin_definition.save_to_disk()


func _load_skin_to_disk():
	skin_definition.skin_name = skin_name_for_loading_test
	skin_definition.load_from_disk()


#endregion


## Zero-offset Marker3D child of the mesh's steering rotation node. AnimationController's
## hand sync uses `steering_handlebar_marker.get_parent()` (i.e. the steering rotation node)
## as the parent space for saved hand_position/rotation values, so the marker itself only
## exists to expose that parent — its own transform is unused.
func _create_steering_handlebar_proxy():
	if not has_steering():
		steering_handlebar_marker = null
		return
	var proxy = Marker3D.new()
	proxy.name = "SteeringHandleBarProxy"
	mesh_skin.steering_rotation_node.add_child(proxy)
	steering_handlebar_marker = proxy


#region mesh init
func _spawn_mesh():
	for child in mesh_node.get_children():
		child.queue_free()
	mesh_skin = skin_definition.mesh_res.instantiate()
	mesh_node.add_child(mesh_skin)

	mesh_skin.scale *= skin_definition.mesh_scale_multiplier
	mesh_skin.position += skin_definition.mesh_position_offset
	mesh_skin.rotation_degrees += skin_definition.mesh_rotation_offset_degrees


#endregion


func _get_configuration_warnings() -> PackedStringArray:
	var issues = []
	if skin_definition == null:
		issues.append("skin_definition must be set")
	return issues

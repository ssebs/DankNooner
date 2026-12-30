## The minimap's simplified map: MapBaker's texture of the level, placed in world metres (x, z).
## Replaces the camera render on levels with a baked TrafficNetwork.
class_name MapDrawing extends Control

# Metres the texture's edge texels are stretched past it, so the sea or land carries on
const OVERSCAN := 2000.0

@onready var _world: Node2D = %World
@onready var _ground: Sprite2D = %Ground


func _ready():
	var ground_material: ShaderMaterial = _ground.material
	ground_material.set_shader_parameter("water_color", UtilsConstants.MAP_WATER)
	ground_material.set_shader_parameter("land_color", UtilsConstants.MAP_LAND)
	ground_material.set_shader_parameter("building_color", UtilsConstants.MAP_BUILDING)
	ground_material.set_shader_parameter("road_color", UtilsConstants.UI_GLASS)
	ground_material.set_shader_parameter("edge_color", UtilsConstants.UI_BLUE)


func build(network: TrafficNetworkData) -> void:
	var size_metres := network.map_texture.get_size() * MapBaker.CELL
	_ground.texture = network.map_texture
	_ground.scale = Vector2.ONE * MapBaker.CELL
	_ground.position = network.map_origin - Vector2.ONE * OVERSCAN
	_ground.region_rect = Rect2(Vector2.ZERO, size_metres).grow(OVERSCAN)
	_ground.region_rect.position /= MapBaker.CELL
	_ground.region_rect.size /= MapBaker.CELL
	_ground.material.set_shader_parameter("size_metres", size_metres)


## Line the drawing up with where `camera` would have rendered it.
func follow(camera: Camera3D) -> void:
	var origin := camera.unproject_position(Vector3.ZERO)
	_world.transform = Transform2D(
		camera.unproject_position(Vector3.RIGHT) - origin,
		camera.unproject_position(Vector3.BACK) - origin,
		origin
	)


static func to_map(pos: Vector3) -> Vector2:
	return Vector2(pos.x, pos.z)

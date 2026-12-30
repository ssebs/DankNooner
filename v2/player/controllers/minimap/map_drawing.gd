## The minimap's simplified map: traffic roads and building footprints, drawn once in world metres
## (x, z) and only moved after that. Replaces the camera render on levels with a baked TrafficNetwork.
class_name MapDrawing extends ColorRect

const COLOR_ROAD := UtilsConstants.UI_BLUE_DIM
const COLOR_BUILDING := UtilsConstants.UI_TRACK
# A bit over a lane, so neighbouring lanes merge into one road
const LANE_DRAW_WIDTH := 6.0
# Render layer 2, see Architecture.md "Minimap layer"
const MINIMAP_LAYER := 2
# Lower is kerbs, ramps and floors; wider is terrain or an event arena
const BUILDING_MIN_HEIGHT := 3.0
const BUILDING_MAX_WIDTH := 150.0

@onready var _world: Node2D = %World

var _road_lines := PackedVector2Array()
var _building_corners := PackedVector2Array()


func _ready():
	color = UtilsConstants.UI_GLASS
	_world.draw.connect(_draw_world)


func build(level: LevelDefinition, network: TrafficNetworkData) -> void:
	_road_lines.clear()
	for lane in network.lanes:
		for i in range(1, lane.points.size()):
			_road_lines.append(to_map(lane.points[i - 1]))
			_road_lines.append(to_map(lane.points[i]))
	_building_corners.clear()
	for mesh: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false):
		if mesh.layers & MINIMAP_LAYER and mesh.is_visible_in_tree() and mesh.mesh != null:
			_add_building(mesh)
	_world.queue_redraw()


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


func _add_building(mesh: MeshInstance3D) -> void:
	var box := mesh.get_aabb()
	var xform := mesh.global_transform
	var size := box.size * xform.basis.get_scale()
	# Tilted boxes are ramps
	var upright := xform.basis.y.normalized().dot(Vector3.UP) > 0.98
	if !upright or size.y < BUILDING_MIN_HEIGHT or maxf(size.x, size.z) > BUILDING_MAX_WIDTH:
		return
	for corner in [Vector3.ZERO, Vector3.RIGHT, Vector3(1, 0, 1), Vector3.BACK]:
		_building_corners.append(to_map(xform * (box.position + box.size * corner)))


# One canvas command each, so a whole city is two draws
func _draw_world() -> void:
	if !_building_corners.is_empty():
		var indices := PackedInt32Array()
		for i in range(0, _building_corners.size(), 4):
			indices.append_array([i, i + 1, i + 2, i, i + 2, i + 3])
		RenderingServer.canvas_item_add_triangle_array(
			_world.get_canvas_item(), indices, _building_corners, [COLOR_BUILDING]
		)
	if !_road_lines.is_empty():
		_world.draw_multiline(_road_lines, COLOR_ROAD, LANE_DRAW_WIDTH)

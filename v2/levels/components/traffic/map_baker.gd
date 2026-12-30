@tool
## Editor only: bakes the texture MapDrawing shows, looking down on a level. Red is land, green
## buildings and blue road. Run by TrafficNetwork's Bake.
class_name MapBaker

# Metres per texel
const CELL := 1.0
# Kept around the level, so its edges aren't on the texture's
const MARGIN := 40.0
# Where in a cell to sample. Off-centre, as rays slip through mesh seams, which sit on round numbers
const SAMPLE := Vector2(0.37, 0.41)
const RAY_TOP := 500.0
const RAY_BOTTOM := -100.0
# Render layer 2, see Architecture.md "Minimap layer"
const MINIMAP_LAYER := 2
# Lower is kerbs, ramps and floors; wider is terrain or an event arena
const BUILDING_MIN_HEIGHT := 3.0
const BUILDING_MAX_WIDTH := 150.0
# Thinner is a wall or a pole
const BUILDING_MIN_WIDTH := 3.0
# A bit over half a lane, so neighbouring lanes merge into one road
const LANE_RADIUS := 4.25
# Physics layers, see project.godot
const LAYER_DEFAULT := 1
const LAYER_UNSTABLE := 1 << 4
const LAYER_ROAD := 1 << 6

var _space: PhysicsDirectSpaceState3D
var _bounds: Rect2
var _buildings: Array[PackedVector2Array] = []
# Water has no collision, so it's looked up in the mesh: [TriangleMesh, world to mesh transform]
var _waters: Array[Array] = []


## Sets data's map_texture (not saved yet) and map_origin.
func bake(level: Node3D, data: TrafficNetworkData) -> void:
	_space = level.get_world_3d().direct_space_state
	_bounds = Rect2(MapDrawing.to_map(data.lanes[0].points[0]), Vector2.ZERO)
	_sort_meshes(level)
	_bounds = _bounds.grow(MARGIN)
	var size := Vector2i((_bounds.size / CELL).ceil())
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
	for y in size.y:
		for x in size.x:
			image.set_pixel(x, y, _ground_at(_bounds.position + (Vector2(x, y) + SAMPLE) * CELL))
	# Not all asphalt is on the road layer: some intersections and the racetrack aren't
	for lane in data.lanes:
		_draw_lane(image, lane.points)
	for building in _buildings:
		_fill_building(image, building)
	image.generate_mipmaps()
	data.map_texture = ImageTexture.create_from_image(image)
	data.map_origin = _bounds.position


func _sort_meshes(level: Node3D) -> void:
	# Event props only show while their event runs
	var props: Array[Node] = []
	for event: GameModeEvent in level.find_children("*", "GameModeEvent", true, false):
		props.append_array(event.props)
	for mesh: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false):
		if !(mesh.layers & MINIMAP_LAYER and mesh.is_visible_in_tree() and mesh.mesh != null):
			continue
		if props.any(func(prop: Node): return prop.is_ancestor_of(mesh)):
			continue
		var box := mesh.global_transform * mesh.get_aabb()
		if maxf(box.size.x, box.size.z) <= BUILDING_MAX_WIDTH:
			_add_building(mesh)
		elif _collision_layer(mesh) == 0:
			_waters.append(
				[mesh.mesh.generate_triangle_mesh(), mesh.global_transform.affine_inverse()]
			)
		else:
			_bounds = _bounds.merge(
				Rect2(MapDrawing.to_map(box.position), MapDrawing.to_map(box.size))
			)


## Of the body a mesh is the visual for: its parent on props, its child on imported terrain. 0 if none.
func _collision_layer(mesh: MeshInstance3D) -> int:
	if mesh.get_parent() is CollisionObject3D:
		return mesh.get_parent().collision_layer
	for child in mesh.get_children():
		if child is CollisionObject3D:
			return child.collision_layer
	return 0


func _add_building(mesh: MeshInstance3D) -> void:
	var box := mesh.get_aabb()
	var xform := mesh.global_transform
	# Tilted boxes are ramps
	var upright := xform.basis.y.normalized().dot(Vector3.UP) > 0.98
	var size := box.size * xform.basis.get_scale()
	if (
		!upright
		or size.y < BUILDING_MIN_HEIGHT
		or minf(size.x, size.z) < BUILDING_MIN_WIDTH
	):
		return
	var corners := PackedVector2Array()
	for corner in [Vector3.ZERO, Vector3.RIGHT, Vector3(1, 0, 1), Vector3.BACK]:
		corners.append(MapDrawing.to_map(xform * (box.position + box.size * corner)))
	_buildings.append(corners)


func _ground_at(pos: Vector2) -> Color:
	var top := Vector3(pos.x, RAY_TOP, pos.y)
	var bottom := Vector3(pos.x, RAY_BOTTOM, pos.y)
	# The default layer has roofs on it too, so it only counts where there's no terrain or road:
	# streets are holes in the terrain
	var query := PhysicsRayQueryParameters3D.create(top, bottom, LAYER_UNSTABLE | LAYER_ROAD)
	var hit := _space.intersect_ray(query)
	if hit.is_empty():
		query.collision_mask = LAYER_DEFAULT
		hit = _space.intersect_ray(query)
	if hit.is_empty() or _is_under_water(hit.position):
		return Color.BLACK
	return Color.MAGENTA if hit.collider.collision_layer & LAYER_ROAD else Color.RED


func _is_under_water(pos: Vector3) -> bool:
	return _waters.any(
		func(water): return !water[0].intersect_ray(water[1] * pos, Vector3.UP).is_empty()
	)


func _draw_lane(image: Image, points: PackedVector3Array) -> void:
	for i in range(1, points.size()):
		var from := (MapDrawing.to_map(points[i - 1]) - _bounds.position) / CELL
		var to := (MapDrawing.to_map(points[i]) - _bounds.position) / CELL
		var box := Rect2i(Rect2(from, Vector2.ZERO).expand(to).grow(LANE_RADIUS / CELL + 1.0))
		for y in range(box.position.y, box.end.y):
			for x in range(box.position.x, box.end.x):
				var pos := Vector2(x, y) + SAMPLE
				var nearest := Geometry2D.get_closest_point_to_segment(pos, from, to)
				if pos.distance_to(nearest) * CELL < LANE_RADIUS:
					image.set_pixel(x, y, Color.MAGENTA)


func _fill_building(image: Image, corners: PackedVector2Array) -> void:
	var box := Rect2(corners[0], Vector2.ZERO)
	for corner in corners:
		box = box.expand(corner)
	var from := Vector2i((box.position - _bounds.position) / CELL)
	var to := Vector2i((box.end - _bounds.position) / CELL)
	for y in range(maxi(from.y, 0), mini(to.y + 1, image.get_height())):
		for x in range(maxi(from.x, 0), mini(to.x + 1, image.get_width())):
			var pos := _bounds.position + (Vector2(x, y) + SAMPLE) * CELL
			var ground := image.get_pixel(x, y)
			# Roads stay on top: arches and gantries span them
			if ground.b == 0.0 and Geometry2D.is_point_in_polygon(pos, corners):
				image.set_pixel(x, y, Color(ground.r, 1.0, 0.0))

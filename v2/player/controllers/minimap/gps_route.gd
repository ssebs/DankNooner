## The local player's waypoint and the line to it, in MapDrawing's world metres. Local only.
class_name GpsRoute extends Line2D

## Metres from the waypoint that count as arriving.
@export var arrive_distance: float = 20.0
## Metres off the line before looking for a new route.
@export var reroute_distance: float = 35.0
## Least seconds between searches while off the line.
@export var reroute_interval: float = 1.0

# Route points searched ahead of the rider for their progress, so a route crossing itself can't skip
const LOOK_AHEAD := 40

var waypoint: Vector3
var has_waypoint: bool = false

# Null on levels with no baked TrafficNetwork: no GPS there
var _router: TrafficRouter
var _route := PackedVector2Array()
var _progress: int = 0
var _reroute_wait: float = 0.0


func _ready():
	default_color = UtilsConstants.UI_MAGENTA


func setup(network: TrafficNetworkData) -> void:
	clear_waypoint()
	_router = null if network == null else TrafficRouter.new(network)


func can_route() -> bool:
	return _router != null


func set_waypoint(pos: Vector3, rider: Node3D) -> void:
	waypoint = _router.nearest_road_point(pos)
	has_waypoint = true
	_search(rider)


func clear_waypoint() -> void:
	has_waypoint = false
	_route.clear()
	clear_points()


## Eat the line up behind the rider; reroute once they leave it.
func track(rider: Node3D, delta: float) -> void:
	if !has_waypoint:
		return
	var pos := MapDrawing.to_map(rider.global_position)
	if pos.distance_to(MapDrawing.to_map(waypoint)) < arrive_distance:
		clear_waypoint()
		return
	var nearest := _progress
	var nearest_dist := INF
	for i in range(_progress, mini(_progress + LOOK_AHEAD, _route.size())):
		var dist := pos.distance_to(_route[i])
		if dist < nearest_dist:
			nearest = i
			nearest_dist = dist
	_reroute_wait -= delta
	if nearest_dist > reroute_distance:
		if _reroute_wait <= 0.0:
			_search(rider)
	elif nearest != _progress:
		_progress = nearest
		points = _route.slice(_progress)


func _search(rider: Node3D) -> void:
	_reroute_wait = reroute_interval
	_progress = 0
	_route.clear()
	for point in _router.find_route(rider.global_position, -rider.global_basis.z, waypoint):
		_route.append(MapDrawing.to_map(point))
	points = _route

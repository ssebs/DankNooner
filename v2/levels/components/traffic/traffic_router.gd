class_name TrafficRouter extends AStar3D

## GPS routes over a level's baked traffic lanes. Each lane is one AStar3D point, connected to its
## successors (drive on) and neighbors (change lanes).

const SAMPLE_SPACING := 2.0
# Lanes this close to the nearest one are the same road, so either direction will do
const SAME_ROAD := 30.0
# Samples averaged either side of each point: turns a lane change's sideways step into a drift
const SMOOTH_SAMPLES := 8

var _network: TrafficNetworkData


func _init(network: TrafficNetworkData):
	_network = network
	for i in network.lanes.size():
		add_point(i, network.lanes[i].points[-1])
	for i in network.lanes.size():
		for next in network.lanes[i].successors:
			connect_points(i, next, false)
		for side in network.lanes[i].neighbors:
			connect_points(i, side, false)


## Driving into the next lane costs its length; changing lanes only the gap between them.
func _compute_cost(from: int, to: int) -> float:
	if to in _network.lanes[from].neighbors:
		return get_point_position(from).distance_to(get_point_position(to))
	return _network.lane_curve(to).get_baked_length()


func nearest_road_point(pos: Vector3) -> Vector3:
	return _network.lane_curve(_nearest_lane(pos)).get_closest_point(pos)


## Smoothed points along the shortest legal route, setting off the way `facing` points. Empty when
## there's none: `to` is just behind on a road with no way back round.
func find_route(from: Vector3, facing: Vector3, to: Vector3) -> PackedVector3Array:
	var start := _nearest_lane(from)
	if _heading(start, from).dot(facing) < 0.0:
		var other_side := _opposite_lane(start, from)
		if other_side >= 0:
			start = other_side
	var goal := _nearest_lane(to)
	var best: Array[int] = []
	var best_cost := INF
	for end: int in [goal, _opposite_lane(goal, to)]:
		if end < 0:
			continue
		var lanes := _drop_lane_changes(get_id_path(start, end))
		if lanes.is_empty() or (lanes.size() == 1 and _offset(end, to) < _offset(end, from)):
			continue
		var cost := _offset(end, to) - _offset(lanes[0], from)
		for lane: int in lanes.slice(0, -1):
			cost += _network.lane_curve(lane).get_baked_length()
		if cost < best_cost:
			best = lanes
			best_cost = cost
	return _smooth(_sample(best, from, to))


# Nearest road lane, optionally only those heading along `heading`. -1 if none do
func _nearest_lane(pos: Vector3, heading := Vector3.ZERO) -> int:
	var best := -1
	var best_dist := INF
	for i in _network.lanes.size():
		if _network.lanes[i].junction >= 0:
			continue
		var dist := pos.distance_squared_to(_network.lane_curve(i).get_closest_point(pos))
		if dist < best_dist and _heading(i, pos).dot(heading) >= 0.0:
			best = i
			best_dist = dist
	return best


# The lane coming the other way on the same road, or -1 on a one-way road
func _opposite_lane(lane: int, pos: Vector3) -> int:
	var on_road := _network.lane_curve(lane).get_closest_point(pos)
	var other := _nearest_lane(on_road, -_heading(lane, pos))
	if other < 0 or _network.lane_curve(other).get_closest_point(on_road).distance_to(on_road) > SAME_ROAD:
		return -1
	return other


func _heading(lane: int, pos: Vector3) -> Vector3:
	var curve := _network.lane_curve(lane)
	var offset := _offset(lane, pos)
	return curve.sample_baked(offset + 1.0) - curve.sample_baked(offset - 1.0)


func _offset(lane: int, pos: Vector3) -> float:
	return _network.lane_curve(lane).get_closest_offset(pos)


# A lane left sideways covers the same road as the one moved into, so only the last is driven
func _drop_lane_changes(path: PackedInt64Array) -> Array[int]:
	var lanes: Array[int] = []
	for i in path.size():
		if i + 1 == path.size() or path[i + 1] not in _network.lanes[path[i]].neighbors:
			lanes.append(path[i])
	return lanes


func _sample(lanes: Array[int], from: Vector3, to: Vector3) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in lanes.size():
		var curve := _network.lane_curve(lanes[i])
		var start := _offset(lanes[i], from) if i == 0 else 0.0
		var end := _offset(lanes[i], to) if i == lanes.size() - 1 else curve.get_baked_length()
		for offset in range(0, ceili(end - start), int(SAMPLE_SPACING)):
			points.append(curve.sample_baked(start + offset))
		if i == lanes.size() - 1:
			points.append(curve.sample_baked(end))
	return points


# Moving average; the window shrinks toward the ends so they stay put
func _smooth(points: PackedVector3Array) -> PackedVector3Array:
	var smoothed := PackedVector3Array()
	for i in points.size():
		var reach := mini(SMOOTH_SAMPLES, mini(i, points.size() - 1 - i))
		var sum := Vector3.ZERO
		for k in range(i - reach, i + reach + 1):
			sum += points[k]
		smoothed.append(sum / (reach * 2 + 1))
	return smoothed

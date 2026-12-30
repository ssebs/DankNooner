extends GutTest
## TrafficRouter on a hand-built road along +X: two lanes east (0 inner, 1 outer), one lane west (2).
## Only the outer lane exits onto the road at x = 210 (3 turn, 4 road); lane 5 turns lane 0 back west.

var _router: TrafficRouter


func before_each():
	var data := TrafficNetworkData.new()
	data.lanes = [
		_lane([Vector3(0, 0, 2), Vector3(200, 0, 2)], [5], [1]),
		_lane([Vector3(0, 0, 6), Vector3(200, 0, 6)], [3], [0]),
		_lane([Vector3(200, 0, -2), Vector3(0, 0, -2)], []),
		_lane([Vector3(200, 0, 6), Vector3(210, 0, 16)], [4], [], 0),
		_lane([Vector3(210, 0, 16), Vector3(210, 0, 216)], []),
		_lane([Vector3(200, 0, 2), Vector3(200, 0, -2)], [2], [], 0),
	]
	_router = TrafficRouter.new(data)


func test_route_runs_from_the_rider_to_the_waypoint():
	var route := _router.find_route(Vector3(50, 0, 6), Vector3.RIGHT, Vector3(210, 0, 100))
	assert_almost_eq(route[0], Vector3(50, 0, 6), Vector3.ONE * 0.1)
	assert_almost_eq(route[-1], Vector3(210, 0, 100), Vector3.ONE * 0.1)


func test_route_changes_lanes_to_reach_an_exit():
	var route := _router.find_route(Vector3(50, 0, 2), Vector3.RIGHT, Vector3(210, 0, 100))
	assert_almost_eq(route[-1], Vector3(210, 0, 100), Vector3.ONE * 0.1)


func test_waypoint_on_the_far_side_stops_at_it_without_turning_round():
	var route := _router.find_route(Vector3(50, 0, 2), Vector3.RIGHT, Vector3(150, 0, -2))
	assert_lt(_length(route), 110.0)


func test_route_sets_off_the_way_the_rider_faces():
	var route := _router.find_route(Vector3(100, 0, 0), Vector3.LEFT, Vector3(20, 0, -2))
	assert_almost_eq(route[0].z, -2.0, 0.1)
	assert_lt(_length(route), 90.0)


func test_waypoint_behind_goes_round():
	var route := _router.find_route(Vector3(100, 0, 2), Vector3.RIGHT, Vector3(50, 0, 2))
	assert_gt(_length(route), 200.0)
	assert_almost_eq(route[-1].x, 50.0, 0.1)


func test_waypoint_behind_with_no_way_back_is_empty():
	assert_eq(_router.find_route(Vector3(210, 0, 150), Vector3.BACK, Vector3(210, 0, 50)).size(), 0)


func test_smoothing_leaves_no_sideways_step():
	var jog := PackedVector3Array()
	for i in 40:
		jog.append(Vector3(i * 2.0, 0, 0.0 if i < 20 else 4.0))
	var smoothed := _router._smooth(jog)
	for i in range(1, smoothed.size()):
		assert_lt(absf(smoothed[i].z - smoothed[i - 1].z), 0.5)
	assert_eq(smoothed[0], jog[0])
	assert_eq(smoothed[-1], jog[-1])


func _lane(points: Array, successors: Array[int], neighbors: Array[int] = [], junction := -1) -> TrafficLaneData:
	var lane := TrafficLaneData.new()
	lane.points = PackedVector3Array(points)
	lane.successors = successors
	lane.neighbors = neighbors
	lane.junction = junction
	return lane


func _length(points: PackedVector3Array) -> float:
	var length := 0.0
	for i in range(1, points.size()):
		length += points[i - 1].distance_to(points[i])
	return length

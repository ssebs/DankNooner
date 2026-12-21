@tool
## Builds the generated part of the map from layout.json (written by scripts/stunt_city_gen/layout.py):
## buildings, structures kept from the old map (cable bridge towers, corkscrews), street dressing,
## the TrafficNetwork (roads, intersections, light poles), free-roam stunt spots (ramps, rails), and one
## EventStartCircle per event entry: its grid, checkpoints,
## props (ramps, rails, extras like the crash launch wall), pickups, a gas station for races, the stunt
## arena for the trick battle (walls only during the event), and the events it lists (stunt race, race,
## time attack, trick battle, crash launch).
## Press Rebuild after regenerating, then Bake the TrafficNetwork and the level's NPCNavRegions, then save
## the scene. The traffic bake snaps lanes to the road collision layer, so the GLB's road body must be on it.
## Rebuild frees and re-creates every child of this node, so hand-placed nodes go under the level's
## HandPlaced node. Generated nodes are named by their id: to delete or move one, add it to
## scripts/stunt_city_gen/overrides.py. Trees snap to the terrain's unstable collision layer, so the
## terrain's collision layers must be set before rebuilding.
class_name StuntCityLayout extends Node3D

@export_tool_button("Rebuild") var rebuild_btn = rebuild
@export_file("*.json") var layout_path := "res://levels/racetracks/stunt_city_2/layout.json"

const PROP_SCENES: Dictionary[String, PackedScene] = {
	"business_1": preload("res://levels/components/props/business_1.tscn"),
	"business_2": preload("res://levels/components/props/business_2.tscn"),
	"corkscrew": preload("res://levels/components/props/corkscrew.tscn"),
	"garage": preload("res://levels/components/garage/garage.tscn"),
	"gas_station": preload("res://levels/components/props/gas_station.tscn"),
	"graybox": preload("res://levels/assets/graybox/graybox_staticbody.tscn"),
	"house_1": preload("res://levels/components/props/house_1.tscn"),
	"park": preload("res://levels/components/props/park.tscn"),
	"school": preload("res://levels/components/props/school.tscn"),
	"skyscraper_01": preload("res://levels/components/props/skyscraper_01.tscn"),
}
const EVENT_START_CIRCLE := preload("res://managers/gamemodes/gamemodeobjects/event_start_circle.tscn")
const CHECKPOINT := preload("res://managers/gamemodes/gamemodeobjects/checkpoint_marker.tscn")
const SPAWN_GRID := preload("res://managers/gamemodes/gamemodeobjects/spawn_grid.tscn")
const START_ZONE := preload("res://managers/gamemodes/gamemodeobjects/start_zone.tscn")
const PICKUP_SPAWNER := preload("res://levels/components/pickups/pickup_spawner.tscn")
const RAMP := preload("res://levels/components/props/ramp.tscn")
const GRIND_RAIL := preload("res://levels/assets/props/grind_rail.tscn")
const LIGHTPOST := preload("res://levels/assets/props/lightpost.tscn")
const STOP_SIGN := preload("res://levels/components/props/stop_sign.tscn")
const TREE_BUNDLE := preload("res://levels/assets/props/tree_bundle.tscn")
const TRAFFIC_LIGHT := preload("res://levels/components/props/traffic_light.tscn")
const ARENA := preload("res://levels/components/props/stunt_battle_arena.tscn")
const GRID_WIDTH := 16.0
const RAMP_WIDTH := 12
## Crash launch pays the least (Economy.md); same as the old map's event
const CRASH_LAUNCH_PAYOUT_MONEY := 110
const CRASH_LAUNCH_PAYOUT_XP := 28


func rebuild():
	for child in get_children():
		child.free()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(layout_path))

	var buildings := _group(self, "Buildings")
	for entry: Dictionary in data["props"]:
		_place(buildings, PROP_SCENES[entry["scene"]].instantiate(), entry)

	var structures := _group(self, "Structures")
	for entry: Dictionary in data["structures"]:
		var structure: Node3D = PROP_SCENES[entry["scene"]].instantiate()
		for property: String in entry.get("set", {}):
			structure.set(property, entry["set"][property])
		_place(structures, structure, entry)

	var dressing := _group(self, "Dressing")
	var lightposts := _group(dressing, "Lightposts")
	for entry: Dictionary in data["dressing"]["lightposts"]:
		_place(lightposts, LIGHTPOST.instantiate(), entry)
	var stop_signs := _group(dressing, "StopSigns")
	for entry: Dictionary in data["dressing"]["stop_signs"]:
		_place(stop_signs, STOP_SIGN.instantiate(), entry)
	var trees := _group(dressing, "Trees")
	for entry: Dictionary in data["dressing"]["trees"]:
		var bundle: TreeBundle = TREE_BUNDLE.instantiate()
		bundle.size = entry["size"]
		bundle.density = TreeBundle.Density.SPARSE if entry["size"] <= 32 else TreeBundle.Density.MID
		_place(trees, bundle, entry)
		bundle.snap_to_ground()

	_build_traffic(data["traffic"])

	var spots := _group(self, "StuntSpots")
	for entry: Dictionary in data["spots"]["ramps"]:
		_place(spots, RAMP.instantiate(), entry)
	for entry: Dictionary in data["spots"]["rails"]:
		_place_rail(spots, entry, Vector3.ZERO)

	var gas_stations := _group(self, "GasStations")
	var races := _group(self, "Races")
	for race: Dictionary in data["races"]:
		_build_race(races, gas_stations, race)
	# What the level's NPCNavRegions parse, as the old map's prop groups.
	# Races stay out: NPCNavRegion bakes their props per event.
	for nav_source: Node3D in [buildings, structures, dressing, spots, gas_stations]:
		nav_source.add_to_group(&"navigation_mesh_source_group", true)

	DebugUtils.DebugMsg(
		"StuntCityLayout: %d buildings, %d races" % [buildings.get_child_count(), races.get_child_count()]
	)


## Roads and intersections index each other by position in their lists; light poles name their intersection.
func _build_traffic(data: Dictionary):
	var network: TrafficNetwork = _add_node(self, TrafficNetwork.new(), "TrafficNetwork")
	var roads: Array[TrafficRoad] = []
	for i in data["roads"].size():
		var entry: Dictionary = data["roads"][i]
		var road: TrafficRoad = _add_node(network, TrafficRoad.new(), "Road%d" % i)
		road.lane_width = entry["lane_width"]
		for p: Array in entry["points"]:
			var point: TrafficRoadPoint = _add_node(road, TrafficRoadPoint.new(), "Point")
			point.position = Vector3(p[0], p[1], p[2])
		roads.append(road)
	var intersections: Array[TrafficIntersection] = []
	for i in data["intersections"].size():
		var entry: Dictionary = data["intersections"][i]
		var intersection: TrafficIntersection = TrafficIntersection.new()
		intersection.name = "Intersection%d" % i
		_place(network, intersection, entry)
		intersection.radius = entry["radius"]
		intersection.control = TrafficIntersection.ControlType[entry["control"]]
		for slot: String in ["north", "east", "south", "west"]:
			if entry.has(slot):
				intersection.set(slot, roads[entry[slot]])
		intersections.append(intersection)
	var poles := _group(network, "TrafficLights")
	for entry: Dictionary in data["lights"]:
		var light: TrafficLight = TRAFFIC_LIGHT.instantiate()
		light.intersection = intersections[entry["intersection"]]
		light.slot = TrafficIntersection.Slot[entry["slot"]]
		_place(poles, light, entry)


func _build_race(races: Node3D, gas_stations: Node3D, race: Dictionary):
	var circle: EventStartCircle = EVENT_START_CIRCLE.instantiate()
	circle.name = String(race["id"]).to_pascal_case()
	races.add_child(circle, true)
	circle.owner = owner
	var origin := Vector3(race["circle"][0], race["circle"][1], race["circle"][2])
	circle.position = origin

	if race.has("gas"):  # races only: their FuelUpTask parks riders at its pumps
		var gas: Node3D = PROP_SCENES["gas_station"].instantiate()
		gas.name = circle.name + "GasStation"
		_place(gas_stations, gas, race["gas"])
		circle.gas_station = gas
	circle.props = _group(circle, "Props")
	circle.spawns = _group(circle, "Spawns")
	circle.checkpoints = _group(circle, "Checkpoints")

	var event_props := _group(circle.props, "EventProps")
	if race.has("arena"):
		_place_arena(circle, event_props, race["arena"], origin)
	for entry: Dictionary in race["ramps"]:
		var ramp: Ramp = RAMP.instantiate()
		ramp.width = entry.get("width", RAMP_WIDTH)
		_place(event_props, ramp, entry, origin)
	for entry: Dictionary in race["rails"]:
		_place_rail(event_props, entry, origin)
	for entry: Dictionary in race.get("props", []):
		var prop: Node3D = PROP_SCENES[entry["scene"]].instantiate()
		prop.name = entry["name"]
		for property: String in entry["set"]:
			prop.set(property, entry["set"][property])
		_place(event_props, prop, entry, origin)

	var grid: SpawnGrid = SPAWN_GRID.instantiate()
	grid.name = "EventSpawns"
	grid.side = SpawnGrid.RoadSide.FULL
	grid.width = GRID_WIDTH
	_place(circle.spawns, grid, race["grid"], origin)

	# Trick battle / crash launch have no route or drive to the start
	var route: Node3D = null if race["checkpoints"].is_empty() else _group(circle.checkpoints, "RaceCheckpoints")
	for i in race["checkpoints"].size():
		var entry: Dictionary = race["checkpoints"][i]
		var marker: CheckPointMarker = CHECKPOINT.instantiate()
		# A first gate named ...StartStop1 makes RaceTask treat the route as a lap circuit
		marker.name = "CheckpointStartStop1" if race["circuit"] and i == 0 else "CheckpointMarker%d" % (i + 1)
		marker.width = entry["width"]
		_place(route, marker, entry, origin)

	var start_zone: TriggerZone = null
	if race.has("start_zone"):
		start_zone = START_ZONE.instantiate()
		start_zone.name = "StartZone"
		_place(circle, start_zone, race["start_zone"], origin)

	var name_key := "EVENT_%s_NAME" % race["id"]
	var links := [event_props, grid, route, start_zone]
	for kind: String in race["events"]:
		match kind:
			"stunt_race":
				var stunt := _add_event(
					circle, "StuntRace", _definition(name_key, "EVENT_STUNT_RACE_DESC", GameModeType.Kind.STUNT_RACE), links
				)
				_add_pickups(stunt, race["pickups"], origin)
				_add_race_runners(stunt, true, false, 1, "STUNT_RACE_OBJECTIVE")
			"race":
				var track_race := _add_event(
					circle, "Race", _definition(name_key, "EVENT_ISLAND_RACE_DESC", GameModeType.Kind.RACE), links
				)
				_add_race_runners(track_race, true, false, race["laps"], "RACE_OBJECTIVE")
			"time_attack":
				var time_attack := _add_event(
					circle,
					"TimeAttack",
					_definition(name_key, "EVENT_TIME_ATTACK_RUN_DESC", GameModeType.Kind.TIME_ATTACK),
					# No drive to the start: the grid spawn puts riders on the line
					[event_props, grid, route, null]
				)
				_add_race_runners(time_attack, false, true, 1, "TIME_ATTACK_RUN_OBJECTIVE")
			"trick_battle":
				var battle := _add_event(
					circle,
					"TrickBattle",
					_definition(name_key, "EVENT_TRICK_BATTLE_DESC", GameModeType.Kind.TRICK_BATTLE),
					links
				)
				_add_pickups(battle, race["pickups"], origin)
				_add_countdown(battle)
				_add_node(_add_node(battle, SequentialTaskRunner.new(), "BattleRunner"), TrickBattleTask.new(), "TrickBattleTask")
			"crash_launch":
				var definition := _definition(name_key, "EVENT_CRASH_LAUNCH_DESC", GameModeType.Kind.CRASH_LAUNCH)
				definition.payout_money = CRASH_LAUNCH_PAYOUT_MONEY
				definition.payout_xp = CRASH_LAUNCH_PAYOUT_XP
				var launch := _add_event(circle, "CrashLaunch", definition, links)
				_add_node(_add_countdown(launch), CrashLaunchTask.new(), "CrashLaunchTask")


## links = [props group, spawn grid, checkpoints group or null, start zone or null]
func _add_event(
	circle: EventStartCircle, event_name: String, definition: GameModeEventDefinition, links: Array
) -> GameModeEvent:
	var event := GameModeEvent.new()
	event.name = event_name
	event.definition = definition
	event.props = [links[0]]
	event.spawn = links[1]
	event.checkpoints = links[2]
	event.start_zone = links[3]
	circle.add_child(event, true)
	event.owner = owner
	return event


func _add_pickups(event: GameModeEvent, entries: Array, origin: Vector3):
	event.pickups = _group(event, "Pickups")
	for entry: Dictionary in entries:
		_place(event.pickups, PICKUP_SPAWNER.instantiate(), entry, origin)


## Same runner tree as the hand-authored race / time attack events in stunt_city.tscn.
func _add_race_runners(event: GameModeEvent, drive_to_start: bool, endless: bool, laps: int, objective_key: String):
	if drive_to_start:
		var runner := _add_node(event, DriveToStartRunner.new(), "DriveToStartRunner")
		_add_node(runner, FuelUpTask.new(), "FuelUpTask")
	var race_task := RaceTask.new()
	race_task.total_laps = laps
	race_task.endless = endless
	race_task.objective_key = objective_key
	_add_node(_add_countdown(event), race_task, "RaceTask")


## The grid + countdown runner every event starts with; returned so a body task can follow it.
func _add_countdown(event: GameModeEvent) -> Node:
	var sequence := _add_node(event, SequentialTaskRunner.new(), "SequentialTaskRunner")
	_add_node(sequence, GridSpawnTask.new(), "GridSpawnTask")
	var countdown := _add_node(sequence, ConcurrentTaskRunner.new(), "ConcurrentTaskRunner")
	_add_node(countdown, CountdownTask.new(), "CountdownTask")
	var sfx := SFXTask.new()
	sfx.sound = AudioManager.Sfx.COUNTDOWN_3SEC
	sfx.advance_mode = SFXTask.AdvanceMode.AFTER_DURATION
	sfx.duration_sec = 3.0
	_add_node(countdown, sfx, "SFXTask")
	return sequence


func _definition(event_name: String, description: String, kind: GameModeType.Kind) -> GameModeEventDefinition:
	var definition := GameModeEventDefinition.new()
	definition.name = event_name
	definition.description = description
	definition.target_gamemode = kind
	return definition


## The arena's floor and ramps stay out in free roam; its walls become event props, so they only close
## in while the event runs.
func _place_arena(circle: EventStartCircle, event_props: Node3D, entry: Dictionary, origin: Vector3):
	var arena: Node3D = ARENA.instantiate()
	arena.name = "Arena"
	_place(circle, arena, entry, origin)
	var borders: Node3D = arena.get_node("Borders")
	for wall: Node3D in borders.get_children():
		var copy: Node3D = wall.duplicate()
		event_props.add_child(copy, true)
		copy.owner = owner
		copy.global_transform = wall.global_transform
	borders.visible = false
	borders.process_mode = Node.PROCESS_MODE_DISABLED


func _place_rail(parent: Node3D, entry: Dictionary, origin: Vector3):
	var a := Vector3(entry["a"][0], entry["a"][1], entry["a"][2]) - origin
	var b := Vector3(entry["b"][0], entry["b"][1], entry["b"][2]) - origin
	var rail: Node3D = GRIND_RAIL.instantiate()
	rail.name = entry["id"]
	rail.length = a.distance_to(b)
	parent.add_child(rail, true)
	rail.owner = owner
	# The rail runs along its local Z, centred on its origin
	rail.transform = Transform3D(Basis.looking_at(b - a, Vector3.UP, true), (a + b) / 2)


## Entries with an id (layout.py's override key) are named by it; grids, gates and circles aren't.
func _place(parent: Node, node: Node3D, entry: Dictionary, origin := Vector3.ZERO):
	if entry.has("id"):
		node.name = entry["id"]
	parent.add_child(node, true)
	node.owner = owner
	node.position = Vector3(entry["x"], entry["y"], entry["z"]) - origin
	if entry.has("basis"):  # tilted parts (bridge cables); "basis" is the three axis columns
		var b: Array = entry["basis"]
		node.basis = Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]), Vector3(b[6], b[7], b[8]))
	else:
		node.rotation.y = deg_to_rad(entry["rot"])


func _group(parent: Node, group_name: String) -> Node3D:
	return _add_node(parent, Node3D.new(), group_name)


func _add_node(parent: Node, node: Node, node_name: String) -> Node:
	node.name = node_name
	parent.add_child(node, true)
	node.owner = owner
	return node

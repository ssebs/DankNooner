@tool
## Builds the generated part of the map from layout.json (written by scripts/stunt_city_gen/layout.py):
## buildings, structures kept from the old map (cable bridge towers, corkscrews), street dressing, and one
## EventStartCircle per race (gas station, grid, checkpoints, ramps, rails, pickups, a Stunt Race + Time
## Attack event).
## Press Rebuild after regenerating, then save the scene. Rebuild frees and re-creates every child of
## this node, so hand-placed nodes belong elsewhere in the level. Trees snap to the terrain's unstable
## collision layer, so the terrain's collision layers must be set before rebuilding.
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
const GRID_WIDTH := 16.0
const RAMP_WIDTH := 12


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

	var gas_stations := _group(self, "GasStations")
	var races := _group(self, "Races")
	for race: Dictionary in data["races"]:
		_build_race(races, gas_stations, race)

	DebugUtils.DebugMsg(
		"StuntCityLayout: %d buildings, %d races" % [buildings.get_child_count(), races.get_child_count()]
	)


func _build_race(races: Node3D, gas_stations: Node3D, race: Dictionary):
	var circle: EventStartCircle = EVENT_START_CIRCLE.instantiate()
	circle.name = String(race["id"]).to_pascal_case()
	races.add_child(circle, true)
	circle.owner = owner
	var origin := Vector3(race["circle"][0], race["circle"][1], race["circle"][2])
	circle.position = origin

	var gas: Node3D = PROP_SCENES["gas_station"].instantiate()
	gas.name = circle.name + "GasStation"
	_place(gas_stations, gas, race["gas"])
	circle.gas_station = gas
	circle.props = _group(circle, "Props")
	circle.spawns = _group(circle, "Spawns")
	circle.checkpoints = _group(circle, "Checkpoints")

	var race_props := _group(circle.props, "RaceProps")
	for entry: Dictionary in race["ramps"]:
		var ramp: Ramp = RAMP.instantiate()
		ramp.width = RAMP_WIDTH
		_place(race_props, ramp, entry, origin)
	for entry: Dictionary in race["rails"]:
		_place_rail(race_props, entry, origin)

	var grid: SpawnGrid = SPAWN_GRID.instantiate()
	grid.name = "RaceSpawns"
	grid.side = SpawnGrid.RoadSide.FULL
	grid.width = GRID_WIDTH
	_place(circle.spawns, grid, race["grid"], origin)

	var route := _group(circle.checkpoints, "RaceCheckpoints")
	for i in race["checkpoints"].size():
		var entry: Dictionary = race["checkpoints"][i]
		var marker: CheckPointMarker = CHECKPOINT.instantiate()
		# A first gate named ...StartStop1 makes RaceTask treat the route as a lap circuit
		marker.name = "CheckpointStartStop1" if race["circuit"] and i == 0 else "CheckpointMarker%d" % (i + 1)
		marker.width = entry["width"]
		_place(route, marker, entry, origin)

	var start_zone: Node3D = START_ZONE.instantiate()
	start_zone.name = "StartZone"
	_place(circle, start_zone, race["start_zone"], origin)

	var definition_name := "EVENT_%s_NAME" % race["id"]
	if race["stunt"]:
		var stunt := _add_event(
			circle,
			"StuntRace",
			_definition(definition_name, "EVENT_STUNT_RACE_DESC", GameModeType.Kind.STUNT_RACE),
			[race_props, grid, route, start_zone]
		)
		stunt.pickups = _group(stunt, "Pickups")
		for entry: Dictionary in race["pickups"]:
			_place(stunt.pickups, PICKUP_SPAWNER.instantiate(), entry, origin)
		_add_runners(stunt, true, false, "STUNT_RACE_OBJECTIVE")
	var time_attack := _add_event(
		circle,
		"TimeAttack",
		_definition(definition_name, "EVENT_TIME_ATTACK_RUN_DESC", GameModeType.Kind.TIME_ATTACK),
		[race_props, grid, route, start_zone]
	)
	_add_runners(time_attack, false, true, "TIME_ATTACK_RUN_OBJECTIVE")


## links = [props group, spawn grid, checkpoints group, start zone]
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


## Same runner tree as the hand-authored stunt race / time attack events in stunt_city.tscn.
func _add_runners(event: GameModeEvent, fuel_up: bool, endless: bool, objective_key: String):
	var drive_to_start := _add_node(event, DriveToStartRunner.new(), "DriveToStartRunner")
	if fuel_up:
		_add_node(drive_to_start, FuelUpTask.new(), "FuelUpTask")
	var sequence := _add_node(event, SequentialTaskRunner.new(), "SequentialTaskRunner")
	_add_node(sequence, GridSpawnTask.new(), "GridSpawnTask")
	var countdown := _add_node(sequence, ConcurrentTaskRunner.new(), "ConcurrentTaskRunner")
	_add_node(countdown, CountdownTask.new(), "CountdownTask")
	var sfx := SFXTask.new()
	sfx.sound = AudioManager.Sfx.COUNTDOWN_3SEC
	sfx.advance_mode = SFXTask.AdvanceMode.AFTER_DURATION
	sfx.duration_sec = 3.0
	_add_node(countdown, sfx, "SFXTask")
	var race_task := RaceTask.new()
	race_task.total_laps = 1
	race_task.endless = endless
	race_task.objective_key = objective_key
	_add_node(sequence, race_task, "RaceTask")


func _definition(event_name: String, description: String, kind: GameModeType.Kind) -> GameModeEventDefinition:
	var definition := GameModeEventDefinition.new()
	definition.name = event_name
	definition.description = description
	definition.target_gamemode = kind
	return definition


func _place_rail(parent: Node3D, entry: Dictionary, origin: Vector3):
	var a := Vector3(entry["a"][0], entry["a"][1], entry["a"][2]) - origin
	var b := Vector3(entry["b"][0], entry["b"][1], entry["b"][2]) - origin
	var rail: Node3D = GRIND_RAIL.instantiate()
	rail.length = a.distance_to(b)
	parent.add_child(rail, true)
	rail.owner = owner
	# The rail runs along its local Z, centred on its origin
	rail.transform = Transform3D(Basis.looking_at(b - a, Vector3.UP, true), (a + b) / 2)


func _place(parent: Node, node: Node3D, entry: Dictionary, origin := Vector3.ZERO):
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

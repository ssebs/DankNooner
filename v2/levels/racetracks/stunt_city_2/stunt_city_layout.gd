@tool
## Builds the generated part of the map from layout.json (written by scripts/stunt_city_gen/layout.py).
## Press Rebuild after regenerating, then save the scene. Rebuild frees and re-creates every child of
## this node, so hand-placed nodes belong elsewhere in the level.
class_name StuntCityLayout extends Node3D

@export_tool_button("Rebuild") var rebuild_btn = rebuild
@export_file("*.json") var layout_path := "res://levels/racetracks/stunt_city_2/layout.json"

const PROP_SCENES: Dictionary[String, PackedScene] = {
	"business_1": preload("res://levels/components/props/business_1.tscn"),
	"business_2": preload("res://levels/components/props/business_2.tscn"),
	"garage": preload("res://levels/components/garage/garage.tscn"),
	"gas_station": preload("res://levels/components/props/gas_station.tscn"),
	"house_1": preload("res://levels/components/props/house_1.tscn"),
	"park": preload("res://levels/components/props/park.tscn"),
	"school": preload("res://levels/components/props/school.tscn"),
	"skyscraper_01": preload("res://levels/components/props/skyscraper_01.tscn"),
}


func rebuild():
	for child in get_children():
		child.free()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(layout_path))

	var props := Node3D.new()
	props.name = "Props"
	add_child(props)
	props.owner = owner
	for entry: Dictionary in data["props"]:
		var prop: Node3D = PROP_SCENES[entry["scene"]].instantiate()
		props.add_child(prop, true)
		prop.owner = owner
		prop.position = Vector3(entry["x"], entry["y"], entry["z"])
		prop.rotation.y = deg_to_rad(entry["rot"])
	DebugUtils.DebugMsg("StuntCityLayout: placed %d props" % props.get_child_count())

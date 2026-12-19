## Immutable definition of a buildable room category, loaded from data/game_rules.json.
class_name RoomType
extends RefCounted

var id: String
var display_name: String
var category: String
var width_bays: int
var cost: int
var min_floor: int
var max_floor: int
var description: String


func _init(p_id: String, p_name: String, p_category: String, p_width: int, p_cost: int,
		p_min_floor: int, p_max_floor: int, p_description: String) -> void:
	id = p_id
	display_name = p_name
	category = p_category
	width_bays = p_width
	cost = p_cost
	min_floor = p_min_floor
	max_floor = p_max_floor
	description = p_description


func allows_floor(floor_index: int) -> bool:
	return floor_index >= min_floor and floor_index <= max_floor


## Human readable floor rule, e.g. "Ground floor only" or "Floor 1 and above".
func floor_rule_text() -> String:
	if min_floor == 0 and max_floor == 0:
		return "Ground floor only"
	if min_floor == 0:
		return "Any floor (G–%d)" % max_floor
	return "Floor %d to %d" % [min_floor, max_floor]

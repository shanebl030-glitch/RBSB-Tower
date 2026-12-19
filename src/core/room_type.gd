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
## Daily rent paid by the tenant while the room is occupied (0 = no rent, e.g. lobby, café).
var rent_per_day: int = 0
## Daily running cost charged while the room exists.
var upkeep_per_day: int = 0
## People who live or work here (office workers, apartment residents); 0 for public rooms.
var occupants: int = 0
## Café: guests served per day at most, and money taken per guest.
var capacity: int = 0
var revenue_per_guest: int = 0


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


## Human readable floor rule, e.g. "Ground floor only", "Floors 1–29" or "Floors B3–29".
func floor_rule_text() -> String:
	if min_floor == 0 and max_floor == 0:
		return "Ground floor only"
	return "Floors %s–%s" % [Floors.label(min_floor), Floors.label(max_floor)]

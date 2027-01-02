## Immutable definition of a buildable room category, loaded from data/game_rules.json.
## A type is an ordinary room (one storey), stairs (a fixed flight joining two storeys) or a
## lift shaft (any height within min_height..max_height; cost and upkeep grow per storey).
class_name RoomType
extends RefCounted

const KIND_ROOM := "room"
const KIND_STAIRS := "stairs"
const KIND_LIFT := "lift"
const KINDS: Array[String] = [KIND_ROOM, KIND_STAIRS, KIND_LIFT]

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
## L1: cafés: office workers on their lunch break here at once at most, those on the way included
## (0 = takes no lunch guests). Visitors are not limited by it.
var lunch_capacity: int = 0
## "room", "stairs" or "lift".
var kind: String = KIND_ROOM
## Storeys spanned: rooms 1, stairs 2; lifts any value in min_height..max_height.
var min_height: int = 1
var max_height: int = 1
## Lifts: extra construction cost and upkeep for each storey the shaft spans.
var cost_per_floor: int = 0
var upkeep_per_floor: int = 0
## Lift shafts only: people one car carries, and seconds the car takes per floor.
var car_capacity: int = 0
var seconds_per_floor: int = 0
## U4: a lift shaft may pass through this room (its interior is drawn around the shaft; the
## room itself never changes). Off unless the rules opt in; stairs and lifts never do.
var shaft_may_pass: bool = false
## IS1: a stair flight may be retrofitted through this room, which keeps every place (its
## interior is drawn around the flight). Off unless the rules opt in; stairs and lifts never do.
var stairs_may_pass: bool = false
## M3: at most this many in one tower (0 = no limit).
var max_per_tower: int = 0
## M3: the founder's own base (his desk while it stands and can be reached).
var founder_base: bool = false
## M3: optional shorter label for the build strip ("" = the display name); the hint keeps the name.
var short_name: String = ""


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


func is_transport() -> bool:
	return kind != KIND_ROOM


func is_lift() -> bool:
	return kind == KIND_LIFT


func is_stairs() -> bool:
	return kind == KIND_STAIRS


## Height used when the player places this type with a single click.
func default_height() -> int:
	return min_height


func allows_height(height: int) -> bool:
	return height >= min_height and height <= max_height


## True when every storey from bottom to bottom + height - 1 is allowed for this type.
func allows_span(bottom_floor: int, height: int) -> bool:
	return allows_height(height) and bottom_floor >= min_floor and bottom_floor + height - 1 <= max_floor


## Construction cost for a structure of this type spanning `height` storeys.
func cost_for(height: int) -> int:
	return cost + cost_per_floor * height


## Daily running cost for a structure spanning `height` storeys.
func upkeep_for(height: int) -> int:
	return upkeep_per_day + upkeep_per_floor * height


## Human readable floor rule, e.g. "Ground floor only", "Floors 1–29" or "Floors B3–29".
func floor_rule_text() -> String:
	if min_floor == 0 and max_floor == 0:
		return "Ground floor only"
	return "Floors %s–%s" % [Floors.label(min_floor), Floors.label(max_floor)]


## The label on the build strip: the short name when the rules give one, else the display name.
func tool_name() -> String:
	return short_name if not short_name.is_empty() else display_name

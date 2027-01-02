## A placed room or transport structure. Position is in grid units: `bay` is the leftmost
## column, `floor_index` the lowest storey it occupies (0 = ground, negative = basement) and
## `height` the number of storeys it spans (1 for rooms, 2 for stairs, 2+ for lift shafts).
## Rooms are value-like; TowerState owns the authoritative copies.
class_name RoomInstance
extends RefCounted

var id: int
var type_id: String
var bay: int
var floor_index: int
var width: int
var height: int
## B3.3, lift shafts only: the floors inside the span the shaft passes without stopping, ascending.
## Empty (the default, and every shaft in an older save) means it stops at every floor. Never the
## bottom, the top or the ground floor (TowerState.always_served).
var skip: PackedInt32Array = PackedInt32Array()


func _init(p_id: int, p_type_id: String, p_bay: int, p_floor: int, p_width: int, p_height: int = 1) -> void:
	id = p_id
	type_id = p_type_id
	bay = p_bay
	floor_index = p_floor
	width = p_width
	height = p_height


func end_bay() -> int:
	return bay + width # exclusive


## Highest storey occupied (inclusive).
func top_floor() -> int:
	return floor_index + height - 1


func spans_floor(f: int) -> bool:
	return f >= floor_index and f <= top_floor()


## B3.3: a lift shaft stops at `f` (within its span and not skipped).
func stops_at(f: int) -> bool:
	return spans_floor(f) and not skip.has(f)


func copy() -> RoomInstance:
	var c := RoomInstance.new(id, type_id, bay, floor_index, width, height)
	c.skip = skip.duplicate()
	return c


func equals(other: RoomInstance) -> bool:
	return other != null and id == other.id and type_id == other.type_id and bay == other.bay \
			and floor_index == other.floor_index and width == other.width and height == other.height \
			and skip == other.skip

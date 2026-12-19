## A placed room. Position is in grid units: `bay` is the leftmost column, `floor` the storey
## (0 = ground). Rooms are value-like; TowerState owns the authoritative copies.
class_name RoomInstance
extends RefCounted

var id: int
var type_id: String
var bay: int
var floor_index: int
var width: int


func _init(p_id: int, p_type_id: String, p_bay: int, p_floor: int, p_width: int) -> void:
	id = p_id
	type_id = p_type_id
	bay = p_bay
	floor_index = p_floor
	width = p_width


func end_bay() -> int:
	return bay + width # exclusive


func copy() -> RoomInstance:
	return RoomInstance.new(id, type_id, bay, floor_index, width)


func equals(other: RoomInstance) -> bool:
	return other != null and id == other.id and type_id == other.type_id and bay == other.bay \
			and floor_index == other.floor_index and width == other.width

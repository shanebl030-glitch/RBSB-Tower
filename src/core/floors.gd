## Floor numbering helpers. Floor 0 is the ground (street) floor; positive floors are above it and
## negative floors are basements (B1 = -1).
class_name Floors
extends RefCounted


static func label(floor_index: int) -> String:
	if floor_index == 0:
		return "G"
	if floor_index < 0:
		return "B%d" % -floor_index
	return str(floor_index)


## "floor 7", "the ground floor", "basement B2".
static func describe(floor_index: int) -> String:
	if floor_index == 0:
		return "the ground floor"
	if floor_index < 0:
		return "basement %s" % label(floor_index)
	return "floor %d" % floor_index

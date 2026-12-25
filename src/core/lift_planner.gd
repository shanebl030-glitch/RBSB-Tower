## U4 placement facts for the preview and the inspector (docs/RETROFIT-PROPOSAL.md §4.3, §7):
## the rooms a shaft passes through, the shafts crossing a room, the tallest legal span from a
## chosen start and the nearest columns where a span fits. Read-only: every answer comes from
## TowerState.check_build, so the preview never promises what building would refuse.
## Created By Shane BlackbuRn
class_name LiftPlanner
extends RefCounted

const LIFT_TYPE := "lift"


## The rooms (not lobbies) a shaft at `bay`, `width` bays wide, floors `bottom` over `height`
## storeys stands in: each once, by floor then bay.
static func crossed_rooms(state: TowerState, bay: int, bottom: int, width: int, height: int) -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	for f in range(bottom, bottom + height):
		for b in range(bay, bay + width):
			var r := state.base_at(b, f)
			if r == null or seen.has(r.id) or r.type_id == TowerState.LOBBY_TYPE:
				continue
			if state.rules.get_type(r.type_id).is_transport():
				continue
			seen[r.id] = true
			out.append(r)
	out.sort_custom(func(a: RoomInstance, c: RoomInstance) -> bool: return a.floor_index < c.floor_index or (a.floor_index == c.floor_index and a.bay < c.bay))
	return out


## "Passes through: Café ×2 (floors B1–1), Office Suite (floor 3). They stay open." ("" if none.)
## Types in the order first met, going up.
static func passes_text(state: TowerState, rooms: Array[RoomInstance]) -> String:
	if rooms.is_empty():
		return ""
	var order: Array[String] = []
	var count: Dictionary[String, int] = {}
	var lo: Dictionary[String, int] = {}
	var hi: Dictionary[String, int] = {}
	for r: RoomInstance in rooms:
		if not count.has(r.type_id):
			order.append(r.type_id)
			count[r.type_id] = 0
			lo[r.type_id] = r.floor_index
			hi[r.type_id] = r.floor_index
		count[r.type_id] += 1
		lo[r.type_id] = mini(lo[r.type_id], r.floor_index)
		hi[r.type_id] = maxi(hi[r.type_id], r.floor_index)
	var parts: PackedStringArray = []
	for id: String in order:
		var name := state.rules.get_type(id).display_name
		var floors := "floor %s" % Floors.label(lo[id]) if lo[id] == hi[id] else "floors %s–%s" % [Floors.label(lo[id]), Floors.label(hi[id])]
		parts.append("%s%s (%s)" % [name, " ×%d" % count[id] if count[id] > 1 else "", floors])
	return "Passes through: %s. %s" % [", ".join(parts), "It stays open." if rooms.size() == 1 else "They stay open."]


## The shafts standing in `room` (a lift passing through it), by bay.
static func shafts_crossing(state: TowerState, room: RoomInstance) -> Array[RoomInstance]:
	if room.height != 1 or room.type_id == TowerState.LOBBY_TYPE:
		return [] as Array[RoomInstance]
	return state.shafts_in_span(room.bay, room.floor_index, room.width)


## The tallest legal lift span in column `bay` that includes floor `start`: Vector2i(bottom, top),
## or (-1, -1) when no legal shaft of the minimum height includes it.
static func reach(state: TowerState, bay: int, start: int) -> Vector2i:
	var t := state.rules.get_type(LIFT_TYPE)
	var lowest := state.rules.lowest_floor()
	var top := state.rules.top_floor()
	var best := Vector2i(-1, -1)
	# Every minimum-height shaft that includes `start` is a seed; grow the first legal one up as
	# far as it stays legal, then down. Growing keeps the start, so the result includes it.
	for b0 in range(maxi(lowest, start - t.min_height + 1), mini(start, top - t.min_height + 1) + 1):
		if not state.check_build(LIFT_TYPE, bay, b0, t.min_height).is_ok():
			continue
		var lo := b0
		var hi := b0 + t.min_height - 1
		while hi < top and state.check_build(LIFT_TYPE, bay, lo, hi - lo + 2).is_ok():
			hi += 1
		while lo > lowest and state.check_build(LIFT_TYPE, bay, lo - 1, hi - lo + 2).is_ok():
			lo -= 1
		if best.x < 0 or hi - lo > best.y - best.x:
			best = Vector2i(lo, hi)
	return best


## The nearest left bays either side of `bay` where a lift spanning `bottom` over `height`
## storeys can be built: Vector2i(left, right), -1 where there is none on that side.
static func nearest_columns(state: TowerState, bay: int, bottom: int, height: int) -> Vector2i:
	var width := state.rules.get_type(LIFT_TYPE).width_bays
	var out := Vector2i(-1, -1)
	for b in range(bay - 1, -1, -1):
		if state.check_build(LIFT_TYPE, b, bottom, height).is_ok():
			out.x = b
			break
	for b in range(bay + 1, state.rules.plot_width - width + 1):
		if state.check_build(LIFT_TYPE, b, bottom, height).is_ok():
			out.y = b
			break
	return out


## "Nearest columns that fit G–4: bays 22 and 28" (one side: "bay 6"; none: "No column on this
## plot fits G–4").
static func columns_text(near: Vector2i, bottom: int, height: int) -> String:
	var span := "%s–%s" % [Floors.label(bottom), Floors.label(bottom + height - 1)]
	if near.x < 0 and near.y < 0:
		return "No column on this plot fits %s" % span
	if near.x >= 0 and near.y >= 0:
		return "Nearest columns that fit %s: bays %d and %d" % [span, near.x, near.y]
	return "Nearest columns that fit %s: bay %d" % [span, near.x if near.x >= 0 else near.y]

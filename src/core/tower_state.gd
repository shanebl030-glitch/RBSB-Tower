## Authoritative, deterministic tower state: structure, money ledger and the game clock.
##
## TowerState knows nothing about rendering, input or files. All mutations go through
## validated methods that either apply completely or leave the state untouched.
##
## Placement rules (enforced for building, undo/redo and save restoration):
##   * the room type exists;
##   * the room lies fully inside the plot (0 <= bay, bay + width <= plot width, floor in range,
##     where basements are negative floors);
##   * the room type allows that floor (multi-storey stairs and lift shafts: every storey);
##   * it does not overlap any existing room on any storey it spans;
##   * a structure entirely above ground rests on built space: every bay beneath its lowest
##     storey is occupied (no overhangs or floating rooms); one entirely underground hangs from
##     built space: every bay above its highest storey is occupied (basements are dug under
##     built space); one that spans the ground floor is anchored by the ground;
##   * the balance covers its cost (the balance can never become negative).
## Demolition is refused while any room depends on the room being removed.
##
## Money ledger: balance = starting balance - spent + refunded + income - expenses.
class_name TowerState
extends RefCounted

signal room_added(room: RoomInstance)
signal room_removed(room: RoomInstance)
signal money_changed(balance: int)
## Emitted after any successful mutation.
signal changed

var rules: GameRules
var balance: int = 0
var total_spent: int = 0
var total_refunded: int = 0
## Money earned and paid by the running simulation (rent, café takings, running costs).
var total_income: int = 0
var total_expenses: int = 0
## Game clock (seconds since day 1, 00:00).
var clock := SimClock.new()
## Increments on every mutation; used to track unsaved changes.
var revision: int = 0
## Bumped whenever a structure is added, removed or resized (not for money changes), so the
## people simulation knows when to rebuild its routes. Not saved.
var layout_revision: int = 0

var _rooms: Dictionary[int, RoomInstance] = {}
var _cells: Dictionary[Vector2i, int] = {} # (bay, floor) -> room id
var _next_id: int = 1


func _init(p_rules: GameRules) -> void:
	assert(p_rules != null and p_rules.is_valid())
	rules = p_rules
	balance = rules.starting_balance


# --- queries --------------------------------------------------------------------------------

func room_count() -> int:
	return _rooms.size()


func next_id() -> int:
	return _next_id


func get_room(room_id: int) -> RoomInstance:
	return _rooms.get(room_id, null)


## Rooms sorted by floor then bay (deterministic order for saving and drawing).
func rooms() -> Array[RoomInstance]:
	var list: Array[RoomInstance] = []
	list.assign(_rooms.values())
	list.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool:
		return a.floor_index < b.floor_index or (a.floor_index == b.floor_index and a.bay < b.bay))
	return list


func room_at(bay: int, floor_index: int) -> RoomInstance:
	var key := Vector2i(bay, floor_index)
	if not _cells.has(key):
		return null
	return _rooms[_cells[key]]


## U3 scaffold (red): one layer only, today's behaviour.
var _shaft_cells: Dictionary[Vector2i, int] = {}


func base_at(bay: int, floor_index: int) -> RoomInstance:
	return room_at(bay, floor_index)


func shaft_at(_bay: int, _floor_index: int) -> RoomInstance:
	return null


func rooms_at(bay: int, floor_index: int) -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	var r := room_at(bay, floor_index)
	if r != null:
		out.append(r)
	return out


func has_overlap() -> bool:
	return false


func entrance_span(section: RoomInstance) -> Vector2i:
	return Vector2i(section.bay, section.width)


func entrance_point(section: RoomInstance) -> int:
	return TransportNetwork.bay_center_x(section.bay, section.width)


func lobby_groups_for_shaft(_shaft_id: int) -> Array:
	return []


func shafts_in_group(_group: Array[RoomInstance]) -> Array[RoomInstance]:
	var out: Array[RoomInstance] = []
	return out


func is_occupied(bay: int, floor_index: int) -> bool:
	return _cells.has(Vector2i(bay, floor_index))


func highest_floor() -> int:
	var top := -1
	for r: RoomInstance in _rooms.values():
		top = maxi(top, r.top_floor())
	return top


## Deepest built floor (0 if there are no basement rooms).
func lowest_floor() -> int:
	var low := 0
	for r: RoomInstance in _rooms.values():
		low = mini(low, r.floor_index)
	return low


## The floor a room at `floor_index` must stand on (above ground) or hang from (basement).
## Not meaningful for the ground floor, which stands on the ground and needs no support.
static func support_floor(floor_index: int) -> int:
	return floor_index - 1 if floor_index > 0 else floor_index + 1


## The storey whose cells must be built for a structure spanning bottom..top to be supported,
## or null-equivalent `NO_SUPPORT_NEEDED` when it spans (and is anchored by) the ground floor.
const NO_SUPPORT_NEEDED := 1 << 30
static func support_floor_for_span(bottom: int, top: int) -> int:
	# (see support_depth for the load order this implies)
	if bottom > 0:
		return bottom - 1
	if top < 0:
		return top + 1
	return NO_SUPPORT_NEEDED


## Load-order key: 0 for structures anchored by the ground (spanning floor 0), otherwise how
## far the support storey is from the ground plus one. Anything a structure rests on or hangs
## from always has a strictly smaller key, so restoring in ascending key order always finds
## the support already in place.
static func support_depth(bottom: int, top: int) -> int:
	if bottom > 0:
		return bottom
	if top < 0:
		return -top
	return 0


func count_by_type() -> Dictionary[String, int]:
	var counts: Dictionary[String, int] = {}
	for id: String in rules.type_ids():
		counts[id] = 0
	for r: RoomInstance in _rooms.values():
		counts[r.type_id] = counts.get(r.type_id, 0) + 1
	return counts


## Structures that depend on the given one: anything resting on it (above ground) or hanging
## under it (basements). A structure depends on `room` when any cell of its support storey
## belongs to `room`.
func rooms_supported_by(room: RoomInstance) -> Array[RoomInstance]:
	return _dependents_on_cells(room, _cells_of(room))


# --- connected lobbies (slice L, owner decisions L1–L3, PR #3 8028307342) --------------------------

const LOBBY_TYPE := "lobby"


## The connected lobby containing `room_id`: every lobby section on its floor joined end to end
## with it (each section's end bay is the next one's first bay), sorted by bay. Derived from the
## rooms on every call, so it never needs saving, does not depend on build order, and a bridge
## or its undo joins or splits groups by itself. Any other room is its own group; an unknown id
## gives an empty group.
func lobby_group(room_id: int) -> Array[RoomInstance]:
	var group: Array[RoomInstance] = []
	var room := get_room(room_id)
	if room == null:
		return group
	if room.type_id != LOBBY_TYPE:
		group.append(room)
		return group
	var first := room
	while true:
		var left := room_at(first.bay - 1, first.floor_index)
		if left == null or left.type_id != LOBBY_TYPE or left.floor_index != room.floor_index or left.end_bay() != first.bay:
			break
		first = left
	var r := first
	while r != null:
		group.append(r)
		var right := room_at(r.end_bay(), r.floor_index)
		if right == null or right.type_id != LOBBY_TYPE or right.floor_index != room.floor_index or right.bay != r.end_bay():
			break
		r = right
	return group


## "Lobby, bays 0–17 (3 sections)" for a connected lobby (sorted by bay).
func lobby_title(group: Array[RoomInstance]) -> String:
	if group.is_empty():
		return "Lobby"
	var first := group[0]
	var last := group[group.size() - 1]
	var sections := "1 section" if group.size() == 1 else "%d sections" % group.size()
	return "Lobby, bays %d–%d (%s)" % [first.bay, last.end_bay() - 1, sections]


## Everything that would be left unsupported by removing the whole group: rooms resting on any
## of its cells or hanging below them, sorted by id. (L3: a lift or stairs inside a lobby will
## also block once U3 lets them share cells; today they cannot overlap a lobby at all.)
func group_blockers(group: Array[RoomInstance]) -> Array[RoomInstance]:
	var in_group: Dictionary[int, bool] = {}
	for r: RoomInstance in group:
		in_group[r.id] = true
	var seen: Dictionary[int, bool] = {}
	var blockers: Array[RoomInstance] = []
	for r: RoomInstance in group:
		for other: RoomInstance in _dependents_on_cells(r, _cells_of(r)):
			if in_group.has(other.id) or seen.has(other.id):
				continue
			seen[other.id] = true
			blockers.append(other)
	blockers.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	return blockers


## Whole-lobby demolition check (L1): refused as a whole while anything is in the way; else the
## summed refund, checked against the money limit before anything changes.
func _check_demolish_lobby(group: Array[RoomInstance]) -> ActionResult:
	var title := lobby_title(group)
	var blockers := group_blockers(group)
	if not blockers.is_empty():
		var named: PackedStringArray = []
		var ordered := blockers.duplicate()
		ordered.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool:
			return a.floor_index > b.floor_index or (a.floor_index == b.floor_index and a.bay < b.bay))
		for b: RoomInstance in ordered:
			if named.size() == 3:
				named.append("%d more" % (ordered.size() - 3))
				break
			named.append("%s on floor %s" % [rules.get_type(b.type_id).display_name, Floors.label(b.floor_index)])
		var fail := ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE,
				"Cannot demolish this lobby: %s %s on it or below it. Remove %s first." % [
					", ".join(named), "is" if blockers.size() == 1 else "are", "it" if blockers.size() == 1 else "them"])
		fail.blockers = blockers
		fail.rooms = group.duplicate()
		return fail
	var refund := 0
	for r: RoomInstance in group:
		refund += rules.refund_for(r.type_id, r.height)
	var limit := _account_limit(refund, 0, refund)
	if not limit.is_ok():
		limit.rooms = group.duplicate()
		return limit
	var ok := ActionResult.success("Demolish %s: refund %s" % [title, Money.format(refund)], refund, group[0])
	ok.rooms = group.duplicate()
	return ok


## Removes already-checked rooms as one change: one layout change, one ledger entry.
func _demolish_rooms(group: Array[RoomInstance], refund: int, message: String) -> ActionResult:
	var removed: Array[RoomInstance] = []
	for r: RoomInstance in group:
		var current := get_room(r.id)
		_erase(current)
		removed.append(current)
	balance += refund
	total_refunded += refund
	_after_mutation(true)
	for r: RoomInstance in removed:
		room_removed.emit(r)
	var result := ActionResult.success(message, refund, removed[0].copy())
	for r: RoomInstance in removed:
		result.rooms.append(r.copy())
	return result


## Structures (other than `room`) whose support storey uses any of the given cells.
func _dependents_on_cells(room: RoomInstance, cells: Array[Vector2i]) -> Array[RoomInstance]:
	var result: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	# Candidates: whatever occupies the storey just above or below each cell.
	for c: Vector2i in cells:
		for f: int in [c.y + 1, c.y - 1]:
			var other := room_at(c.x, f)
			if other == null or other.id == room.id or seen.has(other.id):
				continue
			var sf := support_floor_for_span(other.floor_index, other.top_floor())
			if sf != c.y or c.x < other.bay or c.x >= other.end_bay():
				continue
			seen[other.id] = true
			result.append(other)
	return result


func _cells_of(room: RoomInstance) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for f in range(room.floor_index, room.top_floor() + 1):
		for b in range(room.bay, room.end_bay()):
			cells.append(Vector2i(b, f))
	return cells


# --- validation -----------------------------------------------------------------------------

## Checks whether a structure of `type_id` can be built with its lowest storey at (bay, floor),
## spanning `height` storeys (0 = the type's default). Never mutates state.
func check_build(type_id: String, bay: int, floor_index: int, height: int = 0) -> ActionResult:
	var t := rules.get_type(type_id)
	if t != null and height <= 0:
		height = t.default_height()
	var geometry := _check_geometry(type_id, bay, floor_index, height)
	if not geometry.is_ok():
		return geometry
	var cost := t.cost_for(height)
	if balance < cost:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS,
				"Not enough money: %s needs %s, you have %s." % [t.display_name, Money.format(cost), Money.format(balance)])
	var limit := _account_limit(-cost, cost, 0)
	if not limit.is_ok():
		return limit
	return ActionResult.success("%s: %s" % [t.display_name, Money.format(cost)], -cost)


## Storage-limit policy: every money value (balance and each lifetime total) must stay within
## 0..GameRules.MAX_MONEY, the range a save can hold. A construction action that would breach it
## is refused before anything changes, with an explanation; settle() books only what fits.
func _account_limit(balance_delta: int, spent_delta: int, refunded_delta: int) -> ActionResult:
	var limit := GameRules.MAX_MONEY
	var after: Array[int] = [balance + balance_delta, total_spent + spent_delta, total_refunded + refunded_delta]
	for v: int in after:
		if v < 0 or v > limit:
			return ActionResult.failure(ActionResult.Code.ACCOUNT_LIMIT,
					"Cannot do this: the tower's accounts would pass %s, the largest amount the game can store and save." % Money.format(limit))
	return ActionResult.success("")


func _check_geometry(type_id: String, bay: int, floor_index: int, height: int = 1, ignore_id: int = -1) -> ActionResult:
	var t := rules.get_type(type_id)
	if t == null:
		return ActionResult.failure(ActionResult.Code.UNKNOWN_TYPE, "Unknown room type '%s'." % type_id)
	var top := floor_index + height - 1
	if bay < 0 or bay + t.width_bays > rules.plot_width or not rules.has_floor(floor_index) or not rules.has_floor(top):
		return ActionResult.failure(ActionResult.Code.OUT_OF_BOUNDS, "%s does not fit inside the plot here." % t.display_name)
	if not t.allows_height(height):
		return ActionResult.failure(ActionResult.Code.OUT_OF_BOUNDS,
				"%s must span %d to %d floors." % [t.display_name, t.min_height, t.max_height])
	if not t.allows_span(floor_index, height):
		return ActionResult.failure(ActionResult.Code.FLOOR_NOT_ALLOWED,
				"%s: %s." % [t.display_name, t.floor_rule_text()])
	for f in range(floor_index, top + 1):
		for b in range(bay, bay + t.width_bays):
			var occupant_id: int = _cells.get(Vector2i(b, f), -1)
			if occupant_id != -1 and occupant_id != ignore_id:
				return ActionResult.failure(ActionResult.Code.OVERLAP,
						"Space is occupied by %s." % rules.get_type(_rooms[occupant_id].type_id).display_name)
	var support := support_floor_for_span(floor_index, top)
	if support != NO_SUPPORT_NEEDED:
		for b in range(bay, bay + t.width_bays):
			var holder: int = _cells.get(Vector2i(b, support), -1)
			if holder == -1 or holder == ignore_id:
				return ActionResult.failure(ActionResult.Code.UNSUPPORTED,
						("Unsupported: every bay below %s must already be built." if floor_index > 0
						else "A basement room must be dug under built space: every bay above %s must be built.") % t.display_name)
	return ActionResult.success("")


## Checks whether a room can be demolished. Never mutates state.
func check_demolish(room_id: int) -> ActionResult:
	var room := get_room(room_id)
	if room == null:
		return ActionResult.failure(ActionResult.Code.NOT_FOUND, "There is no room there to demolish.")
	if room.type_id == LOBBY_TYPE:
		return _check_demolish_lobby(lobby_group(room_id))
	var above := rooms_supported_by(room)
	if not above.is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE,
				"Cannot demolish: %d room(s) above or below depend on this %s. Remove those first." % [
					above.size(), rules.get_type(room.type_id).display_name])
	var refund := rules.refund_for(room.type_id, room.height)
	var limit := _account_limit(refund, 0, refund)
	if not limit.is_ok():
		return limit
	return ActionResult.success("Demolish %s: refund %s" % [rules.get_type(room.type_id).display_name, Money.format(refund)], refund, room)


# --- mutations ------------------------------------------------------------------------------

func build(type_id: String, bay: int, floor_index: int, height: int = 0) -> ActionResult:
	var check := check_build(type_id, bay, floor_index, height)
	if not check.is_ok():
		return check
	var t := rules.get_type(type_id)
	if height <= 0:
		height = t.default_height()
	var cost := t.cost_for(height)
	var room := RoomInstance.new(_next_id, type_id, bay, floor_index, t.width_bays, height)
	_next_id += 1
	_insert(room)
	balance -= cost
	total_spent += cost
	_after_mutation(true)
	room_added.emit(room)
	return ActionResult.success("Built %s for %s." % [t.display_name, Money.format(cost)], -cost, room.copy())


func demolish(room_id: int) -> ActionResult:
	var check := check_demolish(room_id)
	if not check.is_ok():
		return check
	var room := get_room(room_id)
	if room.type_id == LOBBY_TYPE:
		return _demolish_rooms(check.rooms, check.money_delta, "Demolished %s. Refund %s." % [lobby_title(check.rooms), Money.format(check.money_delta)])
	var refund := rules.refund_for(room.type_id, room.height)
	_erase(room)
	balance += refund
	total_refunded += refund
	_after_mutation(true)
	room_removed.emit(room)
	return ActionResult.success("Demolished %s. Refund %s." % [rules.get_type(room.type_id).display_name, Money.format(refund)], refund, room.copy())


## Reverses a build exactly: removes the room and returns the full construction cost.
func revert_build(room: RoomInstance, cost: int) -> ActionResult:
	var existing := get_room(room.id)
	if existing == null or not existing.equals(room):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: the room no longer matches.")
	if not rooms_supported_by(existing).is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "Cannot undo: other rooms rest on it.")
	if total_spent < cost:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: spending record mismatch.")
	var limit := _account_limit(cost, -cost, 0)
	if not limit.is_ok():
		return limit
	_erase(existing)
	balance += cost
	total_spent -= cost
	_after_mutation(true)
	room_removed.emit(existing)
	return ActionResult.success("Undid construction of %s (%s returned)." % [rules.get_type(room.type_id).display_name, Money.format(cost)], cost, room.copy())


## Reverses a demolition exactly: restores the room (same id) and takes back the refund.
func revert_demolish(room: RoomInstance, refund: int) -> ActionResult:
	var rooms: Array[RoomInstance] = [room]
	return revert_demolish_group(rooms, refund)


## Reverses a demolition of one room or a whole connected lobby exactly: every room comes back
## with its id, and the summed refund is taken back. All rooms are validated before any is
## restored; if one cannot be, nothing changes.
func revert_demolish_group(rooms: Array[RoomInstance], refund: int) -> ActionResult:
	if rooms.is_empty():
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: nothing recorded.")
	for room: RoomInstance in rooms:
		if _rooms.has(room.id):
			return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: room id already in use.")
		var t := rules.get_type(room.type_id)
		if t == null or t.width_bays != room.width:
			return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: room definition changed.")
		# The recorded rooms never overlap each other and stand on the ground or on built space
		# outside the group, so each can be checked against the tower as it is now.
		var geometry := _check_geometry(room.type_id, room.bay, room.floor_index, room.height)
		if not geometry.is_ok():
			return geometry
	if balance < refund or total_refunded < refund:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS, "Cannot undo: balance cannot cover the refund.")
	var restored: Array[RoomInstance] = []
	for room: RoomInstance in rooms:
		var copy := room.copy()
		_insert(copy)
		_next_id = maxi(_next_id, copy.id + 1)
		restored.append(copy)
	balance -= refund
	total_refunded -= refund
	_after_mutation(true)
	for copy: RoomInstance in restored:
		room_added.emit(copy)
	var what := lobby_title(rooms) if rooms[0].type_id == LOBBY_TYPE else rules.get_type(rooms[0].type_id).display_name
	var result := ActionResult.success("Undid demolition of %s (%s refund reversed)." % [what, Money.format(refund)], -refund, rooms[0].copy())
	for room: RoomInstance in rooms:
		result.rooms.append(room.copy())
	return result


## Re-applies an undone build (redo), keeping the original room id so later history stays valid.
func reapply_build(room: RoomInstance, cost: int) -> ActionResult:
	if _rooms.has(room.id):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: room id already in use.")
	var t := rules.get_type(room.type_id)
	if t == null or t.width_bays != room.width or t.cost_for(room.height) != cost:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: room definition changed.")
	var check := check_build(room.type_id, room.bay, room.floor_index, room.height)
	if not check.is_ok():
		return check
	var restored := room.copy()
	_insert(restored)
	_next_id = maxi(_next_id, restored.id + 1)
	balance -= cost
	total_spent += cost
	_after_mutation(true)
	room_added.emit(restored)
	return ActionResult.success("Redid construction of %s (%s)." % [t.display_name, Money.format(cost)], -cost, room.copy())


# --- lift shafts: extend and shorten ----------------------------------------------------------

## Checks resizing a lift shaft to span new_bottom..new_bottom + new_height - 1. Extending
## costs cost_per_floor per added storey; shortening refunds the refund percentage of
## cost_per_floor per removed storey. The shaft keeps its id and bays. Never mutates state.
func check_resize(room_id: int, new_bottom: int, new_height: int) -> ActionResult:
	var room := get_room(room_id)
	if room == null:
		return ActionResult.failure(ActionResult.Code.NOT_FOUND, "There is no lift shaft there.")
	var t := rules.get_type(room.type_id)
	if not t.is_lift():
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Only lift shafts can be extended or shortened.")
	if new_bottom == room.floor_index and new_height == room.height:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "The lift shaft already has that size.")
	var new_top := new_bottom + new_height - 1
	# The new span must contain at least one storey of the old one (resizing, not moving).
	if new_top < room.floor_index or new_bottom > room.top_floor():
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "A lift shaft can only be extended or shortened, not moved.")
	var geometry := _check_geometry(room.type_id, room.bay, new_bottom, new_height, room.id)
	if not geometry.is_ok():
		return geometry
	# Storeys being removed must not hold anything up.
	var removed: Array[Vector2i] = []
	for f in range(room.floor_index, room.top_floor() + 1):
		if f < new_bottom or f > new_top:
			for b in range(room.bay, room.end_bay()):
				removed.append(Vector2i(b, f))
	var dependents := _dependents_on_cells(room, removed)
	if not dependents.is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE,
				"Cannot shorten: %d room(s) rest on or hang from the floors being removed." % dependents.size())
	var added := _count_added(room, new_bottom, new_top)
	var removed_floors := _count_removed(room, new_bottom, new_top)
	var spend := t.cost_per_floor * added
	var refund := rules.shorten_refund_for(room.type_id, removed_floors)
	if balance < spend:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS,
				"Not enough money: extending needs %s, you have %s." % [Money.format(spend), Money.format(balance)])
	var limit := _account_limit(refund - spend, spend, refund)
	if not limit.is_ok():
		return limit
	return ActionResult.success("%s: %s" % [t.display_name, Money.format(refund - spend)], refund - spend)


func _count_added(room: RoomInstance, new_bottom: int, new_top: int) -> int:
	return maxi(room.floor_index - new_bottom, 0) + maxi(new_top - room.top_floor(), 0)


func _count_removed(room: RoomInstance, new_bottom: int, new_top: int) -> int:
	return maxi(new_bottom - room.floor_index, 0) + maxi(room.top_floor() - new_top, 0)


## Resizes a lift shaft (see check_resize). The result's `room` is the shaft after resizing and
## `money_delta` the net money change; `spent` and `refunded` record the ledger parts for undo.
func resize(room_id: int, new_bottom: int, new_height: int) -> ActionResult:
	var check := check_resize(room_id, new_bottom, new_height)
	if not check.is_ok():
		return check
	var room := get_room(room_id)
	var t := rules.get_type(room.type_id)
	var new_top := new_bottom + new_height - 1
	var spend := t.cost_per_floor * _count_added(room, new_bottom, new_top)
	var refund := rules.shorten_refund_for(room.type_id, _count_removed(room, new_bottom, new_top))
	var before := room.copy()
	var after := RoomInstance.new(room.id, room.type_id, room.bay, new_bottom, room.width, new_height)
	_replace(before, after)
	balance += refund - spend
	total_spent += spend
	total_refunded += refund
	_after_mutation(true)
	var verb := "Extended" if new_height > before.height else "Shortened"
	var res := ActionResult.success("%s %s to floors %s–%s (%s)." % [verb, t.display_name,
			Floors.label(new_bottom), Floors.label(new_top), Money.format(refund - spend)], refund - spend, after.copy())
	res.spent = spend
	res.refunded = refund
	res.previous = before
	return res


## Undo/redo of a resize: puts the shaft back to `target` and reverses (or re-applies) the
## exact ledger amounts. `spent_delta`/`refunded_delta` are added to the totals (negative to
## reverse). Fully validated; nothing changes on failure.
func apply_resize(current: RoomInstance, target: RoomInstance, spent_delta: int, refunded_delta: int) -> ActionResult:
	var existing := get_room(current.id)
	if existing == null or not existing.equals(current):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot change the lift shaft: it no longer matches.")
	var t := rules.get_type(current.type_id)
	if t == null or t.width_bays != target.width or target.id != current.id:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot change the lift shaft: its definition changed.")
	var geometry := _check_geometry(target.type_id, target.bay, target.floor_index, target.height, current.id)
	if not geometry.is_ok():
		return geometry
	var removed: Array[Vector2i] = []
	for c: Vector2i in _cells_of(current):
		if not target.spans_floor(c.y):
			removed.append(c)
	if not _dependents_on_cells(current, removed).is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "Cannot change the lift shaft: rooms depend on those floors.")
	var delta := refunded_delta - spent_delta
	if total_spent + spent_delta < 0 or total_refunded + refunded_delta < 0:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot change the lift shaft: ledger record mismatch.")
	if balance + delta < 0:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS, "Not enough money to change the lift shaft back.")
	var limit := _account_limit(delta, spent_delta, refunded_delta)
	if not limit.is_ok():
		return limit
	_replace(existing, target.copy())
	balance += delta
	total_spent += spent_delta
	total_refunded += refunded_delta
	_after_mutation(true)
	var res := ActionResult.success("%s now spans floors %s–%s." % [t.display_name, Floors.label(target.floor_index),
			Floors.label(target.top_floor())], delta, target.copy())
	res.previous = current.copy()
	return res


# --- restoration (used by the save codec) ---------------------------------------------------

## Adds a room during load. Applies the full geometry rules, but no money changes.
## Rooms must be restored in floor order so support can be verified.
func restore_room(room: RoomInstance) -> ActionResult:
	if room.id < 1 or _rooms.has(room.id):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Duplicate or invalid room id %d." % room.id)
	var t := rules.get_type(room.type_id)
	if t == null:
		return ActionResult.failure(ActionResult.Code.UNKNOWN_TYPE, "Unknown room type '%s'." % room.type_id)
	if room.width != t.width_bays:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Room %d has the wrong width." % room.id)
	if not t.allows_height(room.height):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Room %d has an invalid height." % room.id)
	var geometry := _check_geometry(room.type_id, room.bay, room.floor_index, room.height)
	if not geometry.is_ok():
		return geometry
	_insert(room.copy())
	return ActionResult.success("")


## Sets money/id counters during load (after rooms are restored). Values are validated by the codec.
func restore_counters(p_balance: int, p_spent: int, p_refunded: int, p_next_id: int,
		p_income: int = 0, p_expenses: int = 0, p_clock_seconds: int = SimClock.START_SECONDS) -> void:
	balance = p_balance
	total_spent = p_spent
	total_refunded = p_refunded
	total_income = p_income
	total_expenses = p_expenses
	clock.seconds = p_clock_seconds
	_next_id = p_next_id
	revision = 0


# --- simulation money -----------------------------------------------------------------------

## Books income and expenses from the running simulation in one step. Expenses are capped so
## the balance never goes negative; the unpaid remainder is returned so the caller can report it.
## Negative amounts are treated as zero, and income that would push the balance or a lifetime
## total past GameRules.MAX_MONEY is not booked, so every value stays loadable.
func settle(income: int, expenses: int) -> int:
	income = maxi(income, 0)
	expenses = maxi(expenses, 0)
	var limit := GameRules.MAX_MONEY
	income = mini(income, mini(limit - balance, limit - total_income))
	var available := balance + income
	var paid := mini(mini(expenses, available), limit - total_expenses)
	balance = available - paid
	total_income += income
	total_expenses += paid
	if income != 0 or paid != 0:
		_after_mutation(true)
	return expenses - paid


## The ledger identity every valid state satisfies.
func ledger_balanced() -> bool:
	return balance == rules.starting_balance - total_spent + total_refunded + total_income - total_expenses


# --- internals ------------------------------------------------------------------------------

func _insert(room: RoomInstance) -> void:
	layout_revision += 1
	_rooms[room.id] = room
	for b in range(room.bay, room.end_bay()):
		_cells[Vector2i(b, room.floor_index)] = room.id
	for f in range(room.floor_index + 1, room.top_floor() + 1):
		for b in range(room.bay, room.end_bay()):
			_cells[Vector2i(b, f)] = room.id


func _erase(room: RoomInstance) -> void:
	layout_revision += 1
	_rooms.erase(room.id)
	for c: Vector2i in _cells_of(room):
		_cells.erase(c)


## Swaps a structure for a resized copy with the same id (emits removed + added so views redraw).
func _replace(old_room: RoomInstance, new_room: RoomInstance) -> void:
	var current: RoomInstance = _rooms[old_room.id]
	_erase(current)
	room_removed.emit(current)
	_insert(new_room)
	room_added.emit(new_room)


func _after_mutation(money: bool) -> void:
	revision += 1
	if money:
		money_changed.emit(balance)
	changed.emit()


## Full consistency check used by tests and after loading. Returns problems found (empty = OK).
func verify_integrity() -> PackedStringArray:
	var problems := PackedStringArray()
	if balance < 0:
		problems.append("Negative balance.")
	var cell_count := 0
	for r: RoomInstance in _rooms.values():
		cell_count += r.width * r.height
		for c: Vector2i in _cells_of(r):
			if _cells.get(c, -1) != r.id:
				problems.append("Cell map mismatch for room %d." % r.id)
		var sf := support_floor_for_span(r.floor_index, r.top_floor())
		if sf != NO_SUPPORT_NEEDED:
			for b in range(r.bay, r.end_bay()):
				if not _cells.has(Vector2i(b, sf)):
					problems.append("Room %d is unsupported." % r.id)
		var t := rules.get_type(r.type_id)
		if t == null or not t.allows_height(r.height):
			problems.append("Room %d has an invalid type or height." % r.id)
		if r.id >= _next_id:
			problems.append("Room id %d is not below next id." % r.id)
		if r.bay < 0 or r.end_bay() > rules.plot_width or not rules.has_floor(r.floor_index) or not rules.has_floor(r.top_floor()):
			problems.append("Room %d is out of bounds." % r.id)
	if cell_count != _cells.size():
		problems.append("Cell count mismatch (overlap or stale cells).")
	var money: Array[int] = [balance, total_spent, total_refunded, total_income, total_expenses]
	for m: int in money:
		if m < 0 or m > GameRules.MAX_MONEY:
			problems.append("A money value is outside the storable range.")
			break
	if not ledger_balanced():
		problems.append("Money ledger does not balance.")
	if clock.seconds < 0:
		problems.append("Negative clock.")
	return problems

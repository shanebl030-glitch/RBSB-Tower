## Authoritative, deterministic tower simulation state for v0.1.0 (construction only).
##
## TowerState knows nothing about rendering, input or files. All mutations go through
## validated methods that either apply completely or leave the state untouched.
##
## Placement rules (enforced for building, undo/redo and save restoration):
##   * the room type exists;
##   * the room lies fully inside the plot (0 <= bay, bay + width <= plot width, floor in range);
##   * the room type allows that floor;
##   * it does not overlap any existing room;
##   * on floors above ground, every bay beneath it is occupied (no overhangs or floating rooms);
##   * the balance covers its cost (the balance can never become negative).
## Demolition is refused while any room rests on the room being removed.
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
## Increments on every mutation; used to track unsaved changes.
var revision: int = 0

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


func is_occupied(bay: int, floor_index: int) -> bool:
	return _cells.has(Vector2i(bay, floor_index))


func highest_floor() -> int:
	var top := -1
	for r: RoomInstance in _rooms.values():
		top = maxi(top, r.floor_index)
	return top


func count_by_type() -> Dictionary[String, int]:
	var counts: Dictionary[String, int] = {}
	for id: String in rules.type_ids():
		counts[id] = 0
	for r: RoomInstance in _rooms.values():
		counts[r.type_id] = counts.get(r.type_id, 0) + 1
	return counts


## Rooms that rest (at least partly) directly on top of the given room.
func rooms_supported_by(room: RoomInstance) -> Array[RoomInstance]:
	var result: Array[RoomInstance] = []
	var seen: Dictionary[int, bool] = {}
	for b in range(room.bay, room.end_bay()):
		var above := room_at(b, room.floor_index + 1)
		if above != null and not seen.has(above.id):
			seen[above.id] = true
			result.append(above)
	return result


# --- validation -----------------------------------------------------------------------------

## Checks whether a room of `type_id` can be built at (bay, floor). Never mutates state.
func check_build(type_id: String, bay: int, floor_index: int) -> ActionResult:
	var geometry := _check_geometry(type_id, bay, floor_index)
	if not geometry.is_ok():
		return geometry
	var t := rules.get_type(type_id)
	if balance < t.cost:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS,
				"Not enough money: %s needs %s, you have %s." % [t.display_name, Money.format(t.cost), Money.format(balance)])
	return ActionResult.success("%s: %s" % [t.display_name, Money.format(t.cost)], -t.cost)


func _check_geometry(type_id: String, bay: int, floor_index: int, ignore_id: int = -1) -> ActionResult:
	var t := rules.get_type(type_id)
	if t == null:
		return ActionResult.failure(ActionResult.Code.UNKNOWN_TYPE, "Unknown room type '%s'." % type_id)
	if bay < 0 or bay + t.width_bays > rules.plot_width or floor_index < 0 or floor_index >= rules.floor_count:
		return ActionResult.failure(ActionResult.Code.OUT_OF_BOUNDS, "%s does not fit inside the plot here." % t.display_name)
	if not t.allows_floor(floor_index):
		return ActionResult.failure(ActionResult.Code.FLOOR_NOT_ALLOWED,
				"%s: %s." % [t.display_name, t.floor_rule_text()])
	for b in range(bay, bay + t.width_bays):
		var occupant_id: int = _cells.get(Vector2i(b, floor_index), -1)
		if occupant_id != -1 and occupant_id != ignore_id:
			return ActionResult.failure(ActionResult.Code.OVERLAP,
					"Space is occupied by %s." % rules.get_type(_rooms[occupant_id].type_id).display_name)
	if floor_index > 0:
		for b in range(bay, bay + t.width_bays):
			if not _cells.has(Vector2i(b, floor_index - 1)):
				return ActionResult.failure(ActionResult.Code.UNSUPPORTED,
						"Unsupported: every bay below %s must already be built." % t.display_name)
	return ActionResult.success("")


## Checks whether a room can be demolished. Never mutates state.
func check_demolish(room_id: int) -> ActionResult:
	var room := get_room(room_id)
	if room == null:
		return ActionResult.failure(ActionResult.Code.NOT_FOUND, "There is no room there to demolish.")
	var above := rooms_supported_by(room)
	if not above.is_empty():
		return ActionResult.failure(ActionResult.Code.SUPPORTS_ROOMS_ABOVE,
				"Cannot demolish: %s supports %d room(s) above. Remove those first." % [
					rules.get_type(room.type_id).display_name, above.size()])
	var refund := rules.refund_for(room.type_id)
	return ActionResult.success("Demolish %s: refund %s" % [rules.get_type(room.type_id).display_name, Money.format(refund)], refund, room)


# --- mutations ------------------------------------------------------------------------------

func build(type_id: String, bay: int, floor_index: int) -> ActionResult:
	var check := check_build(type_id, bay, floor_index)
	if not check.is_ok():
		return check
	var t := rules.get_type(type_id)
	var room := RoomInstance.new(_next_id, type_id, bay, floor_index, t.width_bays)
	_next_id += 1
	_insert(room)
	balance -= t.cost
	total_spent += t.cost
	_after_mutation(true)
	room_added.emit(room)
	return ActionResult.success("Built %s for %s." % [t.display_name, Money.format(t.cost)], -t.cost, room.copy())


func demolish(room_id: int) -> ActionResult:
	var check := check_demolish(room_id)
	if not check.is_ok():
		return check
	var room := get_room(room_id)
	var refund := rules.refund_for(room.type_id)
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
	_erase(existing)
	balance += cost
	total_spent -= cost
	_after_mutation(true)
	room_removed.emit(existing)
	return ActionResult.success("Undid construction of %s (%s returned)." % [rules.get_type(room.type_id).display_name, Money.format(cost)], cost, room.copy())


## Reverses a demolition exactly: restores the room (same id) and takes back the refund.
func revert_demolish(room: RoomInstance, refund: int) -> ActionResult:
	if _rooms.has(room.id):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: room id already in use.")
	var t := rules.get_type(room.type_id)
	if t == null or t.width_bays != room.width:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot undo: room definition changed.")
	var geometry := _check_geometry(room.type_id, room.bay, room.floor_index)
	if not geometry.is_ok():
		return geometry
	if balance < refund or total_refunded < refund:
		return ActionResult.failure(ActionResult.Code.INSUFFICIENT_FUNDS, "Cannot undo: balance cannot cover the refund.")
	var restored := room.copy()
	_insert(restored)
	_next_id = maxi(_next_id, restored.id + 1)
	balance -= refund
	total_refunded -= refund
	_after_mutation(true)
	room_added.emit(restored)
	return ActionResult.success("Undid demolition of %s (%s refund reversed)." % [t.display_name, Money.format(refund)], -refund, room.copy())


## Re-applies an undone build (redo), keeping the original room id so later history stays valid.
func reapply_build(room: RoomInstance, cost: int) -> ActionResult:
	if _rooms.has(room.id):
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: room id already in use.")
	var t := rules.get_type(room.type_id)
	if t == null or t.width_bays != room.width or t.cost != cost:
		return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: room definition changed.")
	var check := check_build(room.type_id, room.bay, room.floor_index)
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
	var geometry := _check_geometry(room.type_id, room.bay, room.floor_index)
	if not geometry.is_ok():
		return geometry
	_insert(room.copy())
	return ActionResult.success("")


## Sets money/id counters during load (after rooms are restored). Values are validated by the codec.
func restore_counters(p_balance: int, p_spent: int, p_refunded: int, p_next_id: int) -> void:
	balance = p_balance
	total_spent = p_spent
	total_refunded = p_refunded
	_next_id = p_next_id
	revision = 0


# --- internals ------------------------------------------------------------------------------

func _insert(room: RoomInstance) -> void:
	_rooms[room.id] = room
	for b in range(room.bay, room.end_bay()):
		_cells[Vector2i(b, room.floor_index)] = room.id


func _erase(room: RoomInstance) -> void:
	_rooms.erase(room.id)
	for b in range(room.bay, room.end_bay()):
		_cells.erase(Vector2i(b, room.floor_index))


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
		cell_count += r.width
		for b in range(r.bay, r.end_bay()):
			if _cells.get(Vector2i(b, r.floor_index), -1) != r.id:
				problems.append("Cell map mismatch for room %d." % r.id)
			if r.floor_index > 0 and not _cells.has(Vector2i(b, r.floor_index - 1)):
				problems.append("Room %d is unsupported." % r.id)
		if r.id >= _next_id:
			problems.append("Room id %d is not below next id." % r.id)
		if r.bay < 0 or r.end_bay() > rules.plot_width or r.floor_index < 0 or r.floor_index >= rules.floor_count:
			problems.append("Room %d is out of bounds." % r.id)
	if cell_count != _cells.size():
		problems.append("Cell count mismatch (overlap or stale cells).")
	return problems

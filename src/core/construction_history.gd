## Linear undo/redo history for construction and demolition.
##
## Entries store exact room snapshots and money amounts, so undo is an exact reversal
## (an undone build returns its full cost; an undone demolition takes its refund back).
## Every step is re-validated by TowerState before it is applied; if validation fails the
## history is left unchanged and the failure is reported. History is session-only and is
## cleared on new game and load (it is not stored in save files).
class_name ConstructionHistory
extends RefCounted

enum Kind { BUILD, DEMOLISH, RESIZE }

const MAX_ENTRIES := 200

class Entry:
	var kind: Kind
	var room: RoomInstance
	var amount: int
	## RESIZE only: the shaft before the change, and the exact ledger parts it booked.
	var before: RoomInstance = null
	var spent: int = 0
	var refunded: int = 0
	## DEMOLISH only: every room removed (a whole connected lobby, or just `room`), sorted by bay.
	var rooms: Array[RoomInstance] = []
	## U4 §6.2: the grandfathered close-pair table before the action; undo restores it exactly.
	var pairs: Dictionary[Vector2i, Vector2i] = {}

	func _init(p_kind: Kind, p_room: RoomInstance, p_amount: int) -> void:
		kind = p_kind
		room = p_room
		amount = p_amount

var _undo: Array[Entry] = []
var _redo: Array[Entry] = []


func clear() -> void:
	_undo.clear()
	_redo.clear()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo_count() -> int:
	return _undo.size()


func redo_count() -> int:
	return _redo.size()


## Builds through the history so the action can be undone.
func build(state: TowerState, type_id: String, bay: int, floor_index: int, height: int = 0) -> ActionResult:
	var pairs := state.close_pairs_snapshot()
	var result := state.build(type_id, bay, floor_index, height)
	if result.is_ok():
		var e := Entry.new(Kind.BUILD, result.room.copy(), -result.money_delta)
		e.pairs = pairs
		_push(e)
	return result


func demolish(state: TowerState, room_id: int) -> ActionResult:
	var pairs := state.close_pairs_snapshot()
	var result := state.demolish(room_id)
	if result.is_ok():
		var e := Entry.new(Kind.DEMOLISH, result.room.copy(), result.money_delta)
		e.pairs = pairs
		for r: RoomInstance in result.rooms:
			e.rooms.append(r.copy())
		if e.rooms.is_empty():
			e.rooms.append(result.room.copy())
		_push(e)
	return result


## Extends or shortens a lift shaft through the history (undo restores size and money exactly).
func resize(state: TowerState, room_id: int, new_bottom: int, new_height: int) -> ActionResult:
	var pairs := state.close_pairs_snapshot()
	var result := state.resize(room_id, new_bottom, new_height)
	if result.is_ok():
		var e := Entry.new(Kind.RESIZE, result.room.copy(), result.money_delta)
		e.pairs = pairs
		e.before = result.previous.copy()
		e.spent = result.spent
		e.refunded = result.refunded
		_push(e)
	return result


func undo(state: TowerState) -> ActionResult:
	if _undo.is_empty():
		return ActionResult.failure(ActionResult.Code.NOTHING_TO_UNDO, "Nothing to undo.")
	var entry: Entry = _undo.back()
	var result: ActionResult
	match entry.kind:
		Kind.BUILD:
			result = state.revert_build(entry.room, entry.amount, entry.pairs)
		Kind.DEMOLISH:
			result = state.revert_demolish_group(entry.rooms, entry.amount, entry.pairs)
		_:
			result = state.apply_resize(entry.room, entry.before, -entry.spent, -entry.refunded, entry.pairs)
	if result.is_ok():
		_undo.pop_back()
		_redo.append(entry)
	return result


func redo(state: TowerState) -> ActionResult:
	if _redo.is_empty():
		return ActionResult.failure(ActionResult.Code.NOTHING_TO_REDO, "Nothing to redo.")
	var entry: Entry = _redo.back()
	var result: ActionResult
	match entry.kind:
		Kind.BUILD:
			result = state.reapply_build(entry.room, entry.amount)
		Kind.DEMOLISH:
			# Redo removes exactly the recorded rooms: each must still match, and (for a lobby)
			# the connected group must be exactly those sections again.
			for r: RoomInstance in entry.rooms:
				var current := state.get_room(r.id)
				if current == null or not current.equals(r):
					return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: the room no longer matches.")
			var group := state.lobby_group(entry.room.id)
			if group.size() != entry.rooms.size():
				return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: the lobby has changed.")
			result = state.demolish(entry.room.id)
		_:
			result = state.apply_resize(entry.before, entry.room, entry.spent, entry.refunded)
	if result.is_ok():
		_redo.pop_back()
		_undo.append(entry)
	return result


func _push(entry: Entry) -> void:
	_undo.append(entry)
	if _undo.size() > MAX_ENTRIES:
		_undo.pop_front()
	_redo.clear()

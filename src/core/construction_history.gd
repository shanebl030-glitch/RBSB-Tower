## Linear undo/redo history for construction and demolition.
##
## Entries store exact room snapshots and money amounts, so undo is an exact reversal
## (an undone build returns its full cost; an undone demolition takes its refund back).
## Every step is re-validated by TowerState before it is applied; if validation fails the
## history is left unchanged and the failure is reported. History is session-only and is
## cleared on new game and load (it is not stored in save files).
class_name ConstructionHistory
extends RefCounted

enum Kind { BUILD, DEMOLISH }

const MAX_ENTRIES := 200

class Entry:
	var kind: Kind
	var room: RoomInstance
	var amount: int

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
func build(state: TowerState, type_id: String, bay: int, floor_index: int) -> ActionResult:
	var result := state.build(type_id, bay, floor_index)
	if result.is_ok():
		_push(Entry.new(Kind.BUILD, result.room.copy(), -result.money_delta))
	return result


func demolish(state: TowerState, room_id: int) -> ActionResult:
	var result := state.demolish(room_id)
	if result.is_ok():
		_push(Entry.new(Kind.DEMOLISH, result.room.copy(), result.money_delta))
	return result


func undo(state: TowerState) -> ActionResult:
	if _undo.is_empty():
		return ActionResult.failure(ActionResult.Code.NOTHING_TO_UNDO, "Nothing to undo.")
	var entry: Entry = _undo.back()
	var result: ActionResult
	if entry.kind == Kind.BUILD:
		result = state.revert_build(entry.room, entry.amount)
	else:
		result = state.revert_demolish(entry.room, entry.amount)
	if result.is_ok():
		_undo.pop_back()
		_redo.append(entry)
	return result


func redo(state: TowerState) -> ActionResult:
	if _redo.is_empty():
		return ActionResult.failure(ActionResult.Code.NOTHING_TO_REDO, "Nothing to redo.")
	var entry: Entry = _redo.back()
	var result: ActionResult
	if entry.kind == Kind.BUILD:
		result = state.reapply_build(entry.room, entry.amount)
	else:
		var current := state.get_room(entry.room.id)
		if current == null or not current.equals(entry.room):
			return ActionResult.failure(ActionResult.Code.INVALID_STATE, "Cannot redo: the room no longer matches.")
		result = state.demolish(entry.room.id)
	if result.is_ok():
		_redo.pop_back()
		_undo.append(entry)
	return result


func _push(entry: Entry) -> void:
	_undo.append(entry)
	if _undo.size() > MAX_ENTRIES:
		_undo.pop_front()
	_redo.clear()

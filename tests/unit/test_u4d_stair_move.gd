## Slice U4d (docs/RETROFIT-PROPOSAL.md §15 item 2, decision R9; Shano's approvals 8054674565
## and 8059087312): "Move stair flight". One flight moves to another place on the same storeys in
## one undoable step, for a fixed $4,000 charged once on success. It is refused, with every
## conflict named and nothing charged, where the new place breaks the stairs' own rules (bounds,
## overlap with rooms, stairs or shafts, support), where rooms rest on the old place, or where any
## room reachable before would become unreachable. Rooms already cut off do not block it.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState
var history: ConstructionHistory


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = 50_000_000
	state = TowerState.new(rules)
	history = ConstructionHistory.new()


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := history.build(state, type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


func _state_json() -> String:
	return JSON.stringify(SaveCodec.state_to_dict(state))


func _ids(list: Array[RoomInstance]) -> Array[int]:
	var out: Array[int] = []
	for r: RoomInstance in list:
		out.append(r.id)
	out.sort()
	return out


## Ground-floor lobbies at bays 0-41, a lift G-1 at bays 9-11 (through a lobby and an office),
## offices at bays 4-35 on floors 1 and 2, and the flight at bays 36-37 joining floors 1 and 2: the
## only way up to the floor 2 offices. Returns [flight, floor-2 offices...].
func _tower() -> Array[RoomInstance]:
	for b in range(0, 42, 6):
		_b("lobby", b, 0)
	for f in [1, 2]:
		for b in range(4, 36, 8):
			_b("office", b, f)
	_b("lift", 9, 0, 2)
	var flight := _b("stairs", 36, 1)
	var out: Array[RoomInstance] = [flight]
	for b in range(4, 36, 8):
		out.append(state.room_at(b, 2))
	return out


func test_the_stair_move_fee_is_4000_from_the_rules() -> void:
	check_eq(rules.stair_move_fee, 4000, "shipped fee (decision R9)")


func test_a_legal_move_keeps_the_flight_and_charges_4000_once() -> void:
	var flight := _tower()[0]
	var balance := state.balance
	var spent := state.total_spent
	var preview := state.check_move_stairs(flight.id, 2)
	check(preview.is_ok(), "moving the flight to bays 2-3 is legal: %s" % preview.message)
	check_eq(preview.money_delta, -4000, "the preview states the fee")
	check_eq(state.balance, balance, "checking charges nothing")
	var r := history.move_stairs(state, flight.id, 2)
	check(r.is_ok(), "moved: %s" % r.message)
	var moved := state.get_room(flight.id)
	check(moved != null, "the flight keeps its id")
	check_eq([moved.bay, moved.floor_index, moved.height, moved.width], [2, 1, 2, 2], "new place, same storeys")
	check(state.room_at(36, 1) == null and state.room_at(37, 2) == null, "the old place is free")
	check_eq(state.balance, balance - 4000, "$4,000 charged")
	check_eq(state.total_spent, spent + 4000, "booked as spending")
	check_eq(r.money_delta, -4000, "the result states the charge")
	check(r.message.contains("$4,000"), "the message states the fee: %s" % r.message)
	check(state.ledger_balanced(), "ledger balanced")
	check(state.verify_integrity().is_empty(), "integrity %s" % state.verify_integrity())
	check_eq(history.undo_count(), 4 * 2 + 7 + 2 + 1, "one history entry for the move")


func test_refusals_name_the_conflict_and_change_nothing() -> void:
	var flight := _tower()[0]
	var before := _state_json()
	var shaft := state.shaft_at(9, 1)
	var cases: Array = [
		["same place", 36, ActionResult.Code.INVALID_STATE],
		["off the plot", 63, ActionResult.Code.OUT_OF_BOUNDS],
		# Through offices is allowed since IS1 (test_is1b_stairs_moves_saves); never through a shaft.
		["into the lift shaft", 9, ActionResult.Code.OVERLAP],
		["over nothing", 44, ActionResult.Code.UNSUPPORTED],
		["cuts off floor 2", 38, ActionResult.Code.CUTS_OFF],
	]
	for c: Array in cases:
		var r := history.move_stairs(state, flight.id, int(c[1]))
		check(not r.is_ok(), "%s is refused" % c[0])
		check_eq(r.code, c[2], "%s: code (%s)" % [c[0], r.message])
		check_eq(r.money_delta, 0, "%s: nothing charged" % c[0])
		check(r.message != "", "%s: a reason is given" % c[0])
		check_eq(_state_json(), before, "%s: nothing changed" % c[0])
	check_eq(_ids(state.check_move_stairs(flight.id, 9).blockers), _ids([shaft] as Array[RoomInstance]),
			"the overlap names the shaft in the way")
	check_eq(history.undo_count(), 4 * 2 + 7 + 2, "no history entry for a refusal")


func test_moving_away_from_the_only_way_up_lists_the_rooms_it_would_cut_off() -> void:
	var tower := _tower()
	var flight := tower[0]
	var r := state.check_move_stairs(flight.id, 38)
	check_eq(r.code, ActionResult.Code.CUTS_OFF, "refused: %s" % r.message)
	check_eq(_ids(r.rooms), _ids(tower.slice(1)), "the four floor 2 offices are named")
	check(r.message.contains("Office Suite"), "the message names them: %s" % r.message)
	# Bays 0-1: the floor 1 landing would stand apart from the offices (a gap at bays 2-3).
	check_eq(state.check_move_stairs(flight.id, 0).code, ActionResult.Code.CUTS_OFF, "a gap on floor 1 cuts off too")


func test_every_conflict_is_reported_together_for_the_preview() -> void:
	var flight := _tower()[0]
	var r := state.check_move_stairs(flight.id, 44)
	check_eq(r.code, ActionResult.Code.UNSUPPORTED, "first conflict: support (%s)" % r.message)
	check(r.message.contains("Unsupported"), "support is named: %s" % r.message)
	check(r.message.contains("cut off"), "and the rooms it would cut off: %s" % r.message)
	check_eq(r.rooms.size(), 4, "the cut-off rooms are listed as well")


func test_rooms_resting_on_the_old_place_block_the_move() -> void:
	var flight := _tower()[0]
	var above := _b("office", 30, 3) # bays 30-37 on floor 3: rests on an office and the flight
	var r := state.check_move_stairs(flight.id, 2)
	check_eq(r.code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "refused: %s" % r.message)
	check_eq(_ids(r.blockers), [above.id] as Array[int], "names the office resting on it")


func test_a_flight_holding_up_another_flight_cannot_move() -> void:
	var flight := _tower()[0]
	var upper := _b("stairs", 36, 3) # floors 3-4, resting on the flight's floor 2 storey
	var r := state.check_move_stairs(flight.id, 2)
	check_eq(r.code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "refused: %s" % r.message)
	check_eq(_ids(r.blockers), [upper.id] as Array[int], "names the flight above")


func test_a_room_already_cut_off_does_not_block_a_move() -> void:
	var flight := _tower()[0]
	var lonely := _b("cafe", 50, 0) # no lobby or landing reaches it
	check(state.check_move_stairs(flight.id, 2).is_ok(), "legal despite the café that was already cut off")
	check(state.get_room(lonely.id) != null, "the café is untouched")


func test_only_stairs_can_be_moved() -> void:
	_tower()
	var office := state.room_at(4, 1)
	check_eq(state.check_move_stairs(office.id, 40).code, ActionResult.Code.INVALID_STATE, "an office cannot be moved")
	check_eq(state.check_move_stairs(9999, 2).code, ActionResult.Code.NOT_FOUND, "an unknown id")
	var lift := state.room_at(9, 0)
	var shaft := state.shaft_at(10, 0)
	check(lift != null and shaft != null, "fixture has a lobby and a shaft at bay 10")
	check_eq(state.check_move_stairs(shaft.id, 44).code, ActionResult.Code.INVALID_STATE, "a lift shaft cannot be moved")


func test_not_enough_money_is_refused_and_charges_nothing() -> void:
	var flight := _tower()[0]
	var income := state.total_income
	var expenses := rules.starting_balance + income - state.total_spent + state.total_refunded - 3999
	state.restore_counters(3999, state.total_spent, state.total_refunded, state.next_id(), income, expenses)
	check(state.ledger_balanced(), "fixture ledger balanced at $3,999")
	var before := _state_json()
	var r := history.move_stairs(state, flight.id, 2)
	check_eq(r.code, ActionResult.Code.INSUFFICIENT_FUNDS, "refused: %s" % r.message)
	check_eq(_state_json(), before, "nothing changed")


func test_undo_and_redo_reverse_the_layout_and_the_fee_exactly() -> void:
	var flight := _tower()[0]
	var before := _state_json()
	var balance := state.balance
	check(history.move_stairs(state, flight.id, 2).is_ok(), "moved")
	var after := _state_json()
	var u := history.undo(state)
	check(u.is_ok(), "undo: %s" % u.message)
	check_eq(_state_json(), before, "undo restores the layout and every account exactly")
	check_eq(state.balance, balance, "the fee is returned")
	var r := history.redo(state)
	check(r.is_ok(), "redo: %s" % r.message)
	check_eq(_state_json(), after, "redo re-applies the move and the fee")
	check(state.ledger_balanced() and state.verify_integrity().is_empty(), "consistent after redo")


func test_undo_of_a_move_is_refused_cleanly_when_its_old_place_is_taken() -> void:
	var flight := _tower()[0]
	check(history.move_stairs(state, flight.id, 2).is_ok(), "moved")
	# Take the old place outside the history (as a later, non-undoable change would).
	check(state.build("stairs", 36, 1).is_ok(), "a new flight where the old one stood")
	var before := _state_json()
	var count := history.undo_count()
	var u := history.undo(state)
	check_eq(u.code, ActionResult.Code.OVERLAP, "undo refused: %s" % u.message)
	check_eq(_state_json(), before, "nothing changed, no fee returned")
	check_eq(history.undo_count(), count, "the entry stays for later")


## Two staggered flights in the column where a shaft is wanted (bays 36-38): one at bays 36-37
## joining floors 1-2, one at bays 38-39 joining floors 3-4 (resting on an office). Lifts at bays
## 9-11 and 43-45 reach both halves. The shaft is refused naming both flights; moving the upper
## one first is refused (nothing holds it up at bays 2-3 yet); moving the lower one, then the
## upper one onto it, lets the shaft be built. Undo takes all three back exactly.
func test_a_column_blocked_by_two_flights_needs_both_moved() -> void:
	for b in range(0, 54, 6):
		_b("lobby", b, 0)
	for f in [1, 2]:
		for b in [4, 12, 20, 28, 38, 46]:
			_b("office", b, f)
	for f in [3, 4]:
		for b in [4, 12, 20, 28, 40]:
			_b("office", b, f)
	_b("lift", 9, 0, 5)
	_b("lift", 43, 0, 5)
	var a := _b("stairs", 36, 1)
	var b2 := _b("stairs", 38, 3)
	var was_d: Dictionary = SaveCodec.state_to_dict(state)
	var shaft := state.check_build("lift", 36, 0, 5)
	check_eq(shaft.code, ActionResult.Code.OVERLAP, "the shaft is blocked (%s)" % shaft.message)
	check_eq(_ids(shaft.blockers), _ids([a, b2] as Array[RoomInstance]), "both flights are named")
	check_eq(state.check_move_stairs(b2.id, 2).code, ActionResult.Code.UNSUPPORTED, "the upper flight cannot go first")
	check(history.move_stairs(state, a.id, 2).is_ok(), "the lower flight moves")
	shaft = state.check_build("lift", 36, 0, 5)
	check_eq(_ids(shaft.blockers), [b2.id] as Array[int], "now only the upper flight is in the way")
	check(history.move_stairs(state, b2.id, 2).is_ok(), "the upper flight moves onto the lower one")
	var built := history.build(state, "lift", 36, 0, 5)
	check(built.is_ok(), "the shaft is built: %s" % built.message)
	check(state.verify_integrity().is_empty(), "integrity %s" % state.verify_integrity())
	for i in 3:
		var u := history.undo(state)
		check(u.is_ok(), "undo %d: %s" % [i, u.message])
	# Ids are never reused, so undoing the shaft's build keeps the id counter moving on; every
	# room and every account is exactly as before.
	var now_d: Dictionary = SaveCodec.state_to_dict(state)
	now_d.erase("next_room_id")
	was_d.erase("next_room_id")
	check_eq(JSON.stringify(now_d), JSON.stringify(was_d), "all three undone exactly, both fees returned")


func test_a_moved_flight_round_trips_through_a_save() -> void:
	var flight := _tower()[0]
	check(history.move_stairs(state, flight.id, 2).is_ok(), "moved")
	var text := SaveCodec.encode(state, 1_798_000_000)
	var loaded := SaveCodec.decode(text, rules)
	check(loaded.ok, "loads: %s" % loaded.error)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(loaded.state)), _state_json(), "identical after loading")
	check_eq(int(JSON.parse_string(text)["schema_version"]), 9, "format set by the shaft through an office (9), not by the move")

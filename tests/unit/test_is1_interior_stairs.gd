## Interior stairs IS1 (approved 8211901247; docs/INTERIOR-STAIRS-PROPOSAL.md §5): a stair flight
## may be retrofitted through rooms (lobby outside its entrance run, café, office, flat, Manager's
## Office) for the base price plus $2,000 per room it passes through. Never through another flight
## or a lift shaft, never unsupported, never blocking a lobby entrance, and never costing a room any
## of its places or its access: such placements are refused, naming the room, and change nothing.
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


## The rooms and money, without the id counter (undo never hands an id back).
func _layout_json() -> String:
	var d := SaveCodec.state_to_dict(state)
	d.erase("next_room_id")
	return JSON.stringify(d)


## Ground-floor lobbies at bays 0-53; offices at bays 0-31 on floors 1 and 2 (four each); on
## floor 1 also a café at 32-37 and a flat at 38-49.
func _tower() -> void:
	for b in range(0, 54, 6):
		_b("lobby", b, 0)
	for f in [1, 2]:
		for b in range(0, 32, 8):
			_b("office", b, f)
	_b("cafe", 32, 1)
	_b("apartment", 38, 1)


func test_the_retrofit_fee_is_2000_from_the_rules() -> void:
	check_eq(rules.stair_retrofit_fee, 2000, "approved fee (8211901247)")


func test_a_flight_at_an_office_edge_passes_through_both_offices_for_8000_plus_4000() -> void:
	_tower()
	var low := state.base_at(8, 1)
	var high := state.base_at(8, 2)
	var balance := state.balance
	var preview := state.check_build("stairs", 8, 1)
	check(preview.is_ok(), "legal at the office edge: %s" % preview.message)
	check_eq(preview.money_delta, -(8000 + 2 * 2000), "base price plus $2,000 for each office passed through")
	check_eq(preview.rooms.size(), 2, "the preview names the two rooms passed through")
	check(preview.message.contains("$2,000"), "and states the retrofit fee: %s" % preview.message)
	var flight := _b("stairs", 8, 1)
	check_eq(state.balance, balance - 12000, "charged once, in full")
	check_eq(state.stairs_at(8, 1).id, flight.id, "the flight is on its own layer")
	check_eq(state.base_at(8, 1), low, "the office keeps its cells")
	check_eq(state.base_at(9, 2), high, "on both storeys")
	check_eq(state.room_at(8, 1).id, flight.id, "a click there picks the flight (it stands in front)")
	check_eq(state.rooms_at(8, 1).size(), 2, "both share the cell")
	check(state.has_stairs_crossing(), "the tower now has interior stairs")
	check_eq(state.free_stretches(low), [Vector2i(10, 6)] as Array[Vector2i], "the office's uncovered stretch is beside the flight")


func test_a_flight_on_free_bays_costs_the_base_price_and_changes_no_format() -> void:
	_tower()
	var flight := _b("stairs", 54, 0)
	check_eq(state.total_spent - _spent_without(flight), 8000, "no fee on free bays")
	check(not state.has_stairs_crossing(), "no interior stairs")
	check(SaveCodec.version_for(state) < SaveCodec.INTERIOR_STAIRS_VERSION, "saved in an older format")


func _spent_without(_flight: RoomInstance) -> int:
	var total := 0
	for r: RoomInstance in state.rooms():
		if r.type_id != "stairs":
			total += rules.get_type(r.type_id).cost_for(r.height)
	return total


func test_through_a_cafe_a_flat_and_a_lobby_outside_its_entrance() -> void:
	_tower()
	var c := state.check_build("stairs", 34, 1)
	check(c.is_ok(), "through the café, its upper storey over open floor 2: %s" % c.message)
	check_eq(c.money_delta, -10000, "one room passed through")
	_b("cafe", 32, 2)
	var through_cafe := state.check_build("stairs", 33, 1)
	check(through_cafe.is_ok(), "café over café: %s" % through_cafe.message)
	check_eq(through_cafe.money_delta, -12000, "two rooms")
	_b("apartment", 38, 2)
	var through_flat := state.check_build("stairs", 44, 1)
	check(through_flat.is_ok(), "through two flats: %s" % through_flat.message)
	var lobby := state.check_build("stairs", 2, 0)
	check(lobby.is_ok(), "ground floor to floor 1 through a lobby (its entrance stays clear) and an office: %s" % lobby.message)
	check_eq(lobby.money_delta, -12000, "lobby and office")


func test_through_the_managers_office_but_never_over_his_desk() -> void:
	for b in range(0, 24, 6):
		_b("lobby", b, 0)
	var mo := _b("manager_office", 0, 1)
	_b("cafe", 0, 2)
	var ok := state.check_build("stairs", 0, 1)
	check(ok.is_ok(), "at the left end, clear of the desk: %s" % ok.message)
	for bay: int in [mo.end_bay() - 3, mo.end_bay() - 2]:
		var r := state.check_build("stairs", bay, 1)
		check(not r.is_ok(), "over the desk at bay %d is refused" % bay)
		check(r.message.contains("desk"), "and says the office would lose its desk: %s" % r.message)
		check(r.code == ActionResult.Code.ROOM_LOSES_PLACES, "with its own reason code")


func test_never_through_another_flight_or_a_lift_shaft() -> void:
	_tower()
	_b("stairs", 8, 1)
	var over := state.check_build("stairs", 9, 1)
	check(not over.is_ok() and over.code == ActionResult.Code.OVERLAP, "not over another flight: %s" % over.message)
	check(over.message.contains("Stairs"), "named: %s" % over.message)
	_b("lift", 20, 0, 3)
	var through_lift := state.check_build("stairs", 21, 1)
	check(not through_lift.is_ok() and through_lift.code == ActionResult.Code.OVERLAP, "not through a shaft: %s" % through_lift.message)
	var lift_through := state.check_build("lift", 7, 0, 3)
	check(not lift_through.is_ok() and lift_through.code == ActionResult.Code.OVERLAP, "nor a shaft through the flight: %s" % lift_through.message)


func test_never_unsupported() -> void:
	_tower()
	# A room always stands on built bays, so a flight inside one is supported; past the lobbies
	# (bay 54 on) the support rule still refuses a flight with nothing beneath it.
	var r := state.check_build("stairs", 54, 1)
	check(not r.is_ok() and r.code == ActionResult.Code.UNSUPPORTED, "refused over open ground: %s" % r.message)


func test_a_lobby_entrance_is_never_blocked() -> void:
	_b("lobby", 0, 0)
	_b("cafe", 0, 1)
	_b("lift", 0, 0, 2)
	# The lift leaves bays 3-5 as the entrance; a flight at 3-4 would leave one bay.
	var r := state.check_build("stairs", 3, 0)
	check(not r.is_ok() and r.code == ActionResult.Code.NO_ENTRANCE, "the entrance is never blocked: %s" % r.message)


func test_a_room_that_would_lose_places_is_refused_by_name_and_nothing_changes() -> void:
	for b in range(0, 24, 6):
		_b("lobby", b, 0)
	var office := _b("office", 4, 1)
	_b("office", 4, 2)
	_b("lift", 4, 0, 3) # bays 4-6 through both offices
	var before := _state_json()
	var balance := state.balance
	# A flight at 9-10 leaves bays 7-8 and 11 uncovered: room for one desk column of three.
	var r := state.check_build("stairs", 9, 1)
	check(not r.is_ok() and r.code == ActionResult.Code.ROOM_LOSES_PLACES, "refused: %s" % r.message)
	check(r.message.contains("Office") and r.message.contains("2 of its 6 desks"), "names the room and what it would keep: %s" % r.message)
	check_eq(r.blockers.size(), 2, "both offices it passes through would lose desks")
	check(r.blockers.size() > 0 and r.blockers[0].id == office.id, "and both are outlined, lowest first")
	var built := history.build(state, "stairs", 9, 1)
	check(not built.is_ok(), "building there is refused the same way")
	check_eq(_state_json(), before, "nothing changed")
	check_eq(state.balance, balance, "nothing charged")


func test_rooms_cannot_be_built_over_a_standing_flight() -> void:
	for b in range(0, 24, 6):
		_b("lobby", b, 0)
	_b("stairs", 4, 0)
	var r := state.check_build("office", 0, 1)
	check(not r.is_ok() and r.code == ActionResult.Code.OVERLAP and r.message.contains("Stairs"), "unchanged: %s" % r.message)


func test_the_arrival_point_moves_off_a_flight_that_covers_the_room_centre() -> void:
	_tower()
	var office := state.base_at(8, 1)
	var centre := TransportNetwork.bay_center_x(office.bay, office.width)
	check_eq(state.arrival_point(office), centre, "the centre before")
	_b("stairs", 11, 1) # bays 11-12 cover the centre of bays 8-15
	var x := state.arrival_point(office)
	var bay := x / TransportNetwork.X_UNITS_PER_BAY
	check(x != centre and (bay < 11 or bay > 12), "the arrival point is on an uncovered stretch (x %d)" % x)


func test_undo_and_redo_return_and_recharge_the_fee_exactly() -> void:
	_tower()
	var before := _layout_json()
	var balance := state.balance
	var spent := state.total_spent
	_b("stairs", 8, 1)
	check_eq(state.balance, balance - 12000, "charged")
	check(history.undo(state).is_ok(), "undo")
	check_eq(state.balance, balance, "fee returned in full")
	check_eq(state.total_spent, spent, "spending record restored")
	check_eq(_layout_json(), before, "the layout and accounts are exactly as before")
	check(history.redo(state).is_ok(), "redo")
	check_eq(state.balance, balance - 12000, "charged again")
	check(state.stairs_at(8, 1) != null, "and the flight is back")


func test_demolishing_the_flight_refunds_half_the_base_and_gives_the_space_back() -> void:
	_tower()
	var office := state.base_at(8, 1)
	var flight := _b("stairs", 8, 1)
	var balance := state.balance
	check(history.demolish(state, flight.id).is_ok(), "demolished")
	check_eq(state.balance, balance + 4000, "half the base price; the retrofit fee is a service")
	check_eq(state.free_stretches(office), [Vector2i(8, 8)] as Array[Vector2i], "the office is whole again")
	check(not state.has_stairs_crossing(), "no interior stairs left")


func test_a_room_a_flight_passes_through_can_be_demolished_and_undo_restores_it() -> void:
	_tower()
	_b("stairs", 0, 1) # left end of the floor 1 and 2 offices at bays 0-7
	var office := state.base_at(2, 2)
	check(history.demolish(state, office.id).is_ok(), "the upper office can go: the flight stands on floor 1's office cells")
	check(state.stairs_at(0, 2) != null, "the flight stays")
	check(history.undo(state).is_ok(), "undo puts the office back around the flight")
	check_eq(state.base_at(2, 2).id, office.id, "same office")
	check(state.has_stairs_crossing(), "and the flight passes through it again")


## History may put a room back where flights now stand (a demolition undone after flights were
## placed in its space): the room is only restored if it keeps every place, as a new flight would
## require. Otherwise undo is refused, naming the room, and nothing changes.
func test_undoing_a_demolition_around_flights_that_would_cost_it_places_is_refused() -> void:
	for b in range(0, 24, 6):
		_b("lobby", b, 0)
	var office := _b("office", 0, 1)
	check(history.demolish(state, office.id).is_ok(), "office demolished")
	# Two flights (outside the history) stand where it was: bays 2-3 and 5-6, ground floor to 1.
	check(state.build("stairs", 2, 0).is_ok(), "flight at 2-3")
	check(state.build("stairs", 5, 0).is_ok(), "flight at 5-6")
	var before := _state_json()
	var r := history.undo(state)
	check(not r.is_ok() and r.code == ActionResult.Code.ROOM_LOSES_PLACES, "undo refused: %s" % r.message)
	check(r.message.contains("Office") and r.message.contains("desks"), "naming the office: %s" % r.message)
	check_eq(_state_json(), before, "nothing changed")
	# With one flight there it keeps every desk, so undo brings it back around it.
	check(state.demolish(state.stairs_at(5, 0).id).is_ok(), "one flight removed")
	check(history.undo(state).is_ok(), "now the office comes back around the other flight")
	check(state.has_stairs_crossing(), "and the flight passes through it")
	check(state.verify_integrity().is_empty(), "integrity holds: %s" % state.verify_integrity())

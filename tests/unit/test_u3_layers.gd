## Slice U3 (design §12, review resolutions §12.15, owner decisions U3-A to U3-E, James's design
## clearance 8043626329): a lift shaft may stand inside a lobby. The two structures keep their own
## ids, prices and refunds; a shared cell is held by both layers. Every connected lobby keeps an
## entrance of 2 free adjacent bays (U3-E) after every mutation, people arrive and leave only at
## entrance points, support is judged on the layout after the operation, and L3 still refuses
## lobby demolition while any shaft stands in it. Refusals change nothing.
## Created By Shane BlackbuRn
extends TestCase

const LOBBY_COST := 25000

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


func _bays(rooms: Array) -> Array[int]:
	var out: Array[int] = []
	for r: RoomInstance in rooms:
		out.append(r.bay)
	return out


## Residents and staff: the people who must never be lost or duplicated by an edit (visitors and
## the founder, F1, come and go by their own schedule).
func _tenant_ids(sim: TowerSim) -> Array[int]:
	var out: Array[int] = []
	for p: Person in sim.people.values():
		if p.is_tenant():
			out.append(p.id)
	out.sort()
	return out


func _ids(rooms: Array) -> Array[int]:
	var out: Array[int] = []
	for r: RoomInstance in rooms:
		out.append(r.id)
	return out


func _state_json(s: TowerState = null) -> String:
	return JSON.stringify(SaveCodec.state_to_dict(s if s != null else state))


func _clean(what: String, s: TowerState = null) -> void:
	var problems := (s if s != null else state).verify_integrity()
	check(problems.is_empty(), "%s: integrity %s" % [what, problems])


## True when x (sim units) on `floor_index` touches a shaft span: inside a covered bay, or on the
## boundary of one.
func _covered(s: TowerState, floor_index: int, x: int) -> bool:
	var bay := x / TransportNetwork.X_UNITS_PER_BAY
	if s.shaft_at(bay, floor_index) != null:
		return true
	return x % TransportNetwork.X_UNITS_PER_BAY == 0 and s.shaft_at(bay - 1, floor_index) != null


## A refusal must leave the tower and the history exactly as they were.
func _expect_refused(r: ActionResult, code: ActionResult.Code, before: String, what: String) -> void:
	check(not r.is_ok(), "%s is refused" % what)
	check_eq(r.code, code, "%s: refusal code (%s)" % [what, r.message])
	check_eq(_state_json(), before, "%s: nothing changed" % what)
	_clean(what)


# --- the overlap rule ---------------------------------------------------------------------------

func test_a_lift_can_stand_anywhere_inside_a_lobby_with_both_ids_and_prices_kept() -> void:
	for lift_bay: int in [0, 1, 3, 4, 6, 9]:
		before_each()
		var a := _b("lobby", 0, 0)
		var b := _b("lobby", 6, 0)
		var balance := state.balance
		var lift := _b("lift", lift_bay, 0, 4)
		if lift == null:
			continue
		check_eq(balance - state.balance, rules.get_type("lift").cost_for(4), "bay %d: the lift's own price, charged once" % lift_bay)
		check(lift.id != a.id and lift.id != b.id, "bay %d: its own id" % lift_bay)
		for bay in range(lift_bay, lift_bay + 3):
			var base: RoomInstance = state.base_at(bay, 0)
			check(base != null and base.type_id == "lobby", "bay %d/%d: the lobby still holds the cell" % [lift_bay, bay])
			check_eq(state.shaft_at(bay, 0).id, lift.id, "bay %d/%d: the shaft holds it too" % [lift_bay, bay])
			check_eq(_ids(state.rooms_at(bay, 0)), [base.id, lift.id], "bay %d/%d: both layers, lobby first" % [lift_bay, bay])
			check_eq(state.room_at(bay, 0).id, lift.id, "bay %d/%d: the shared cell targets the shaft (U3-D)" % [lift_bay, bay])
		check(state.has_overlap(), "bay %d: the tower has a shared cell" % lift_bay)
		check_eq(_bays(state.lobby_group(a.id)), [0, 6], "bay %d: the lobby group is unchanged" % lift_bay)
		_clean("lift at bay %d" % lift_bay)


## U3 allowed a shaft to share cells only with a lobby. U4 (Shano's approval 8054674565, R7
## withdrawn) widens that to every room that opts in (lobby, café, office, flat); stairs and
## other shafts still never share a cell (R8), and two base rooms never overlap.
func test_a_shaft_shares_cells_only_with_rooms_that_let_it_pass() -> void:
	_b("lobby", 0, 0)
	_b("lobby", 6, 0)
	_b("cafe", 20, 0)
	var lift := _b("lift", 40, 0, 4)
	var before := _state_json()
	check(state.check_build("lift", 21, 0, 3).is_ok(), "a lift over a café is allowed (U4)")
	check(state.check_build("cafe", 38, 0).is_ok(), "a café over a lift is allowed (U4)")
	check(state.check_build("stairs", 2, 0, 2).is_ok(), "stairs inside a lobby are allowed outside its entrance (IS1)")
	_expect_refused(state.build("stairs", 41, 0, 2), ActionResult.Code.OVERLAP, before, "stairs over a lift")
	_expect_refused(state.build("lift", 41, 0, 3), ActionResult.Code.OVERLAP, before, "a lift over a lift")
	_expect_refused(state.build("lobby", 0, 0), ActionResult.Code.OVERLAP, before, "a lobby over a lobby")
	_b("lift", 3, 0, 3)
	before = _state_json()
	_expect_refused(state.build("lift", 4, 0, 3), ActionResult.Code.OVERLAP, before, "a lift over a lift inside a lobby")
	check(state.check_build("office", 0, 1).is_ok(), "an office over the shaft is allowed (U4)")
	check(state.get_room(lift.id) != null, "the other shaft is untouched")


func test_a_lobby_can_be_laid_over_a_shaft_u3a() -> void:
	var lift := _b("lift", 20, 0, 4)
	var balance := state.balance
	var lobby := _b("lobby", 18, 0)
	check(lobby != null, "a lobby section is laid over the shaft")
	if lobby == null:
		return
	check_eq(balance - state.balance, LOBBY_COST, "the lobby's own price")
	check_eq(state.shaft_at(21, 0).id, lift.id, "the shaft keeps its cells")
	check_eq(state.base_at(21, 0).id, lobby.id, "the lobby holds them as well")
	_clean("lobby over shaft")


# --- entrances (R1, U3-E) -----------------------------------------------------------------------

func test_an_uncovered_section_keeps_exactly_todays_centre_point() -> void:
	var a := _b("lobby", 0, 0)
	var b := _b("lobby", 6, 0)
	_b("lift", 9, 0, 3)
	check_eq(state.entrance_point(a), TransportNetwork.bay_center_x(0, 6), "uncovered section: its centre")
	check_eq(state.entrance_span(a), Vector2i(0, 6), "its whole width is free")
	check_eq(state.entrance_span(b), Vector2i(6, 3), "the other section's free run beside the shaft")


func test_a_covered_centre_moves_to_the_middle_of_the_nearest_free_two_bay_run() -> void:
	# [lift bay, expected span (first bay, bays), expected point in sim x]
	var cases: Array[Array] = [[2, Vector2i(0, 2), 10], [1, Vector2i(4, 2), 50], [3, Vector2i(0, 3), 15]]
	for c: Array in cases:
		before_each()
		var a := _b("lobby", 0, 0)
		_b("lobby", 6, 0)
		_b("lift", c[0], 0, 3)
		check_eq(state.entrance_span(a), c[1], "lift at bay %d: entrance span" % c[0])
		check_eq(state.entrance_point(a), c[2], "lift at bay %d: entrance point" % c[0])
		check(not _covered(state, 0, state.entrance_point(a)), "lift at bay %d: the point is clear of the shaft" % c[0])


func test_a_fully_covered_section_is_allowed_while_its_lobby_keeps_another_entrance() -> void:
	# U4: shafts this close are only possible in layouts from older versions (grandfathered);
	# a 0-bay gap stands in for that here, so the U3 rule is still tested on them.
	rules.lift_min_gap_bays = 0
	var a := _b("lobby", 0, 0)
	var b := _b("lobby", 6, 0)
	_b("lift", 0, 0, 3)
	var second := _b("lift", 3, 0, 3)
	check(second != null, "the second shaft covering the rest of the section is allowed")
	check_eq(state.entrance_span(a), Vector2i(0, 0), "the covered section has no entrance")
	check_eq(state.entrance_point(a), -1, "and contributes no point")
	var net := TransportNetwork.new(state)
	check_eq(net.lobby_points, [Vector2i(0, TransportNetwork.bay_center_x(6, 6))] as Array[Vector2i], "only the open section is an entrance")
	_clean("fully covered section")
	check_eq(_bays(state.lobby_group(b.id)), [0, 6], "the group still reaches the covered section")


func test_a_placement_that_would_leave_a_lobby_without_an_entrance_is_refused_u3e() -> void:
	# U4: shafts this close are only possible in layouts from older versions (grandfathered);
	# a 0-bay gap stands in for that here, so the U3 rule is still tested on them.
	rules.lift_min_gap_bays = 0
	_b("lobby", 0, 0)
	_b("lift", 0, 0, 3)
	var before := _state_json()
	var r := state.build("lift", 3, 0, 3)
	_expect_refused(r, ActionResult.Code.NO_ENTRANCE, before, "a shaft walling off the lobby")
	check(r.message.contains("leave 2 free bays") and r.message.contains("bays 0–5"), "the reason names the lobby: %s" % r.message)
	check_eq(state.check_build("lift", 3, 0, 3).code, ActionResult.Code.NO_ENTRANCE, "the check agrees with the build")
	# Extending a shaft down into the lobby floor.
	var upper := _b("lift", 3, 1, 3)
	before = _state_json()
	_expect_refused(state.resize(upper.id, 0, 4), ActionResult.Code.NO_ENTRANCE, before, "extending a shaft down into the last entrance")
	# Laying a lobby section over shafts that would cover it all.
	_b("lift", 30, 0, 3)
	_b("lift", 33, 0, 3)
	before = _state_json()
	_expect_refused(state.build("lobby", 30, 0), ActionResult.Code.NO_ENTRANCE, before, "a lobby laid over two shafts")


func test_the_entrance_rule_holds_for_the_resulting_groups_of_undo_and_redo() -> void:
	# A covered section joined to an uncovered neighbour; the shafts are built outside the
	# history, so undoing the neighbour would strand the covered section: refused whole.
	# U4: shafts this close are only possible in layouts from older versions (grandfathered);
	# a 0-bay gap stands in for that here, so the U3 rule is still tested on them.
	rules.lift_min_gap_bays = 0
	_b("lobby", 0, 0)
	_b("lobby", 6, 0)
	check(state.build("lift", 0, 0, 3).is_ok() and state.build("lift", 3, 0, 3).is_ok(), "shafts cover the left section")
	var before := _state_json()
	var undo_n := history.undo_count()
	_expect_refused(history.undo(state), ActionResult.Code.NO_ENTRANCE, before, "undoing the open neighbour")
	check_eq(history.undo_count(), undo_n, "the undo entry stays")
	# Redo of a lobby that would now be walled off.
	before_each()
	rules.lift_min_gap_bays = 0
	_b("lobby", 30, 0)
	check(history.undo(state).is_ok(), "undo the lobby")
	check(state.build("lift", 30, 0, 3).is_ok() and state.build("lift", 33, 0, 3).is_ok(), "shafts fill the space")
	before = _state_json()
	_expect_refused(history.redo(state), ActionResult.Code.NO_ENTRANCE, before, "redoing a lobby over the shafts")
	# Undo of a demolition that would restore a walled-off lobby.
	before_each()
	rules.lift_min_gap_bays = 0
	var lobby := _b("lobby", 0, 0)
	check(history.demolish(state, lobby.id).is_ok(), "demolish")
	check(state.build("lift", 0, 0, 3).is_ok() and state.build("lift", 3, 0, 3).is_ok(), "shafts fill the space")
	before = _state_json()
	_expect_refused(history.undo(state), ActionResult.Code.NO_ENTRANCE, before, "restoring the lobby under the shafts")


# --- navigation data ----------------------------------------------------------------------------

func test_a_shaft_lists_every_lobby_it_stands_in_and_a_lobby_lists_its_shafts() -> void:
	# U4: shafts this close are only possible in layouts from older versions (grandfathered);
	# a 0-bay gap stands in for that here, so the U3 rule is still tested on them.
	rules.lift_min_gap_bays = 0
	var a := _b("lobby", 0, 0)
	var b := _b("lobby", 7, 0) # bay 6 stays empty between two separate lobbies
	var bridge := _b("lift", 5, 0, 3) # bays 5-7: touches both
	var inner := _b("lift", 0, 0, 3) # leaves bays 3-4 free: the left lobby keeps its entrance
	var groups: Array = state.lobby_groups_for_shaft(bridge.id)
	check_eq(groups.size(), 2, "the bridging shaft stands in two lobbies")
	if groups.size() == 2:
		check_eq(_ids(groups[0]), [a.id], "the left lobby first")
		check_eq(_ids(groups[1]), [b.id], "then the right one")
	check_eq(state.lobby_groups_for_shaft(inner.id).size(), 1, "an inner shaft is in one lobby")
	check_eq(_ids(state.shafts_in_group(state.lobby_group(a.id))), [inner.id, bridge.id], "the left lobby lists both shafts, by bay")
	check_eq(_ids(state.shafts_in_group(state.lobby_group(b.id))), [bridge.id], "the right lobby lists the bridging shaft")
	var outside := _b("lift", 40, 0, 3)
	check(state.lobby_groups_for_shaft(outside.id).is_empty(), "a shaft outside any lobby lists none")


func test_a_shaft_across_two_sections_of_one_lobby_lists_that_lobby_once() -> void:
	_b("lobby", 0, 0)
	_b("lobby", 6, 0)
	var lift := _b("lift", 4, 0, 3)
	var groups: Array = state.lobby_groups_for_shaft(lift.id)
	check_eq(groups.size(), 1, "one connected lobby")
	if groups.size() == 1:
		check_eq(_bays(groups[0]), [0, 6], "with both sections")


# --- support and structure (R3) -----------------------------------------------------------------

func test_lobby_demolition_is_refused_from_every_section_while_a_shaft_stands_in_it_l3() -> void:
	var a := _b("lobby", 0, 0)
	var b := _b("lobby", 6, 0)
	var lift := _b("lift", 4, 0, 3)
	var before := _state_json()
	for s: RoomInstance in [a, b]:
		var r := history.demolish(state, s.id)
		_expect_refused(r, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, before, "demolishing from bay %d" % s.bay)
		check_eq(_ids(r.blockers), [lift.id], "the shaft is named as the blocker")
		check(r.message.contains("Lift"), "the reason names the shaft: %s" % r.message)
	var gone := history.demolish(state, state.room_at(5, 0).id)
	check(gone.is_ok(), "demolish on the shared cell removes the shaft: %s" % gone.message)
	check(state.get_room(a.id) != null and state.get_room(b.id) != null, "and never the lobby")
	check(state.shaft_at(5, 0) == null and state.base_at(5, 0).id == a.id, "the lobby holds the cell alone again")
	_clean("after removing the shaft")


func test_a_basement_under_a_shared_cell_does_not_block_removing_the_shaft() -> void:
	_b("lobby", 0, 0)
	_b("lobby", 6, 0)
	var lift := _b("lift", 3, 0, 4)
	var cafe := _b("cafe", 0, -1) # hangs from floor 0, bays 0-5 (the lobby, partly shared)
	var r := history.demolish(state, lift.id)
	check(r.is_ok(), "the lobby still holds every cell the café hangs from: %s" % r.message)
	check(history.undo(state).is_ok(), "undo the removal")
	var shorter := history.resize(state, lift.id, 1, 3)
	check(shorter.is_ok(), "raising the shaft's bottom off the lobby floor is allowed: %s" % shorter.message)
	check(state.get_room(cafe.id) != null, "the café stays")
	_clean("after shortening")
	check(history.undo(state).is_ok(), "undo the shortening")
	check_eq([state.get_room(lift.id).floor_index, state.get_room(lift.id).height], [0, 4], "the shaft is back")
	_clean("after undo")


func test_a_room_on_a_shaft_top_still_blocks_shortening_and_removal() -> void:
	_b("lobby", 0, 0)
	_b("lobby", 6, 0)
	var lift := _b("lift", 3, 0, 4) # floors G-3
	var stairs := _b("stairs", 3, 4) # bays 3-4, floors 4-5: rests on the shaft top only
	var before := _state_json()
	var r := history.resize(state, lift.id, 0, 3)
	_expect_refused(r, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, before, "shortening under the stairs")
	_expect_refused(history.demolish(state, lift.id), ActionResult.Code.SUPPORTS_ROOMS_ABOVE, before, "removing under the stairs")
	check(state.get_room(stairs.id) != null, "the stairs stay")


func test_a_shaft_never_supports_itself_when_resized() -> void:
	var lift := _b("lift", 40, 0, 4)
	var before := _state_json()
	_expect_refused(state.resize(lift.id, 1, 3), ActionResult.Code.UNSUPPORTED, before, "raising a free-standing shaft off the ground")


func test_shaft_layer_changes_never_touch_the_lobby_layer() -> void:
	var a := _b("lobby", 0, 0)
	var lift := _b("lift", 3, 1, 3) # floors 1-3, resting on the lobby
	check(history.resize(state, lift.id, 0, 4).is_ok(), "extend down into the lobby (3 free bays stay)")
	_clean("after extending into the lobby")
	check_eq(state.base_at(4, 0).id, a.id, "the lobby keeps the shared cells")
	check(history.undo(state).is_ok(), "undo the extension")
	check(state.shaft_at(4, 0) == null and state.base_at(4, 0).id == a.id, "undo frees only the shaft layer")
	_clean("after undo")
	check(history.redo(state).is_ok() and history.demolish(state, lift.id).is_ok(), "redo, then remove the shaft")
	check(state.get_room(a.id) != null and state.base_at(3, 0).id == a.id, "the lobby is untouched")
	_clean("after removal")


func test_integrity_catches_stale_and_missing_layer_cells() -> void:
	_b("lobby", 0, 0)
	var lift := _b("lift", 3, 0, 3)
	_clean("baseline")
	state._shaft_cells.erase(Vector2i(4, 1))
	check(not state.verify_integrity().is_empty(), "a missing shaft cell is reported")
	state._shaft_cells[Vector2i(4, 1)] = lift.id
	state._shaft_cells[Vector2i(50, 3)] = lift.id
	check(not state.verify_integrity().is_empty(), "a stale shaft cell is reported")
	state._shaft_cells.erase(Vector2i(50, 3))
	state._cells[Vector2i(4, 1)] = lift.id
	check(not state.verify_integrity().is_empty(), "a shaft cell in the base layer is reported")
	state._cells.erase(Vector2i(4, 1))
	_clean("restored")


# --- saves (R4) ---------------------------------------------------------------------------------

func _version(text: String) -> int:
	return int((JSON.parse_string(text) as Dictionary)["schema_version"])


## Re-seals a save after `change` edits its parsed document, with a freshly computed checksum.
func _resealed(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	change.call(doc)
	var st: Dictionary = doc["state"]
	var canonical := st.duplicate(true)
	canonical.erase("sim")
	doc["checksum"] = SaveCodec.checksum(canonical)
	return JSON.stringify(doc, "\t", true)


func test_the_writer_uses_format_8_only_while_a_shaft_stands_in_a_lobby() -> void:
	_b("lobby", 0, 0)
	_b("lift", 20, 0, 3)
	check_eq(_version(SaveCodec.encode(state, 1)), 7, "no shared cell: format 7")
	var lift := _b("lift", 2, 0, 3)
	var text := SaveCodec.encode(state, 1)
	check_eq(_version(text), 8, "a shaft in a lobby: format 8")
	var res := SaveCodec.decode(text, rules)
	check(res.ok, "format 8 loads: %s" % res.error)
	if res.ok:
		check_eq(_state_json(res.state), _state_json(), "exactly the same tower")
		check_eq(res.schema_version, 8, "the file's own format is reported")
		check_eq(res.state.shaft_at(3, 0).id, lift.id, "the shaft layer is restored")
		check_eq(res.state.base_at(3, 0).type_id, "lobby", "and the lobby layer")
		_clean("loaded", res.state)
	check(history.demolish(state, lift.id).is_ok(), "remove the last interior shaft")
	check_eq(_version(SaveCodec.encode(state, 1)), 7, "back to format 7")


func test_a_format_7_or_older_file_with_a_shared_cell_is_refused_even_resealed() -> void:
	_b("lobby", 0, 0)
	_b("lift", 2, 0, 3)
	var text := SaveCodec.encode(state, 1)
	for old: int in [7, 6]:
		var forged := _resealed(text, func(doc: Dictionary) -> void: doc["schema_version"] = old)
		var res := SaveCodec.decode(forged, rules)
		check(not res.ok, "format %d with a shaft in a lobby is refused" % old)
		check(res.error.contains("invalid room layout") or res.error.contains("occupied"), "format %d: a layout reason: %s" % [old, res.error])


func test_a_loaded_layout_must_keep_every_lobby_entrance() -> void:
	_b("lobby", 0, 0)
	_b("lift", 0, 0, 3)
	var text := SaveCodec.encode(state, 1)
	var forged := _resealed(text, func(doc: Dictionary) -> void:
		var rooms: Array = (doc["state"] as Dictionary)["rooms"]
		var next := int((doc["state"] as Dictionary)["next_room_id"])
		rooms.append({"id": next, "type": "lift", "bay": 3, "floor": 0, "height": 3})
		(doc["state"] as Dictionary)["next_room_id"] = next + 1)
	var res := SaveCodec.decode(forged, rules)
	check(not res.ok, "a walled-off lobby in a save is refused")
	check(res.error.contains("entrance"), "with the entrance reason: %s" % res.error)


func test_loading_does_not_depend_on_room_order_in_the_file() -> void:
	_b("lobby", 0, 0)
	_b("lift", 0, 0, 3)
	_b("lobby", 6, 0)
	var text := SaveCodec.encode(state, 1)
	var reversed := _resealed(text, func(doc: Dictionary) -> void:
		var rooms: Array = (doc["state"] as Dictionary)["rooms"]
		rooms.reverse())
	for t: String in [text, reversed]:
		var res := SaveCodec.decode(t, rules)
		check(res.ok, "loads in either order: %s" % res.error)
		if res.ok:
			check_eq(_state_json(res.state), _state_json(), "the same tower")


# --- simulation (R2) ----------------------------------------------------------------------------

func _people_tower() -> void:
	var build := func(type_id: String, bay: int, floor_index: int, height: int) -> ActionResult:
		return state.build(type_id, bay, floor_index, height)
	check_eq(DemoTowers.people_tower(build), "", "demo tower builds")


func test_towers_without_shared_cells_keep_exactly_their_old_entrance_points() -> void:
	_people_tower()
	var expected: Array[Vector2i] = []
	var by_id := state.rooms()
	by_id.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	for r: RoomInstance in by_id:
		if r.type_id == "lobby":
			expected.append(Vector2i(r.floor_index, TransportNetwork.bay_center_x(r.bay, r.width)))
	check_eq(TransportNetwork.new(state).lobby_points, expected, "centres, in room-id order, as before U3")


## Checks the entrance invariant on a running game: every entrance point is clear of every shaft,
## and everyone on the way out is heading for one of them.
func _check_points(sim: TowerSim, when: String) -> bool:
	var ok := true
	for p: Vector2i in sim.network.lobby_points:
		if _covered(state, p.x, p.y):
			fail("%s: entrance point %s touches a shaft" % [when, p])
			ok = false
	for person: Person in sim.people.values():
		if person.leaving and not person.legs.is_empty():
			var last: TransportNetwork.Leg = person.legs[person.legs.size() - 1]
			if not sim.network.lobby_points.has(Vector2i(last.to_floor, last.x)):
				fail("%s: person %d is heading out to %d/%d, not an entrance" % [when, person.id, last.to_floor, last.x])
				return false
	return ok


func test_live_trips_follow_an_entrance_through_adding_resizing_and_removing_a_shaft() -> void:
	# U4: shafts this close are only possible in layouts from older versions (grandfathered);
	# a 0-bay gap stands in for that here, so the U3 rule is still tested on them.
	rules.lift_min_gap_bays = 0
	_people_tower()
	var plain := TransportNetwork.new(state).lobby_points.duplicate()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(9 * 3600 - sim.now() if sim.now() < 9 * 3600 else 0)
	var ids := _tenant_ids(sim)
	# Lobby bays 22-27: a shaft at 24-26 covers its centre (x = 250).
	var r := state.build("lift", 24, -1, 2)
	check(r.is_ok(), "a shaft inside the busy lobby: %s" % r.message)
	if not r.is_ok():
		return
	var lift := r.room
	sim.ensure_synced()
	check(sim.network.lobby_points.has(Vector2i(0, 230)), "the covered section's point moved to bays 22-23 (x 230)")
	check(not sim.network.lobby_points.has(Vector2i(0, 250)), "and nobody arrives at the covered centre")
	var steps: Array[Callable] = [
		func() -> ActionResult: return state.resize(lift.id, -2, 3), # extend a storey down
		func() -> ActionResult: return state.resize(lift.id, -1, 2), # and back
	]
	for i in 900:
		sim.tick()
		if i % 300 == 0 and i > 0:
			var step: ActionResult = steps[i / 300 - 1].call()
			check(step.is_ok(), "resize during the rush: %s" % step.message)
		if i % 30 == 0 and not _check_points(sim, "tick %d" % i):
			return
	check(state.demolish(lift.id).is_ok(), "remove the shaft")
	sim.ensure_synced()
	check_eq(sim.network.lobby_points, plain, "removing it restores the original points exactly")
	for i in 600:
		sim.tick()
	check(_check_points(sim, "after removal"), "everyone heads for a real entrance")
	check_eq(_tenant_ids(sim), ids, "nobody was lost or duplicated")


func test_saves_on_every_tick_with_a_shaft_in_a_lobby_carry_on_identically() -> void:
	# U4: shafts this close are only possible in layouts from older versions (grandfathered);
	# a 0-bay gap stands in for that here, so the U3 rule is still tested on them.
	rules.lift_min_gap_bays = 0
	_people_tower()
	check(state.build("lift", 24, -1, 2).is_ok(), "shaft inside the lobby")
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(8 * 3600 + 1800 - sim.now() if sim.now() < 8 * 3600 + 1800 else 0)
	var ref: TowerSim = SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules).sim
	ref.run(300)
	var expected: Array[String] = []
	for i in 30:
		expected.append(JSON.stringify(ref.snapshot()))
		ref.tick()
	for i in 30:
		var res := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
		if not res.ok:
			fail("tick %d: did not load: %s" % [i, res.error])
			return
		res.sim.run(300)
		if JSON.stringify(res.sim.snapshot()) != expected[i]:
			fail("tick %d: diverged after reloading" % i)
			return
		sim.tick()
	check(true, "30 reloads matched the uninterrupted game")

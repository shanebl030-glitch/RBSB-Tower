## Slice L (owner requirement 8026795012, decisions L1–L3 approved in 8028307342): lobby sections
## built end to end form one connected lobby, derived from the rooms (no stored merge). A
## demolition on any section removes the whole connected lobby as one action with the exact
## summed refund and one undo step, and is refused as a whole, with every blocker named, while
## anything stands on or hangs from any section. Refusals change nothing.
## Created By Shane BlackbuRn
extends TestCase

const LOBBY_COST := 25000

var rules: GameRules
var state: TowerState
var history: ConstructionHistory


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = 5_000_000
	state = TowerState.new(rules)
	history = ConstructionHistory.new()


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := history.build(state, type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


func _ids(rooms: Array[RoomInstance]) -> Array[int]:
	var out: Array[int] = []
	for r: RoomInstance in rooms:
		out.append(r.id)
	return out


func _bays(rooms: Array[RoomInstance]) -> Array[int]:
	var out: Array[int] = []
	for r: RoomInstance in rooms:
		out.append(r.bay)
	return out


func _state_json() -> String:
	return JSON.stringify(SaveCodec.state_to_dict(state))


func _lobby_count() -> int:
	var n := 0
	for r: RoomInstance in state.rooms():
		if r.type_id == "lobby":
			n += 1
	return n


# --- grouping -----------------------------------------------------------------------------------

func test_sections_merge_whatever_the_build_order_and_direction() -> void:
	for order: Array in [[0, 6, 12], [12, 6, 0], [6, 0, 12], [6, 12, 0], [0, 12, 6], [12, 0, 6]]:
		before_each()
		var built: Array[RoomInstance] = []
		for b: int in order:
			built.append(_b("lobby", b, 0))
		for r: RoomInstance in built:
			var g := state.lobby_group(r.id)
			check_eq(_bays(g), [0, 6, 12], "order %s: section at %d belongs to one lobby, sorted by bay" % [order, r.bay])
		check_eq(_ids(state.lobby_group(built[0].id)), _ids(state.lobby_group(built[2].id)), "order %s: same membership from every section" % [order])


func test_gaps_and_other_rooms_keep_lobbies_separate() -> void:
	var a := _b("lobby", 0, 0)
	var b := _b("lobby", 7, 0) # one empty bay (6) between
	check_eq(_bays(state.lobby_group(a.id)), [0], "a gap keeps the left lobby on its own")
	check_eq(_bays(state.lobby_group(b.id)), [7], "and the right one")
	var c := _b("cafe", 13, 0)
	var d := _b("lobby", 19, 0)
	check_eq(_bays(state.lobby_group(b.id)), [7], "a café between lobbies separates them")
	check_eq(_bays(state.lobby_group(d.id)), [19], "café on the other side")
	check_eq(_bays(state.lobby_group(c.id)), [13], "a non-lobby room is its own demolition group")
	var lift := _b("lift", 25, 0, 3)
	var e := _b("lobby", 28, 0)
	check_eq(_bays(state.lobby_group(d.id)), [19], "a lift shaft between lobbies separates them")
	check_eq(_bays(state.lobby_group(e.id)), [28], "lobby right of the shaft")
	check_eq(_bays(state.lobby_group(lift.id)), [25], "the shaft is its own group")


func test_a_bridge_joins_two_lobbies_and_undo_splits_them_again() -> void:
	var a := _b("lobby", 0, 0)
	var b := _b("lobby", 6, 0)
	var c := _b("lobby", 18, 0)
	var d := _b("lobby", 24, 0)
	check_eq(_bays(state.lobby_group(a.id)), [0, 6], "left lobby")
	check_eq(_bays(state.lobby_group(d.id)), [18, 24], "right lobby")
	var balance := state.balance
	var bridge := _b("lobby", 12, 0)
	check_eq(balance - state.balance, LOBBY_COST, "the bridge costs one section: added area only")
	for r: RoomInstance in [a, b, bridge, c, d]:
		check_eq(_bays(state.lobby_group(r.id)), [0, 6, 12, 18, 24], "after the bridge, section %d is in one lobby" % r.bay)
	check(history.undo(state).is_ok(), "undo the bridge")
	check_eq(_bays(state.lobby_group(b.id)), [0, 6], "undo splits: left lobby")
	check_eq(_bays(state.lobby_group(c.id)), [18, 24], "undo splits: right lobby")
	check(history.redo(state).is_ok(), "redo the bridge")
	check_eq(_bays(state.lobby_group(a.id)), [0, 6, 12, 18, 24], "redo joins again")


func test_groups_are_derived_and_survive_a_save_round_trip() -> void:
	for b: int in [30, 0, 6, 36]:
		_b("lobby", b, 0)
	var res := SaveCodec.decode(SaveCodec.encode(state, 1), rules)
	check(res.ok, "save loads: %s" % res.error)
	if not res.ok:
		return
	var loaded: TowerState = res.state
	check_eq(_bays(loaded.lobby_group(loaded.room_at(6, 0).id)), [0, 6], "left lobby after load")
	check_eq(_bays(loaded.lobby_group(loaded.room_at(30, 0).id)), [30, 36], "right lobby after load")


# --- demolition ---------------------------------------------------------------------------------

func test_demolishing_any_section_removes_the_whole_lobby_in_one_undoable_step() -> void:
	for i in 3:
		before_each()
		var sections: Array[RoomInstance] = [_b("lobby", 0, 0), _b("lobby", 6, 0), _b("lobby", 12, 0)]
		var keep := _b("lobby", 30, 0) # a separate lobby is untouched
		history.clear()
		var refund := 3 * rules.refund_for("lobby", 1)
		var before := _state_json()
		var check_r := state.check_demolish(sections[i].id)
		check(check_r.is_ok(), "section %d: demolition allowed: %s" % [i, check_r.message])
		check_eq(check_r.money_delta, refund, "section %d: preview shows the summed refund" % i)
		check_eq(_ids(check_r.rooms), _ids(sections), "section %d: preview lists every section" % i)
		var balance := state.balance
		var r := history.demolish(state, sections[i].id)
		check(r.is_ok(), "section %d: demolished: %s" % [i, r.message])
		check_eq(state.balance - balance, refund, "section %d: exact refund" % i)
		check_eq(_lobby_count(), 1, "section %d: only the separate lobby is left" % i)
		check(state.get_room(keep.id) != null, "section %d: the separate lobby stays" % i)
		check(state.ledger_balanced(), "section %d: ledger balanced" % i)
		check(state.verify_integrity().is_empty(), "section %d: integrity %s" % [i, state.verify_integrity()])
		check_eq(history.undo_count(), 1, "section %d: one history entry" % i)
		var after := _state_json()
		check(history.undo(state).is_ok(), "section %d: undo" % i)
		check_eq(_state_json(), before, "section %d: one undo restores every section, ids and money exactly" % i)
		check(history.redo(state).is_ok(), "section %d: redo" % i)
		check_eq(_state_json(), after, "section %d: one redo removes the whole lobby again" % i)


## Every placement that leaves something resting on, or hanging from, part of the lobby.
func _blocker_cases() -> Array:
	return [
		["office over the left end", "office", 0, 1, 0],
		["office over the right end", "office", 10, 1, 0],
		["office over just the middle section", "office", 6, 1, 0],
		["apartment spanning two sections", "apartment", 3, 1, 0],
		["stairs standing on the middle", "stairs", 8, 1, 2],
		["café dug under the left end", "cafe", 0, -1, 0],
		["café dug under the right end", "cafe", 12, -1, 0],
	]


func test_anything_on_or_under_any_section_refuses_the_whole_demolition_from_every_section() -> void:
	for case: Array in _blocker_cases():
		before_each()
		var sections: Array[RoomInstance] = [_b("lobby", 0, 0), _b("lobby", 6, 0), _b("lobby", 12, 0)]
		var blocker := _b(case[1], case[2], case[3], case[4])
		var label: String = case[0]
		var name := rules.get_type(blocker.type_id).display_name
		for s: RoomInstance in sections:
			var before := _state_json()
			var undo_n := history.undo_count()
			var c := state.check_demolish(s.id)
			check_eq(c.code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "%s, from section %d: refused" % [label, s.bay])
			check(name in c.message and Floors.label(blocker.floor_index) in c.message, "%s, from %d: the reason names %s on floor %s (%s)" % [label, s.bay, name, Floors.label(blocker.floor_index), c.message])
			check_eq(_ids(c.blockers), [blocker.id], "%s, from %d: the blocker is identified" % [label, s.bay])
			var r := history.demolish(state, s.id)
			check(not r.is_ok(), "%s, from %d: demolition refused" % [label, s.bay])
			check_eq(_state_json(), before, "%s, from %d: tower and ledger unchanged" % [label, s.bay])
			check_eq(history.undo_count(), undo_n, "%s, from %d: history unchanged" % [label, s.bay])
		# Once the blocker is gone, the whole lobby goes.
		check(history.demolish(state, blocker.id).is_ok(), "%s: blocker removed" % label)
		check(history.demolish(state, sections[1].id).is_ok(), "%s: then the whole lobby demolishes" % label)
		check_eq(_lobby_count(), 0, "%s: every section removed" % label)


func test_several_blockers_are_all_named() -> void:
	var sections: Array[RoomInstance] = [_b("lobby", 0, 0), _b("lobby", 6, 0), _b("lobby", 12, 0)]
	var o := _b("office", 0, 1)
	var c := _b("cafe", 12, -1)
	var r := state.check_demolish(sections[1].id)
	check_eq(r.code, ActionResult.Code.SUPPORTS_ROOMS_ABOVE, "refused")
	var got := _ids(r.blockers)
	got.sort()
	check_eq(got, [o.id, c.id], "both blockers identified")
	check("Office" in r.message and "Café" in r.message, "both named: %s" % r.message)


func test_a_refund_past_the_money_limit_refuses_the_whole_lobby_before_any_change() -> void:
	var sections: Array[RoomInstance] = [_b("lobby", 0, 0), _b("lobby", 6, 0)]
	state.balance = GameRules.MAX_MONEY - rules.refund_for("lobby", 1) # one section fits, two do not
	var before := _state_json()
	var r := history.demolish(state, sections[0].id)
	check_eq(r.code, ActionResult.Code.ACCOUNT_LIMIT, "refused at the money limit")
	check_eq(_state_json(), before, "no section removed, money unchanged")
	check_eq(_lobby_count(), 2, "both sections still there")


func test_stairs_may_stand_inside_a_lobby_and_neighbours_are_never_removed_with_it() -> void:
	# L3 with U3 (owner decisions U3-A to U3-E): a lift shaft may stand inside a lobby (and then
	# blocks its demolition: see test_u3_layers); since IS1 (8211901247) stairs may too, outside its
	# entrance run, for the retrofit fee. A shaft or stairs beside a lobby is a separate group that
	# lobby demolition never touches.
	_b("lobby", 0, 0)
	_b("lobby", 6, 0)
	var inside := state.check_build("stairs", 3, 0, 2)
	check(inside.is_ok(), "stairs can be built inside the lobby (IS1): %s" % inside.message)
	check_eq(inside.money_delta, -(rules.get_type("stairs").cost_for(2) + rules.stair_retrofit_fee), "with the retrofit fee for the lobby")
	check(state.check_build("lift", 3, 0, 3).is_ok(), "a lift can (U3)")
	var lift := _b("lift", 12, 0, 4)
	var stairs := _b("stairs", 15, 0, 2)
	check(history.demolish(state, state.room_at(0, 0).id).is_ok(), "lobby demolished")
	check(state.get_room(lift.id) != null and state.get_room(stairs.id) != null, "the shaft and stairs beside it stay")
	check_eq([state.get_room(lift.id).floor_index, state.get_room(lift.id).height], [0, 4], "the shaft is unchanged")


func test_undo_of_a_lobby_demolition_is_refused_cleanly_if_the_space_was_reused() -> void:
	var a := _b("lobby", 0, 0)
	_b("lobby", 6, 0)
	check(history.demolish(state, a.id).is_ok(), "demolished")
	check(state.build("cafe", 6, 0).is_ok(), "the space is reused outside the history")
	var before := _state_json()
	var undo_n := history.undo_count()
	var r := history.undo(state)
	check(not r.is_ok(), "undo refused: %s" % r.message)
	check_eq(_state_json(), before, "no section restored, money unchanged")
	check_eq(history.undo_count(), undo_n, "the entry stays")


func test_old_v010_save_lobbies_group_and_demolish_atomically() -> void:
	rules = shipped_rules() # the save's ledger is against the shipped starting balance
	var res := SaveCodec.decode(FileAccess.get_file_as_string("res://tests/fixtures/save_schema1_v0.1.0.json"), rules)
	check(res.ok, "v0.1.0 save loads: %s" % res.error)
	if not res.ok:
		return
	state = res.state
	var left := state.room_at(0, 0)
	var right := state.room_at(6, 0)
	check_eq(_ids(state.lobby_group(left.id)), _ids(state.lobby_group(right.id)), "its two lobby sections form one lobby")
	check_eq(_bays(state.lobby_group(right.id)), [0, 6], "bays 0–11")
	var office := state.room_at(2, 1)
	for s: RoomInstance in [left, right]:
		var before := _state_json()
		var r := history.demolish(state, s.id)
		check(not r.is_ok() and _ids(r.blockers) == [office.id], "from section %d: refused, the office identified" % s.bay)
		check_eq(_state_json(), before, "from section %d: unchanged" % s.bay)
	check(history.demolish(state, office.id).is_ok(), "office removed")
	check(history.demolish(state, right.id).is_ok(), "then the whole lobby goes")
	check(state.room_at(0, 0) == null and state.room_at(6, 0) == null, "both sections removed")
	check(state.room_at(12, 0) != null, "the café beside it stays")
	check(history.undo(state).is_ok() and state.room_at(0, 0) != null and state.room_at(6, 0) != null, "one undo restores both")


# --- live simulation ------------------------------------------------------------------------------

## Entrance lobby (bays 0–11) under nothing; a lift at 12–14 over G–6; cafés at G under offices on
## floors 1–6 (bays 15–26); a second entrance lobby at 27–32. Everyone can come and go through
## either lobby, so removing the left one makes people re-route through the right one.
func _busy_tower() -> Array[RoomInstance]:
	var entrance: Array[RoomInstance] = [_b("lobby", 0, 0), _b("lobby", 6, 0)]
	_b("lift", 12, 0, 7)
	_b("cafe", 15, 0)
	_b("cafe", 21, 0)
	for f in range(1, 7):
		_b("office", 15, f)
	_b("lobby", 27, 0)
	history.clear()
	return entrance


func _snap(sim: TowerSim) -> String:
	return JSON.stringify(sim.snapshot())


func _walking_in(sim: TowerSim, x0: int, x1: int) -> Array[int]:
	var ids: Array[int] = []
	for p: Person in sim.people.values():
		if p.state == Person.State.WALKING and p.floor == 0 and p.x >= x0 and p.x < x1:
			ids.append(p.id)
	ids.sort()
	return ids


func test_demolishing_a_busy_lobby_reroutes_everyone_without_losing_or_duplicating_people() -> void:
	const AHEAD := 600
	const SAVE_TICKS := 30
	var entrance := _busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var x1 := 12 * TransportNetwork.X_UNITS_PER_BAY
	var inside: Array[int] = []
	for i in 6 * 3600:
		sim.tick()
		inside = _walking_in(sim, 0, x1)
		if inside.size() >= 2:
			break
	check(inside.size() >= 2, "people are walking through the entrance lobby (%d)" % inside.size())
	if inside.is_empty():
		return
	# A save made just before the demolition: loaded, then the same demolition, must replay identically.
	var pre_save := SaveCodec.encode(state, 1, sim)
	var ids_before: Array = sim.people.keys()
	ids_before.sort()
	var r := history.demolish(state, entrance[1].id)
	check(r.is_ok(), "busy lobby demolished: %s" % r.message)
	sim.ensure_synced()
	var ids_after: Array = sim.people.keys()
	ids_after.sort()
	check_eq(ids_after, ids_before, "nobody dropped or duplicated by the demolition")
	check_eq(sim.population(), ids_before.size(), "population unchanged")
	var restored: Variant = TowerSim.from_snapshot(state, sim.snapshot())
	check(restored is TowerSim, "the simulation passes save validation right after (%s)" % [restored if restored is String else "ok"])
	for pid: int in inside:
		var p: Person = sim.people[pid]
		check(not (p.state == Person.State.WALKING and p.floor == 0 and p.x < x1 and p.legs.is_empty()), "person %d was re-planned, not left on removed floor without a route" % pid)
	# Saves after the demolition reload and replay exactly.
	var saves: Array[String] = []
	var hashes: Array[String] = []
	for t in SAVE_TICKS + AHEAD + 1:
		if t < SAVE_TICKS:
			saves.append(SaveCodec.encode(state, 1, sim))
		hashes.append(_snap(sim).sha256_text())
		sim.tick()
	for i in saves.size():
		var res := SaveCodec.decode(saves[i], rules)
		if not res.ok:
			fail("save %d after the demolition did not load: %s" % [i, res.error])
			return
		if _snap(res.sim).sha256_text() != hashes[i]:
			fail("save %d after the demolition did not restore exactly" % i)
			return
		var copy: TowerSim = res.sim
		for t in AHEAD:
			copy.tick()
		if _snap(copy).sha256_text() != hashes[i + AHEAD]:
			fail("save %d after the demolition diverged within %d ticks" % [i, AHEAD])
			return
	# The pre-demolition save, loaded and given the same demolition, matches the original.
	var pre := SaveCodec.decode(pre_save, rules)
	check(pre.ok, "pre-demolition save loads: %s" % pre.error)
	if not pre.ok:
		return
	var pre_state: TowerState = pre.state
	var pre_sim: TowerSim = pre.sim
	check(pre_state.demolish(pre_state.room_at(6, 0).id).is_ok(), "same demolition on the reloaded game")
	pre_sim.ensure_synced()
	for t in SAVE_TICKS + AHEAD:
		pre_sim.tick()
	check_eq(_snap(pre_sim).sha256_text(), hashes[SAVE_TICKS + AHEAD], "the reloaded game replays the demolition identically")

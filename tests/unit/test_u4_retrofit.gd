## Slice U4a (docs/RETROFIT-PROPOSAL.md revision 2 and §15; Shano's approvals 8054231587 and
## 8054674565): a lift shaft may pass through any room type that opts in (lobby, café, office,
## flat), in either build order, with no room-size condition. Only stairs and other shafts block
## it. Shafts keep 3 clear bays edge to edge on every floor they share; older closer pairs are
## grandfathered (they shrink and are pruned, never grow, except by undo). A room is never left
## with no uncovered floor space, and its arrival point moves only when a shaft covers its
## centre. Saves use format 9 only while a shaft crosses a non-lobby room.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState
var history: ConstructionHistory


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = 500_000_000
	state = TowerState.new(rules)
	history = ConstructionHistory.new()


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := history.build(state, type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


func _state_json(s: TowerState = null) -> String:
	return JSON.stringify(SaveCodec.state_to_dict(s if s != null else state))


func _clean(what: String, s: TowerState = null) -> void:
	var problems := (s if s != null else state).verify_integrity()
	check(problems.is_empty(), "%s: integrity %s" % [what, problems])


func _expect_refused(r: ActionResult, code: ActionResult.Code, before: String, what: String) -> void:
	check(not r.is_ok(), "%s is refused" % what)
	check_eq(r.code, code, "%s: refusal code (%s)" % [what, r.message])
	check_eq(_state_json(), before, "%s: nothing changed" % what)


## True when x (sim units) on `floor_index` touches a shaft: inside a covered bay or on its edge.
func _covered(s: TowerState, floor_index: int, x: int) -> bool:
	var bay := x / TransportNetwork.X_UNITS_PER_BAY
	if s.shaft_at(bay, floor_index) != null:
		return true
	return x % TransportNetwork.X_UNITS_PER_BAY == 0 and s.shaft_at(bay - 1, floor_index) != null


## Ground floor of cafés (bays 0-59), offices above (bays 0-55), flats above them (bays 0-47).
func _dense(s: TowerState = null) -> void:
	var t := s if s != null else state
	for b in range(0, 60, 6):
		check(t.build("cafe", b, 0).is_ok(), "café at %d" % b)
	for b in range(0, 56, 8):
		check(t.build("office", b, 1).is_ok(), "office at %d" % b)
	for b in range(0, 48, 12):
		check(t.build("apartment", b, 2).is_ok(), "flat at %d" % b)


func _base_rooms_json(s: TowerState) -> String:
	var out: Array = []
	for r: RoomInstance in s.rooms():
		if not rules.get_type(r.type_id).is_lift():
			out.append([r.id, r.type_id, r.bay, r.floor_index, r.width, r.height])
	return JSON.stringify(out)


## Rules with a smaller gap, to make the closer layouts older versions allowed.
func _loose_rules(gap: int = 0) -> GameRules:
	var r := shipped_rules()
	r.starting_balance = 500_000_000
	r.lift_min_gap_bays = gap
	return r


# --- rules data ----------------------------------------------------------------------------------

func test_the_shipped_rules_set_a_3_bay_gap_and_which_rooms_a_shaft_may_pass() -> void:
	check_eq(rules.lift_min_gap_bays, 3, "Shano's approved spacing: 3 clear bays")
	for id: String in ["lobby", "cafe", "office", "apartment"]:
		check(rules.get_type(id).shaft_may_pass, "%s lets a shaft pass" % id)
	check(not rules.get_type("stairs").shaft_may_pass, "stairs never do (R8)")
	check(not rules.get_type("lift").shaft_may_pass, "nor another shaft")


func test_the_gap_setting_is_optional_and_bounded() -> void:
	var text := FileAccess.get_file_as_string("res://data/game_rules.json")
	var data: Dictionary = JSON.parse_string(text)
	data.erase("lift_min_gap_bays")
	var r := GameRules.new()
	r.parse_dict(data)
	check(r.errors.is_empty(), "absent: accepted %s" % [r.errors])
	check_eq(r.lift_min_gap_bays, 3, "absent means the default 3")
	for bad: Variant in [-1, 9, 2.5, "3"]:
		data["lift_min_gap_bays"] = bad
		r.parse_dict(data)
		check(not r.errors.is_empty(), "%s is refused" % [bad])
	data["lift_min_gap_bays"] = 8
	r.parse_dict(data)
	check(r.errors.is_empty() and r.lift_min_gap_bays == 8, "8 is the largest allowed")
	data.erase("lift_min_gap_bays")
	(data["rooms"] as Array)[1]["shaft_may_pass"] = "yes"
	r.parse_dict(data)
	check(not r.errors.is_empty(), "shaft_may_pass must be true or false")


# --- what a shaft may pass through ---------------------------------------------------------------

func test_a_shaft_may_pass_a_cafe_office_or_flat_at_every_offset_leaving_the_rooms_unchanged() -> void:
	for b in range(0, 46):
		before_each()
		_dense()
		var rooms_before := _base_rooms_json(state)
		var balance := state.balance
		var r := history.build(state, "lift", b, 0, 3)
		if not check(r.is_ok(), "lift at bay %d through café, office and flat: %s" % [b, r.message]):
			return
		check_eq(_base_rooms_json(state), rooms_before, "bay %d: every room record unchanged" % b)
		check_eq(state.balance, balance - rules.get_type("lift").cost_for(3), "bay %d: the shaft's own price only" % b)
		_clean("bay %d" % b)
		for room: RoomInstance in state.rooms():
			if rules.get_type(room.type_id).is_lift():
				continue
			var x := state.arrival_point(room)
			if _covered(state, room.floor_index, x):
				fail("bay %d: %s %d arrives at a covered point %d" % [b, room.type_id, room.id, x])
				return
			var lo := room.bay * TransportNetwork.X_UNITS_PER_BAY
			if x <= lo or x >= room.end_bay() * TransportNetwork.X_UNITS_PER_BAY:
				fail("bay %d: %s %d arrives outside itself" % [b, room.type_id, room.id])
				return


func test_rooms_can_be_built_over_an_existing_shaft_in_the_other_order() -> void:
	var lift := _b("lift", 14, 0, 3)
	var cafe := _b("cafe", 12, 0) # over the shaft
	for b: int in [0, 6, 18, 24]:
		_b("cafe", b, 0)
	var office := _b("office", 10, 1) # over the shaft
	_b("office", 2, 1)
	_b("office", 18, 1)
	var flat := _b("apartment", 8, 2) # over the shaft
	for r: RoomInstance in [cafe, office, flat]:
		if r != null:
			check_eq(state.shaft_at(15, r.floor_index).id, lift.id, "%s keeps the shaft in its cells" % r.type_id)
			check_eq(state.base_at(15, r.floor_index).id, r.id, "and holds its own layer")
	_clean("rooms over a shaft")
	check(history.demolish(state, flat.id).is_ok(), "a room a shaft crosses can be demolished")
	check(state.shaft_at(15, 2) != null, "the shaft stays")
	check(history.undo(state).is_ok(), "and the demolition undone")
	_clean("after undo")


func test_stairs_another_shaft_or_a_type_without_the_flag_still_block_a_shaft() -> void:
	_b("cafe", 0, 0)
	var stairs := _b("stairs", 20, 0)
	var before := _state_json()
	_expect_refused(state.build("lift", 19, 0, 3), ActionResult.Code.OVERLAP, before, "a shaft through stairs")
	check_eq(state.check_build("lift", 19, 0, 3).blockers.size(), 1, "the stairs are named")
	_b("lift", 30, 0, 3)
	before = _state_json()
	_expect_refused(state.build("lift", 31, 0, 3), ActionResult.Code.OVERLAP, before, "a shaft through a shaft")
	_expect_refused(state.build("stairs", 31, 0), ActionResult.Code.OVERLAP, before, "stairs over a shaft")
	rules.get_type("cafe").shaft_may_pass = false
	_expect_refused(state.build("lift", 1, 0, 3), ActionResult.Code.OVERLAP, before, "a type without the flag")
	_expect_refused(state.build("cafe", 29, 0), ActionResult.Code.OVERLAP, before, "nor built over one")
	check(stairs != null, "stairs built")


func test_a_new_room_with_no_uncovered_floor_left_is_refused_and_nothing_else_is() -> void:
	# Only possible over grandfathered adjacent shafts; a zero gap stands in for them here.
	rules.lift_min_gap_bays = 0
	_b("lift", 0, 0, 3)
	_b("lift", 3, 0, 3)
	var before := _state_json()
	var r := state.build("cafe", 0, 0)
	_expect_refused(r, ActionResult.Code.NO_FLOOR_SPACE, before, "a café wholly covered by two shafts")
	check(r.message.contains("bays 0–2") and r.message.contains("bays 3–5"), "the shafts are named: %s" % r.message)
	check_eq(r.blockers.size(), 2, "and outlined")
	check(state.build("cafe", 1, 0).is_ok(), "one free bay is enough for a café")
	# The other direction: a shaft that would leave an existing room no floor space.
	before_each()
	rules.lift_min_gap_bays = 0
	_b("cafe", 0, 0)
	_b("lift", 0, 0, 3)
	before = _state_json()
	_expect_refused(state.build("lift", 3, 0, 3), ActionResult.Code.NO_FLOOR_SPACE, before, "a shaft covering the café's last bays")


# --- spacing (R1 = 3 clear bays) -------------------------------------------------------------------

func test_two_clear_bays_are_refused_and_three_or_four_accepted() -> void:
	_b("lift", 10, 0, 5)
	var before := _state_json()
	var r := state.build("lift", 15, 0, 5) # bays 13-14 clear: 2
	_expect_refused(r, ActionResult.Code.LIFT_TOO_CLOSE, before, "2 clear bays")
	check(r.message.contains("bays 10–12") and r.message.contains("needs 3 clear bays, has 2"), "names the shaft and the clearance: %s" % r.message)
	check(r.message.contains("floors"), "and the floors: %s" % r.message)
	check_eq(r.blockers.size(), 1, "the near shaft is outlined")
	_expect_refused(state.build("lift", 5, 0, 5), ActionResult.Code.LIFT_TOO_CLOSE, before, "2 clear bays on the left")
	check(state.check_build("lift", 16, 0, 5).is_ok(), "3 clear bays")
	check(state.check_build("lift", 4, 0, 5).is_ok(), "3 clear bays on the left")
	check(state.check_build("lift", 17, 0, 5).is_ok(), "4 clear bays")


func test_shafts_on_floors_they_do_not_share_need_no_gap() -> void:
	_b("lift", 10, 0, 4) # G-3, bays 10-12
	for f in 4:
		_b("cafe", 12, f) # bays 12-17, crossed by the shaft at bay 12
	check(state.check_build("lift", 13, -3, 3).is_ok(), "a basement shaft beside it, sharing no floor")
	check(state.check_build("lift", 13, 4, 3).is_ok(), "a shaft above, sharing no floor")
	var before := _state_json()
	_expect_refused(state.build("lift", 13, -2, 3), ActionResult.Code.LIFT_TOO_CLOSE, before, "sharing G")


func test_extension_into_a_too_close_shared_range_is_refused_and_shortening_always_allowed() -> void:
	var a := _b("lift", 10, 0, 3) # G-2, bays 10-12
	_b("cafe", 12, 0) # bays 12-17: the basement shaft hangs from it
	var b := _b("lift", 13, -3, 3) # B3-B1, no shared floor
	var before := _state_json()
	_expect_refused(state.resize(b.id, -3, 4), ActionResult.Code.LIFT_TOO_CLOSE, before, "extending b up onto a's floors")
	_expect_refused(state.resize(a.id, -1, 4), ActionResult.Code.LIFT_TOO_CLOSE, before, "extending a down onto b's floors")
	check(state.resize(a.id, 0, 4).is_ok(), "extending a to floor 3 shares nothing")
	check(state.resize(a.id, 0, 2).is_ok(), "shortening is allowed")
	_clean("after resizing")


func test_eleven_shafts_fill_a_64_bay_floor_and_a_twelfth_is_refused() -> void:
	for i in 11:
		_b("lift", i * 6, 0, 3)
	_clean("11 shafts")
	for b in range(0, 62):
		if state.check_build("lift", b, 0, 3).is_ok():
			fail("a 12th shaft fits at bay %d" % b)
			return
	check(true, "no 12th")


func test_undo_and_redo_of_shaft_actions_respect_the_gap() -> void:
	var a := _b("lift", 10, 0, 3)
	check(history.demolish(state, a.id).is_ok(), "remove a")
	_b("lift", 20, 0, 3)
	check(history.undo(state).is_ok(), "undo the far shaft")
	check(history.undo(state).is_ok(), "undo the removal: a is back")
	check(history.redo(state).is_ok(), "redo the removal")
	check(history.redo(state).is_ok(), "redo the far shaft")
	_clean("after undo and redo")


# --- grandfathered close pairs ---------------------------------------------------------------------

## A tower from an older version: two shafts 1 bay apart (G-5 and G-3) and a café beside them,
## saved as format 7 under the old looser rules, loaded under today's rules.
func _legacy_tower() -> TowerState:
	var loose := _loose_rules(0)
	var s := TowerState.new(loose)
	check(s.build("cafe", 20, 0).is_ok(), "café")
	check(s.build("lift", 10, 0, 6).is_ok(), "shaft A, bays 10-12, G-5")
	check(s.build("lift", 14, 0, 4).is_ok(), "shaft B, bays 14-16, G-3 (1 clear bay)")
	var text := SaveCodec.encode(s, 1)
	check_eq(int((JSON.parse_string(text) as Dictionary)["schema_version"]), 7, "an older-format file")
	var res := SaveCodec.decode(text, rules)
	check(res.ok, "the old layout loads under the 3-bay rule: %s" % res.error)
	return res.state


func test_an_older_close_pair_is_grandfathered_on_load_in_canonical_form() -> void:
	state = _legacy_tower()
	if state == null:
		return
	var a := state.shaft_at(10, 0)
	var b := state.shaft_at(14, 0)
	check_eq(state.close_pairs(), [[a.id, b.id, 0, 3]], "one pair, a < b, over the floors they share")
	_clean("legacy tower")


func test_a_close_pair_never_grows_but_shrinks_and_is_pruned() -> void:
	state = _legacy_tower()
	if state == null:
		return
	var a := state.shaft_at(10, 0)
	var b := state.shaft_at(14, 0)
	var before := _state_json()
	_expect_refused(state.resize(b.id, 0, 5), ActionResult.Code.LIFT_TOO_CLOSE, before, "extending b closer on floor 4")
	check(state.resize(a.id, 0, 5).is_ok(), "shortening a to G-4 keeps the pair's floors")
	check_eq(state.close_pairs(), [[a.id, b.id, 0, 3]], "unchanged range")
	check(history.resize(state, b.id, 0, 2).is_ok(), "shorten b to G-1")
	check_eq(state.close_pairs(), [[a.id, b.id, 0, 1]], "the pair shrinks to G-1")
	before = _state_json()
	_expect_refused(state.resize(b.id, 0, 3), ActionResult.Code.LIFT_TOO_CLOSE, before, "regrowing b by construction")
	check(history.undo(state).is_ok(), "undo the shortening")
	check_eq(state.close_pairs(), [[a.id, b.id, 0, 3]], "undo restores the exact earlier range")
	check(history.redo(state).is_ok(), "redo it")
	check_eq(state.close_pairs(), [[a.id, b.id, 0, 1]], "redo shrinks it again")
	check(history.demolish(state, b.id).is_ok(), "remove b")
	check_eq(state.close_pairs(), [], "the pair is pruned")
	check(history.undo(state).is_ok(), "undo the removal")
	check_eq(state.close_pairs(), [[a.id, b.id, 0, 1]], "the pair comes back with its range")
	_clean("after the history steps")


func test_normal_construction_never_creates_a_close_pair() -> void:
	state = _legacy_tower()
	if state == null:
		return
	var before := _state_json()
	_expect_refused(state.build("lift", 17, 0, 3), ActionResult.Code.LIFT_TOO_CLOSE, before, "a new shaft right against b")
	_expect_refused(state.build("lift", 18, 0, 3), ActionResult.Code.LIFT_TOO_CLOSE, before, "a new shaft 1 bay from b")
	check(state.build("lift", 20, 0, 3).is_ok(), "3 clear bays from b, through the café")
	check_eq(state.close_pairs().size(), 1, "still only the old pair")


func test_a_close_pair_survives_save_and_load_in_every_format() -> void:
	state = _legacy_tower()
	if state == null:
		return
	var pairs := state.close_pairs()
	var plain := SaveCodec.encode(state, 1)
	check_eq(_version(plain), 7, "no crossing: still format 7")
	var res := SaveCodec.decode(plain, rules)
	check(res.ok and res.state.close_pairs() == pairs, "format 7 recomputes the same pair")
	check(state.build("lift", 20, 0, 3).is_ok(), "a shaft through the café")
	var nine := SaveCodec.encode(state, 1)
	check_eq(_version(nine), 9, "a shaft through a café: format 9")
	var doc: Dictionary = JSON.parse_string(nine)
	check_eq(int((doc["state"] as Dictionary)["lift_gap_bays"]), 3, "the gap in force is stored")
	check_eq((doc["state"] as Dictionary)["legacy_close_pairs"].size(), 1, "with the pair")
	res = SaveCodec.decode(nine, rules)
	check(res.ok, "format 9 loads: %s" % res.error)
	if res.ok:
		check_eq(res.state.close_pairs(), pairs, "the same pair")
		check_eq(_state_json(res.state), _state_json(), "the same tower")
		check_eq(res.schema_version, 9, "reported as format 9")
		_clean("format 9 loaded", res.state)


func _version(text: String) -> int:
	return int((JSON.parse_string(text) as Dictionary)["schema_version"])


func _resealed(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	change.call(doc)
	var st: Dictionary = doc["state"]
	var canonical := st.duplicate(true)
	canonical.erase("sim")
	doc["checksum"] = SaveCodec.checksum(canonical)
	return JSON.stringify(doc, "\t", true)


func test_malformed_close_pair_lists_are_refused_even_resealed() -> void:
	state = _legacy_tower()
	if state == null:
		return
	check(state.build("lift", 20, 0, 3).is_ok(), "a crossing makes it format 9")
	var a := state.shaft_at(10, 0).id
	var b := state.shaft_at(14, 0).id
	var c := state.shaft_at(20, 0).id
	var text := SaveCodec.encode(state, 1)
	var cases := {
		"missing pair": [],
		"duplicate": [[a, b, 0, 3], [a, b, 0, 3]],
		"wrong order": [[b, a, 0, 3]],
		"unknown id": [[a, 999, 0, 3]],
		"not close (unnecessary)": [[a, b, 0, 3], [b, c, 0, 2]],
		"range missing a shared floor": [[a, b, 0, 2]],
		"range off the plot": [[a, b, 0, 40]],
		"first after last": [[a, b, 3, 0]],
		"short entry": [[a, b, 0]],
		"not a list": "x",
	}
	for name: String in cases:
		var bad: Variant = cases[name]
		var forged := _resealed(text, func(doc: Dictionary) -> void: (doc["state"] as Dictionary)["legacy_close_pairs"] = bad)
		var res := SaveCodec.decode(forged, rules)
		check(not res.ok, "%s is refused" % name)
	for key: String in ["lift_gap_bays", "legacy_close_pairs"]:
		var forged := _resealed(text, func(doc: Dictionary) -> void: (doc["state"] as Dictionary).erase(key))
		check(not SaveCodec.decode(forged, rules).ok, "format 9 without %s is refused" % key)
	var gap_bad := _resealed(text, func(doc: Dictionary) -> void: (doc["state"] as Dictionary)["lift_gap_bays"] = 99)
	check(not SaveCodec.decode(gap_bad, rules).ok, "an out-of-range stored gap is refused")
	var wider := _resealed(text, func(doc: Dictionary) -> void: (doc["state"] as Dictionary)["legacy_close_pairs"] = [[a, b, 0, 5]])
	var res := SaveCodec.decode(wider, rules)
	check(res.ok, "a range wider than the shared floors is accepted: %s" % res.error)
	if res.ok:
		check_eq(res.state.close_pairs(), [[a, b, 0, 3]], "and shrunk to the shared floors")


func test_a_changed_gap_policy_migrates_a_format_9_save_instead_of_rejecting_it() -> void:
	state = _legacy_tower()
	if state == null:
		return
	var c := _b("lift", 20, 0, 3) # 3 clear bays from b: legal at gap 3
	var text := SaveCodec.encode(state, 1)
	var wider := _loose_rules(4)
	var res := SaveCodec.decode(text, wider)
	check(res.ok, "a later 4-bay policy still loads it: %s" % res.error)
	if res.ok:
		var b := res.state.shaft_at(14, 0).id
		check(res.state.close_pairs().has([b, c.id, 0, 2]), "the 3-bay pair is grandfathered by the migration: %s" % [res.state.close_pairs()])
		check(res.state.verify_integrity().is_empty(), "and the result is valid")
	var narrower := _loose_rules(0)
	res = SaveCodec.decode(text, narrower)
	check(res.ok, "a 0-bay policy loads it: %s" % res.error)
	if res.ok:
		check_eq(res.state.close_pairs(), [], "nothing is close under a 0-bay gap")


# --- formats ---------------------------------------------------------------------------------------

func test_the_writer_uses_9_only_while_a_shaft_crosses_a_non_lobby_room() -> void:
	_b("lobby", 0, 0)
	_b("cafe", 20, 0)
	var far := _b("lift", 40, 0, 3)
	check_eq(_version(SaveCodec.encode(state, 1)), 7, "no shared cell: 7")
	var in_lobby := _b("lift", 2, 0, 3)
	check_eq(_version(SaveCodec.encode(state, 1)), 8, "a shaft in a lobby: 8")
	var in_cafe := _b("lift", 22, 0, 3)
	check_eq(_version(SaveCodec.encode(state, 1)), 9, "a shaft in a café: 9")
	check(history.demolish(state, in_cafe.id).is_ok(), "remove it")
	check_eq(_version(SaveCodec.encode(state, 1)), 8, "back to 8")
	check(history.demolish(state, in_lobby.id).is_ok(), "remove the other")
	check_eq(_version(SaveCodec.encode(state, 1)), 7, "back to 7")
	check(far != null, "far shaft")


func test_an_older_declared_format_with_a_crossing_is_refused_even_resealed() -> void:
	_b("cafe", 20, 0)
	_b("lift", 22, 0, 3)
	var text := SaveCodec.encode(state, 1)
	for old: int in [8, 7]:
		var forged := _resealed(text, func(doc: Dictionary) -> void:
			doc["schema_version"] = old
			(doc["state"] as Dictionary).erase("lift_gap_bays")
			(doc["state"] as Dictionary).erase("legacy_close_pairs"))
		var res := SaveCodec.decode(forged, rules)
		check(not res.ok, "format %d with a shaft through a café is refused" % old)


# --- arrival points --------------------------------------------------------------------------------

func test_an_uncovered_room_keeps_exactly_its_centre() -> void:
	_dense()
	for r: RoomInstance in state.rooms():
		check_eq(state.arrival_point(r), TransportNetwork.bay_center_x(r.bay, r.width) if r.type_id != "lobby" else state.entrance_point(r),
				"%s %d" % [r.type_id, r.id])


func test_a_covered_centre_moves_to_the_middle_of_the_uncovered_stretch_nearest_it() -> void:
	var cafe := _b("cafe", 10, 0) # bays 10-15, centre x on the 12|13 edge
	var unit := TransportNetwork.X_UNITS_PER_BAY
	_b("lift", 11, 0, 3) # covers 11-13: stretches [10] and [14-15]
	check_eq(state.arrival_point(cafe), 15 * unit, "the 2-bay stretch on the right is nearer (middle of bays 14-15)")
	before_each()
	cafe = _b("cafe", 10, 0)
	_b("lift", 12, 0, 3) # covers 12-14: stretches [10-11] and [15]
	check_eq(state.arrival_point(cafe), 11 * unit, "the left stretch (middle of 10-11) is nearer")
	before_each()
	var office := _b("cafe", 0, 0)
	_b("cafe", 6, 0)
	office = _b("office", 0, 1) # bays 0-7, centre on the 3|4 edge
	_b("lift", 2, 0, 3) # covers 2-4 on floors G-2
	check_eq(state.arrival_point(office), int(6.5 * unit), "middle of bays 5-7")


func test_people_live_and_work_in_rooms_a_shaft_is_built_through_during_the_rush() -> void:
	var build := func(type_id: String, bay: int, floor_index: int, height: int) -> ActionResult:
		return state.build(type_id, bay, floor_index, height)
	check_eq(DemoTowers.people_tower(build), "", "demo tower builds")
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(8 * 3600 + 1800 - sim.now() if sim.now() < 8 * 3600 + 1800 else 0)
	var ids: Array = sim.people.keys()
	ids.sort()
	var rooms_before := _base_rooms_json(state)
	var spent := state.total_spent
	# Offices at bays 20-27 on floors 1-6; the existing lift is at 28-30. A shaft at 22-24 covers
	# the offices' centre (the 23|24 edge) and keeps 3 clear bays from it.
	var r := state.build("lift", 22, 0, 7)
	if not check(r.is_ok(), "a shaft up through the lobby and six offices: %s" % r.message):
		return
	sim.ensure_synced()
	var office := state.base_at(20, 3)
	check(not _covered(state, 3, state.arrival_point(office)), "the office's arrival point is uncovered")
	for i in 1800:
		sim.tick()
		if i % 60 == 0:
			var problems := sim.verify()
			if not problems.is_empty():
				fail("tick %d: %s" % [i, problems[0]])
				return
	check_eq(_base_rooms_json(state), rooms_before, "no room lost or changed")
	check_eq(state.total_spent, spent + rules.get_type("lift").cost_for(7), "exactly the shaft's price")
	check(state.ledger_balanced(), "the ledger balances")
	_clean("after the rush")
	var after: Array = sim.people.keys()
	after.sort()
	check_eq(after, ids, "nobody was lost or duplicated")
	var in_room := 0
	for p: Person in sim.people.values():
		if p.state == Person.State.IN_ROOM and state.get_room(p.room_id).type_id == "office":
			in_room += 1
	check(in_room > 0, "staff are at work in the crossed offices (%d)" % in_room)
	# Save, load and carry on: identical to carrying on directly.
	var res := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	if not check(res.ok, "the crossed tower loads: %s" % res.error):
		return
	res.sim.run(600)
	sim.run(600)
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "save, load and continue matches continuing")

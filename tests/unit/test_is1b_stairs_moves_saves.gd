## Interior stairs IS1 (docs/INTERIOR-STAIRS-PROPOSAL.md §5 items 3, 5 and 7): moving a flight
## follows the same rules and fee as building one; format 18 holds interior stairs, older formats
## refuse them, loads re-check every rule, a pre-18 copy is kept; RoomFit (core) agrees with
## RoomLayout (drawing) about whether a room keeps every place.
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


## Lobbies at bays 0-53; offices at 0-31 on floors 1 and 2; a flight at bays 32-33 joining floors
## 1 and 2 beside the offices, outside any room.
func _tower() -> RoomInstance:
	for b in range(0, 54, 6):
		_b("lobby", b, 0)
	for f in [1, 2]:
		for b in range(0, 32, 8):
			_b("office", b, f)
	return _b("stairs", 32, 1)


func test_moving_a_flight_into_rooms_costs_4000_plus_2000_per_room_and_undo_returns_it() -> void:
	var flight := _tower()
	# At bays 8-9 it passes through the offices on floors 1 and 2.
	var preview := state.check_move_stairs(flight.id, 8)
	check(preview.is_ok(), "legal: %s" % preview.message)
	check_eq(preview.money_delta, -(4000 + 2 * 2000), "move fee plus two retrofits")
	var balance := state.balance
	var r := history.move_stairs(state, flight.id, 8)
	check(r.is_ok(), "moved: %s" % r.message)
	check_eq(state.balance, balance - 8000, "charged once")
	check(state.has_stairs_crossing(), "now inside rooms")
	check(history.undo(state).is_ok(), "undo")
	check_eq(state.balance, balance, "returned in full")
	check(not state.has_stairs_crossing(), "back on open bays")
	check(history.redo(state).is_ok(), "redo")
	check_eq(state.balance, balance - 8000, "charged again")


func test_a_move_that_would_cost_a_room_places_is_refused_and_nothing_changes() -> void:
	var flight := _tower()
	_b("lift", 4, 0, 3) # bays 4-6 of the offices at bays 0-7 on floors 1 and 2
	var before := JSON.stringify(SaveCodec.state_to_dict(state))
	# At bays 1-2 it would leave those offices single bays only: no desk column fits.
	var r := state.check_move_stairs(flight.id, 1)
	check(not r.is_ok() and r.code == ActionResult.Code.ROOM_LOSES_PLACES, "refused: %s" % r.message)
	check(r.message.contains("desks"), "names what would be lost: %s" % r.message)
	check(not history.move_stairs(state, flight.id, 1).is_ok(), "and the move itself is refused")
	check_eq(JSON.stringify(SaveCodec.state_to_dict(state)), before, "nothing changed")


func test_a_tower_without_interior_stairs_saves_exactly_as_before() -> void:
	_tower()
	var text := SaveCodec.encode(state, 1)
	check(int(JSON.parse_string(text)["schema_version"]) < SaveCodec.INTERIOR_STAIRS_VERSION, "older format kept")
	check(not text.contains("stairs_may_pass"), "no new field")


func test_interior_stairs_save_as_format_18_and_load_identically() -> void:
	_tower()
	_b("stairs", 8, 1)
	var text := SaveCodec.encode(state, 1)
	check_eq(int(JSON.parse_string(text)["schema_version"]), SaveCodec.INTERIOR_STAIRS_VERSION, "format 18")
	var res := SaveCodec.decode(text, rules)
	check(res.ok, "loads: %s" % res.error)
	if res.ok:
		check(res.state.stairs_at(8, 1) != null and res.state.base_at(8, 1) != null, "flight and office share the cells")
		check_eq(SaveCodec.encode(res.state, 1), text, "byte-identical when saved again")
		check(res.state.verify_integrity().is_empty(), "integrity holds")


func test_an_older_format_file_with_interior_stairs_is_refused() -> void:
	_tower()
	_b("stairs", 8, 1)
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1))
	doc["schema_version"] = SaveCodec.INTERIOR_STAIRS_VERSION - 1
	var res := SaveCodec.decode(JSON.stringify(doc), rules)
	check(not res.ok, "a format 17 file cannot hold a flight inside a room")
	check(res.error.contains("Stairs"), "the reason names it: %s" % res.error)


func test_a_newer_build_file_is_refused_politely_by_this_build() -> void:
	_tower()
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1))
	doc["schema_version"] = SaveCodec.SCHEMA_VERSION + 1
	check(SaveCodec.decode(JSON.stringify(doc), rules).error.contains("newer version"), "refused as newer")


func _with_room(doc: Dictionary, entry: Dictionary) -> String:
	var d: Dictionary = doc.duplicate(true)
	var next_id := int(d["state"]["next_room_id"])
	var e := entry.duplicate()
	e["id"] = next_id
	(d["state"]["rooms"] as Array).append(e)
	d["state"]["next_room_id"] = next_id + 1
	d["checksum"] = SaveCodec.checksum(SaveCodec._normalize_numbers(d["state"]))
	return JSON.stringify(d)


func test_tampered_format_18_files_are_refused_even_with_a_good_checksum() -> void:
	_tower()
	_b("lift", 4, 0, 3)
	_b("stairs", 20, 1) # makes the file format 18
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1))
	check(SaveCodec.decode(JSON.stringify(doc), rules).ok, "fixture loads")
	var losing := SaveCodec.decode(_with_room(doc, {"type": "stairs", "bay": 1, "floor": 1, "height": 2}), rules)
	check(not losing.ok, "a flight that costs offices their desks is refused")
	check(losing.error.contains("desks"), "with the reason: %s" % losing.error)
	var in_shaft := SaveCodec.decode(_with_room(doc, {"type": "stairs", "bay": 5, "floor": 1, "height": 2}), rules)
	check(not in_shaft.ok, "a flight inside a lift shaft is refused: %s" % in_shaft.error)
	var on_flight := SaveCodec.decode(_with_room(doc, {"type": "stairs", "bay": 21, "floor": 1, "height": 2}), rules)
	check(not on_flight.ok, "a flight over a flight is refused: %s" % on_flight.error)


func test_the_first_format_18_save_keeps_a_pre18_copy() -> void:
	var dir := ProjectSettings.globalize_path(TestCase.scratch("is1_pre18"))
	TestCase.remove_tree(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	_tower()
	var store := SaveStore.new(rules, dir)
	check(store.save_slot(1, state).ok, "an older-format save")
	var first := FileAccess.get_file_as_bytes(store.slot_path(1))
	check(state.build("stairs", 8, 1).is_ok(), "a flight through rooms")
	check(store.save_slot(1, state).ok, "saved with it")
	check_eq(int(JSON.parse_string(FileAccess.get_file_as_string(store.slot_path(1)))["schema_version"]), 18, "now format 18")
	var copies := store.pre_upgrade_copies(1, SaveStore.PRE18_TAG)
	check_eq(copies.size(), 1, "one pre-18 copy")
	if copies.size() == 1:
		check_eq(FileAccess.get_file_as_bytes(copies[0]), first, "byte-identical to the older save")
	check(store.load_slot(1).ok, "the format 18 slot loads")
	TestCase.remove_tree(dir)


## RoomFit (core, decides refusals) and RoomLayout (drawing) must agree on whether a room keeps
## every place at the normal scale, for every placement of one or two covered spans.
func test_room_fit_agrees_with_the_drawn_layout_for_every_cover() -> void:
	check_eq(RoomFit.BAY_PX, float(WorldGrid.BAY_W), "same bay width")
	check_eq(RoomFit.MIN_SCALE, RoomLayout.MIN_SCALE, "same minimum scale")
	check_eq(RoomFit.MARGIN, RoomLayout.MARGIN, "same margin")
	var compared := 0
	for type_id: String in ["office", "cafe", "apartment"]:
		var w: int = rules.get_type(type_id).width_bays
		var spans: Array[Vector2i] = []
		for a in w:
			for n in [2, 3]:
				if a + n <= w:
					spans.append(Vector2i(a, n))
		for i in spans.size():
			for j in range(i, spans.size()):
				var covered: Array[bool] = []
				covered.resize(w)
				covered.fill(false)
				for sp: Vector2i in [spans[i], spans[j]]:
					for b in range(sp.x, sp.x + sp.y):
						covered[b] = true
				var cover: Array[Vector2] = []
				var b0 := -1
				for b in range(w + 1):
					var c := b < w and covered[b]
					if c and b0 == -1:
						b0 = b
					elif not c and b0 != -1:
						cover.append(Vector2(b0 * 32.0, b * 32.0))
						b0 = -1
				if covered.count(false) == 0:
					continue
				var layout := RoomLayout.build(type_id, Vector2(w * 32.0, 96.0), cover, 16.0)
				var kept := RoomFit.places_kept(type_id, w, covered)
				compared += 1
				if not check_eq(kept.x == kept.y, not layout.compact, "%s covered %s: keeps all (%d of %d) exactly when drawn without the compact layout" % [type_id, str(cover), kept.x, kept.y]):
					return
	check(compared > 100, "compared %d covers" % compared)


## §5 item 6: people use a flight inside rooms like any other: a day with the only way up to
## floor 2 inside the offices runs clean, people climb it, and the offices keep their workers.
func test_a_day_with_the_only_way_up_inside_the_offices_runs_clean() -> void:
	for b in range(0, 36, 6):
		_b("lobby", b, 0)
	for f in [1, 2]:
		for b in range(0, 32, 8):
			_b("office", b, f)
	_b("stairs", 32, 0) # ground floor to floor 1, inside the lobby (its entrance stays clear)
	var inner := _b("stairs", 12, 1) # floors 1-2, inside the offices at bays 8-15
	check(state.has_stairs_crossing(), "interior stairs")
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var climbed := {}
	var step := 0
	while step < sim.day_start(2) - sim.now():
		sim.run(60)
		step += 60
		for p: Person in sim.people.values():
			if p.state == Person.State.ON_STAIRS and p.current_leg() != null and p.current_leg().link_id == inner.id:
				climbed[p.id] = true
		if step % 3600 == 0:
			var problems := sim.verify()
			if not check(problems.is_empty(), "clean at +%d h: %s" % [step / 3600, str(problems)]):
				return
	check(climbed.size() >= 6, "people climbed the interior flight (%d)" % climbed.size())
	for b in range(0, 32, 8):
		check(sim._reachable(state.base_at(b, 2).id), "floor 2 office at bay %d is reachable" % b)

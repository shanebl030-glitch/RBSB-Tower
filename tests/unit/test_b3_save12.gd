## B3.3 save format 12: a lift shaft's skipped floors ("skip", ascending, only on shafts that skip
## something). Format 11 shipped in the private B3.2 beta without zones, so zoning takes the next
## format: that beta must refuse a zoned tower ("made by a newer version") instead of loading it
## with every floor served. Written from the first zone set on, for good (like formats 9-11), so a
## slot steps up once and keeps one pre-12 copy. Unzoned towers keep the older formats exactly as
## before. Older files load with every floor served; files are validated and tamper-checked. Every
## file here is made by the test; no owner save is read or written.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


func _tower() -> TowerSim:
	for b in range(0, 48, 6):
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("lift", 9, 0, 10).is_ok(), "shaft A")
	check(state.build("lift", 33, 0, 10).is_ok(), "shaft B")
	for f in range(1, 10):
		for b in range(0, 48, 8):
			check(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	return sim



## Runs to the next time `seconds` past midnight (the clock starts at 07:00 on day one).
func _run_to(sim_: TowerSim, seconds: int) -> void:
	var day := SimClock.SECONDS_PER_DAY
	sim_.run(posmod(seconds - sim_.now() % day, day))

func _a() -> RoomInstance:
	return state.shaft_at(9, 0)


func _b() -> RoomInstance:
	return state.shaft_at(33, 0)


func _zone() -> void:
	for f: int in [5, 6, 7, 8]:
		check(state.set_floor_service(_a().id, f, false).is_ok(), "A skips %d" % f)
	for f: int in [1, 2, 3, 4]:
		check(state.set_floor_service(_b().id, f, false).is_ok(), "B skips %d" % f)


func _room_entry(st: Dictionary, id: int) -> Dictionary:
	for e: Dictionary in st["rooms"]:
		if int(e["id"]) == id:
			return e
	return {}


## JSON numbers come back as floats; compare whole floors.
func _ints(a: Array) -> Array[int]:
	var out: Array[int] = []
	for v: Variant in a:
		out.append(int(v))
	return out


func _tampered(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	var st: Dictionary = doc["state"]
	change.call(st)
	doc["checksum"] = SaveCodec.checksum(st)
	return JSON.stringify(doc)


func test_an_unzoned_tower_keeps_the_older_formats() -> void:
	var sim := _tower()
	sim.run(1800)
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	check(int(doc["schema_version"]) < SaveCodec.ZONING_VERSION, "older format %d" % int(doc["schema_version"]))
	for e: Dictionary in doc["state"]["rooms"]:
		check(not e.has("skip"), "no zone key on room %s" % e["id"])


func test_a_zoned_tower_is_saved_in_format_12_and_restored_exactly() -> void:
	var sim := _tower()
	_zone()
	_run_to(sim, 8 * 3600 + 20 * 60)
	var text := SaveCodec.encode(state, 1, sim)
	var doc: Dictionary = JSON.parse_string(text)
	check_eq(int(doc["schema_version"]), SaveCodec.ZONING_VERSION, "format 12")
	check_eq(SaveCodec.ZONING_VERSION, 12, "zoning is format 12 (M1's founder day is 13)")
	check_eq(_ints(_room_entry(doc["state"], _a().id).get("skip", [])), [5, 6, 7, 8], "A's zone stored")
	check_eq(_ints(_room_entry(doc["state"], _b().id).get("skip", [])), [1, 2, 3, 4], "B's zone stored")
	var res := SaveCodec.decode(text, rules)
	check(res.ok, "loads: %s" % res.error)
	if not res.ok:
		return
	check_eq(res.state.get_room(_a().id).skip, PackedInt32Array([5, 6, 7, 8]), "A restored")
	check_eq(res.state.get_room(_b().id).skip, PackedInt32Array([1, 2, 3, 4]), "B restored")
	check(res.state.zoning_used, "zoning kept")
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "people restored exactly")
	sim.run(3600)
	res.sim.run(3600)
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "and run on identically for an hour")


func test_format_12_is_kept_once_a_zone_has_been_set() -> void:
	var sim := _tower()
	check(state.set_floor_service(_a().id, 5, false).is_ok(), "skip")
	check(state.set_floor_service(_a().id, 5, true).is_ok(), "serve again")
	var text := SaveCodec.encode(state, 1, sim)
	var doc: Dictionary = JSON.parse_string(text)
	check_eq(int(doc["schema_version"]), SaveCodec.ZONING_VERSION, "still format 12")
	check(not _room_entry(doc["state"], _a().id).has("skip"), "no zone key when nothing is skipped")
	var res := SaveCodec.decode(text, rules)
	check(res.ok, "loads: %s" % res.error)
	if res.ok:
		check(res.state.zoning_used, "zoning stays in use")
		check_eq(int(JSON.parse_string(SaveCodec.encode(res.state, 1, res.sim))["schema_version"]), SaveCodec.ZONING_VERSION,
				"and saves again as format 12")


func test_older_files_load_with_every_floor_served() -> void:
	var sim := _tower()
	sim.run(1800)
	var text := SaveCodec.encode(state, 1, sim)
	var res := SaveCodec.decode(text, rules)
	check(res.ok, "loads: %s" % res.error)
	if not res.ok:
		return
	check(not res.state.zoning_used, "no zoning")
	for r: RoomInstance in res.state.rooms():
		check_eq(r.skip.size(), 0, "room %d skips nothing" % r.id)


func test_the_11_to_12_migration_changes_nothing_stored() -> void:
	var doc := {"state": {"rooms": [{"id": 1}]}, "checksum": "x", "schema_version": 11}
	var out: Variant = SaveCodec.migrations[11].call(doc, rules)
	check(out is Dictionary, "migrates")
	if out is Dictionary:
		check_eq((out as Dictionary)["state"], doc["state"], "same state")


func test_invalid_zones_are_rejected() -> void:
	var sim := _tower()
	_zone()
	var text := SaveCodec.encode(state, 1, sim)
	var ok := SaveCodec.decode(_tampered(text, func(_st: Dictionary) -> void: pass), rules)
	check(ok.ok, "re-signing alone is accepted: %s" % ok.error)
	var a_id := _a().id
	var flight_id := -1
	var office_id := state.base_at(0, 1).id
	var cases := {
		"the bottom floor": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [0, 5],
		"the top floor": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [5, 9],
		"outside the shaft": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [5, 12],
		"out of order": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [6, 5],
		"a repeat": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [5, 5],
		"not a number": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [5, "6"],
		"a fraction": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [5.5],
		"not a list": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = 5,
		"an empty list": func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [],
		"on an office": func(st: Dictionary) -> void: _room_entry(st, office_id)["skip"] = [1],
	}
	for label: String in cases:
		var res := SaveCodec.decode(_tampered(text, cases[label]), rules)
		check(not res.ok, "rejected: %s" % label)
	check(flight_id == -1, "no stairs in this tower")


func test_a_format_11_file_cannot_hold_zones() -> void:
	var sim := _tower()
	sim.run(600)
	var text := SaveCodec.encode(state, 1, sim)
	var doc: Dictionary = JSON.parse_string(text)
	check(int(doc["schema_version"]) < 12, "an older format")
	var a_id := _a().id
	var res := SaveCodec.decode(_tampered(text, func(st: Dictionary) -> void: _room_entry(st, a_id)["skip"] = [5]), rules)
	check(not res.ok, "a zone in an older format is refused")


func test_people_queued_or_routed_through_a_skipped_landing_are_rejected() -> void:
	var sim := _tower()
	_zone()
	_run_to(sim, 8 * 3600 + 20 * 60)
	var text := SaveCodec.encode(state, 1, sim)
	# Someone queued at A on floor 6, which A skips.
	var a_id := _a().id
	var waiter := -1
	var raw_sim: Dictionary = JSON.parse_string(text)["state"]["sim"]
	# People are stored as arrays: [id, kind, room, state, floor, x, leaving, leg index, timer,
	# next tick, wait since, legs, ...] (TowerSim.snapshot).
	for e: Variant in raw_sim["people"]:
		var d: Array = e
		if int(d[3]) == Person.State.WALKING:
			waiter = int(d[0])
			break
	check(waiter != -1, "someone walking to edit")
	var x := TransportNetwork.lift_x(state.get_room(a_id))
	var res := SaveCodec.decode(_tampered(text, func(st: Dictionary) -> void:
		for e: Variant in st["sim"]["people"]:
			var d: Array = e
			if int(d[0]) == waiter:
				d[4] = 6
				d[5] = x
				d[7] = 0
				d[11] = [[int(TransportNetwork.LegKind.LIFT), 6, 0, x, a_id]]
		), rules)
	check(not res.ok, "a route boarding A at skipped floor 6 is refused")
	if not res.ok:
		check(res.error.contains("lift"), "as a lift misuse: %s" % res.error)

## B3.2 save format 11 (approved in 8139694408): "lift_rechosen", the ascending ids of people who
## re-chose their route at a lift landing and are on their way to the new one (they join the next
## queue without a second re-check). Written from the first switch at a landing on, for good (like
## formats 9 and 10), so a slot steps up once and keeps one pre-11 copy; before any switch, the
## older formats exactly as before. Older files load with nobody holding it; files are validated and
## tamper-checked. Every file here is made by the test; no owner save is read or written.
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
	for f in range(1, 6):
		for b in range(0, 48, 8):
			check(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	return sim


## Runs until somebody switches at a landing and is still on the way to the new lift.
func _until_someone_rechose(sim: TowerSim) -> Person:
	for i in 4 * 3600:
		sim.tick()
		for p: Person in sim.people.values():
			if p.lift_rechosen:
				return p
	return null


func _tampered(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	var st: Dictionary = doc["state"]
	change.call(st)
	doc["checksum"] = SaveCodec.checksum(st)
	return JSON.stringify(doc)


func test_no_one_holding_it_keeps_the_older_formats() -> void:
	var sim := _tower()
	sim.run(3600)
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	check(int(doc["schema_version"]) < SaveCodec.LIFT_CHOICE_VERSION, "older format %d" % int(doc["schema_version"]))
	check(not (doc["state"]["sim"] as Dictionary).has("lift_rechosen"), "no new key")


func test_a_switch_in_progress_is_saved_in_format_11_and_restored_exactly() -> void:
	var sim := _tower()
	var p := _until_someone_rechose(sim)
	check(p != null, "a rush at 08:00 makes someone switch shafts")
	if p == null:
		return
	var text := SaveCodec.encode(state, 1, sim)
	var doc: Dictionary = JSON.parse_string(text)
	check_eq(int(doc["schema_version"]), SaveCodec.LIFT_CHOICE_VERSION, "format 11")
	check_eq(SaveCodec.LIFT_CHOICE_VERSION, 11, "format 11 is B3.2's")
	check(((doc["state"]["sim"] as Dictionary)["lift_rechosen"] as Array).has(float(p.id)), "lists them")
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "loads: %s" % res.error)
	if res.sim == null:
		return
	res.sim.founder_visits = false # the test hook is not saved (as for the original, in _tower)
	check(res.sim.people[p.id].lift_rechosen, "still on the way to the re-chosen lift")
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "restores exactly")
	var a := []
	var b := []
	sim.transferred.connect(func(pid: int, car: int, fl: int, on: bool, t: int) -> void: a.append([pid, car, fl, on, t]))
	res.sim.transferred.connect(func(pid: int, car: int, fl: int, on: bool, t: int) -> void: b.append([pid, car, fl, on, t]))
	sim.run(2 * 3600)
	res.sim.run(2 * 3600)
	check(a.size() > 100, "lifts were busy (%d transfers)" % a.size())
	check_eq(b, a, "every transfer identical for two hours after loading")
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "and the same state")


func test_older_files_load_with_nobody_mid_switch_and_may_not_claim_one() -> void:
	var sim := _tower()
	sim.run(3600)
	var text := SaveCodec.encode(state, 1, sim)
	var older := int(JSON.parse_string(text)["schema_version"])
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "an older-format file loads: %s" % res.error)
	for q: Person in res.sim.people.values():
		check(not q.lift_rechosen, "nobody is mid-switch")
	var forged := _tampered(text, func(st: Dictionary) -> void: st["sim"]["lift_rechosen"] = [])
	check(not SaveCodec.decode(forged, rules).ok, "a format %d file may not carry the format 11 key" % older)


func test_format_10_files_upgrade_through_the_migration() -> void:
	check(SaveCodec.migrations.has(10), "10 -> 11 migration registered")
	var sim := _tower()
	sim.run(3600)
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	# Rewrite as a format 10 file (no founder or names yet, as format 10 allows).
	var st: Dictionary = doc["state"]
	st["sim"]["founder_id"] = 0
	st["sim"]["names"] = []
	if not st.has("lift_gap_bays"):
		st["lift_gap_bays"] = rules.lift_min_gap_bays
		st["legacy_close_pairs"] = []
	doc["schema_version"] = 10
	doc["checksum"] = SaveCodec.checksum(st)
	var text := JSON.stringify(doc)
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "format 10 loads: %s" % res.error)
	check_eq(res.schema_version, 10, "reported as the file's own format")
	check_eq(JSON.parse_string(text)["schema_version"], 10.0, "the input text is untouched")


func test_format_11_files_are_validated() -> void:
	var sim := _tower()
	var p := _until_someone_rechose(sim)
	check(p != null, "someone mid-switch")
	if p == null:
		return
	var text := SaveCodec.encode(state, 1, sim)
	var someone_in_a_room := -1
	for q: Person in sim.people.values():
		if q.state == Person.State.IN_ROOM:
			someone_in_a_room = q.id
			break
	check(someone_in_a_room > 0, "someone at work")
	var walking_no_lift_ahead := -1 # e.g. off the lift and walking to their office
	for q: Person in sim.people.values():
		if q.state == Person.State.WALKING and not q.lift_rechosen:
			var ahead := false
			for i in range(q.leg_index, q.legs.size()):
				ahead = ahead or q.legs[i].kind == TransportNetwork.LegKind.LIFT
			if not ahead:
				walking_no_lift_ahead = q.id
				break
	check(walking_no_lift_ahead > 0, "someone walking with no lift ahead")
	var cases := {
		"key missing": func(st: Dictionary) -> void: st["sim"].erase("lift_rechosen"),
		"not a list": func(st: Dictionary) -> void: st["sim"]["lift_rechosen"] = "all",
		"unknown person": func(st: Dictionary) -> void: st["sim"]["lift_rechosen"] = [p.id, 9999999],
		"listed twice": func(st: Dictionary) -> void: st["sim"]["lift_rechosen"] = [p.id, p.id],
		"out of order": func(st: Dictionary) -> void:
			st["sim"]["lift_rechosen"] = [someone_in_a_room, p.id] if someone_in_a_room > p.id else [p.id, someone_in_a_room]
			(st["sim"]["lift_rechosen"] as Array).reverse(),
		"someone at work": func(st: Dictionary) -> void: st["sim"]["lift_rechosen"] = [someone_in_a_room],
		"walking, with no lift ahead": func(st: Dictionary) -> void: st["sim"]["lift_rechosen"] = [walking_no_lift_ahead],
		"not a whole number": func(st: Dictionary) -> void: st["sim"]["lift_rechosen"] = [p.id + 0.5],
	}
	for what: String in cases:
		var res := SaveCodec.decode(_tampered(text, cases[what]), rules)
		check(not res.ok, "rejected: %s" % what)
	check(SaveCodec.decode(text, rules).ok, "the untouched file still loads")
	var edited: Dictionary = JSON.parse_string(text)
	edited["state"]["sim"]["lift_rechosen"] = []
	check(not SaveCodec.decode(JSON.stringify(edited), rules).ok, "an edit without re-signing fails the checksum")


## Format 11 is kept once anyone has switched: later saves with nobody mid-switch stay format 11
## (an empty list), and such a file loads and saves again as format 11. A slot therefore never
## goes back and forth between 10 and 11 with the moment of saving.
func test_format_11_sticks_once_anyone_has_switched() -> void:
	var sim := _tower()
	var p := _until_someone_rechose(sim)
	check(p != null, "someone switched")
	if p == null:
		return
	var guard := 0
	while sim.has_lift_rechoices_pending() and guard < 3600:
		sim.tick()
		guard += 1
	check(not sim.has_lift_rechoices_pending(), "a moment with nobody mid-switch")
	var text := SaveCodec.encode(state, 1, sim)
	var doc: Dictionary = JSON.parse_string(text)
	check_eq(int(doc["schema_version"]), SaveCodec.LIFT_CHOICE_VERSION, "still format 11")
	check_eq((doc["state"]["sim"] as Dictionary)["lift_rechosen"], [], "with nobody listed")
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "loads: %s" % res.error)
	if res.sim == null:
		return
	check_eq(int(JSON.parse_string(SaveCodec.encode(res.state, 1, res.sim))["schema_version"]), SaveCodec.LIFT_CHOICE_VERSION,
			"and saves again as format 11")
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "restores exactly")

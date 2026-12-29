## F1 (PR #3 decisions 8115020278 and 8133943552): exactly one persistent founder, Shano, in the
## simulation. He arrives about 09:00 and leaves about 17:00. Never in the random pool, never
## duplicated, the same identity across days and save/load, no effect on the economy.
## M1 (8169883813) replaced his café-all-day routine with a manager's day; the tests of that
## routine (a café at 10:00, rotating cafés, going home when his café goes, absent without a café)
## are replaced by test_m1_founder_day.gd, as recorded in docs/FOUNDER-MANAGER-PROPOSAL.md.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := state.build(type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


## Ground-floor lobby with a café on each side (bays 0-5 lobby, cafés at 6-11 and 12-17).
func _cafe_street(cafes: int = 1) -> Array[RoomInstance]:
	_b("lobby", 0, 0)
	var out: Array[RoomInstance] = []
	for i in cafes:
		out.append(_b("cafe", 6 + i * 6, 0))
	return out


func _founders(sim: TowerSim) -> Array[Person]:
	var out: Array[Person] = []
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.FOUNDER:
			out.append(p)
	return out


## Runs until the clock reads `hh:mm` on `day_n` (1-based), checking every game minute that there
## is never more than one founder and that the simulation stays consistent.
func _run_to(sim: TowerSim, day_n: int, hh: int, mm: int = 0) -> void:
	var target := (day_n - 1) * SimClock.SECONDS_PER_DAY + hh * 3600 + mm * 60
	while state.clock.seconds < target:
		sim.tick()
		if state.clock.seconds % 60 == 0:
			var n := _founders(sim).size()
			if n > 1:
				fail("%d founders at %d" % [n, state.clock.seconds])
				return
	var problems := sim.verify()
	check(problems.is_empty(), "consistent at day %d %02d:%02d: %s" % [day_n, hh, mm, problems])


func test_the_founder_is_named_shano_and_is_not_a_random_kind() -> void:
	check_eq(TowerSim.FOUNDER_NAME, "Shano", "the founder's permanent name")
	check_eq(int(Person.Kind.FOUNDER), 3, "appended after the existing kinds (save values unchanged)")
	var sim := TowerSim.new(state)
	check_eq(sim.founder_id, 0, "a new game has not met the founder yet")
	check(sim.founder() == null, "not in the building before his first visit")


func test_he_works_the_day_in_the_building_and_keeps_his_identity() -> void:
	_cafe_street()
	var sim := TowerSim.new(state)
	_run_to(sim, 1, 10)
	var f := sim.founder()
	check(f != null, "in the building at 10:00")
	if f == null:
		return
	check_eq(_founders(sim).size(), 1, "exactly one founder")
	check(f.id > 0 and f.id == sim.founder_id, "his id is recorded (%d)" % sim.founder_id)
	check(state.get_room(f.room_id) != null, "somewhere in the tower")
	check_eq(sim.person_name(f), "Shano", "named Shano")
	var first_id := sim.founder_id
	_run_to(sim, 1, 18)
	check(sim.founder() == null and _founders(sim).is_empty(), "gone home by 18:00 (no hidden copy)")
	check_eq(sim.founder_id, first_id, "his identity is kept while he is away")
	check(sim.founder_absence_reason() != "", "an absence reason is given")
	_run_to(sim, 2, 10)
	check(sim.founder() != null and sim.founder().id == first_id, "back the next day as the same person")


func test_he_has_no_effect_on_the_economy_or_population() -> void:
	var cafe := _cafe_street()[0]
	var sim := TowerSim.new(state)
	_run_to(sim, 1, 9, 50) # visitors only start at 10:00
	check(sim.founder() != null, "present before the visitors arrive")
	check_eq(sim.population(), 0, "not counted as population")
	check_eq(sim.book.visits.get(cafe.id, 0), 0, "nothing of his is a paying visit")


func test_a_long_run_never_has_two_founders() -> void:
	for b in [0, 9, 15]:
		_b("lobby", b, 0)
	_b("lift", 6, 0, 5)
	for f in range(1, 5):
		_b("cafe", 0, f)
		_b("office", 9, f)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	_run_to(sim, 4, 12) # _run_to fails on a second founder at any minute
	check(sim.founder() != null, "present on day 4")



## The day's report describes tenants and visitors: his own trips, lift waits and rides are not
## counted. The staff arrive 07:30-09:00 and there is no café (so no visitors): once they are all
## seated, the only traveller is him, riding up to his desk, and the figures must not move.
func test_his_travel_is_left_out_of_the_day_report() -> void:
	for b in [0, 9, 15]:
		_b("lobby", b, 0)
	_b("lift", 6, 0, 2)
	_b("office", 9, 1) # his desk, one floor up
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var rode := [false]
	var ref: WeakRef = weakref(sim) # (a lambda holding the sim it is connected to would never be freed)
	sim.transferred.connect(func(pid: int, _car: int, _fl: int, on: bool, _t: int) -> void:
		if pid == (ref.get_ref() as TowerSim).founder_id and on:
			rode[0] = true)
	var at := sim.founder_arrival_time(1)
	sim.run(at - 1 - sim.now())
	var seated := 0
	for p: Person in sim.people.values():
		if p.is_tenant() and p.state == Person.State.IN_ROOM:
			seated += 1
	check_eq(seated, 6, "all six staff are at their desks before he comes in")
	check(sim.founder() == null, "and he is not in yet")
	var b := sim.book
	var before := [b.trips, b.waits, b.wait_total, b.rides, b.ride_total, b.timed_trips, b.replans, b.abandoned,
			sim.waits_counted, sim.trips_completed]
	check(before[0] > 0, "the staff's own trips are counted (%d)" % before[0])
	_run_to(sim, 1, 9, 50)
	var f := sim.founder()
	if not check(f != null and f.state == Person.State.IN_ROOM, "he reached his desk"):
		return
	check(rode[0], "he took the lift to get there")
	check_eq([b.trips, b.waits, b.wait_total, b.rides, b.ride_total, b.timed_trips, b.replans, b.abandoned,
			sim.waits_counted, sim.trips_completed], before,
			"no trip, wait, ride, replan or abandonment of his in the day book or the running totals")


## The same busy tower run for two days with and without him: identical accounts, occupancy
## and tenant/visitor counts (he only adds himself and his lift rides).
func test_the_accounts_are_the_same_with_or_without_him() -> void:
	var reports: Array = []
	for with_him: bool in [true, false]:
		state = TowerState.new(rules) # the same tower, built afresh for each run
		for b in [0, 9, 15]:
			_b("lobby", b, 0)
		_b("lift", 6, 0, 5)
		for f in range(1, 5):
			_b("cafe", 0, f)
			_b("office", 9, f)
		var sim := TowerSim.new(state)
		sim.founder_visits = with_him
		sim.stage_full_occupancy()
		sim.run(2 * SimClock.SECONDS_PER_DAY)
		var closed: Array = []
		for r: Dictionary in sim.book.history:
			closed.append([r["income"], r["expenses"], r["let"], r["units"]])
		reports.append([closed, sim.state.balance, sim.population(), sim.units_let()])
		if not with_him:
			check(sim.founder() == null and sim.founder_id == 0, "kept away when switched off")
	check(not (reports[0][0] as Array).is_empty(), "days were closed")
	check_eq(reports[0], reports[1], "accounts, balance, population and occupancy identical")


# --- saves (format 10) -----------------------------------------------------------------------------

func _tampered(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	var st: Dictionary = doc["state"]
	change.call(st)
	doc["checksum"] = SaveCodec.checksum(st)
	return JSON.stringify(doc)


func _founder_entry(st: Dictionary) -> Array:
	for p: Array in st["sim"]["people"]:
		if int(p[1]) == int(Person.Kind.FOUNDER):
			return p
	return []


func _saved_with_founder_inside() -> Array:
	_cafe_street(2)
	var sim := TowerSim.new(state)
	_run_to(sim, 1, 11)
	return [sim, SaveCodec.encode(state, 1, sim)]


func test_a_save_with_him_inside_restores_exactly_and_carries_on() -> void:
	var made := _saved_with_founder_inside()
	var sim: TowerSim = made[0]
	var text: String = made[1]
	check_eq(int(JSON.parse_string(text)["schema_version"]), SaveCodec.CIRCUIT_VERSION, "format %d once he has had a task (M1-T; 15 only with his office, M3)" % SaveCodec.CIRCUIT_VERSION)
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "loads: %s" % res.error)
	if not res.ok or res.sim == null:
		return
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "restores exactly")
	check_eq(res.sim.founder_id, sim.founder_id, "same founder id")
	for i in 30:
		sim.run(3600)
		res.sim.run(3600)
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "identical 30 hours later")
	check(res.sim.founder() != null and res.sim.founder().id == sim.founder_id, "same founder after load and a night away")


func test_his_identity_survives_a_save_made_while_he_is_away() -> void:
	_cafe_street()
	var sim := TowerSim.new(state)
	_run_to(sim, 1, 20)
	var id := sim.founder_id
	check(id > 0 and sim.founder() == null, "met, and away for the evening")
	var res := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	check(res.ok and res.sim != null and res.sim.founder_id == id, "founder id kept while away: %s" % res.error)


func test_a_tower_he_never_visited_is_still_written_in_the_older_format() -> void:
	_b("lobby", 0, 0)
	var sim := TowerSim.new(state)
	sim.run(60)
	var v := int(JSON.parse_string(SaveCodec.encode(state, 1, sim))["schema_version"])
	check(v < SaveCodec.IDENTITY_VERSION, "no founder and no names: older format %d (readable by the previous release)" % v)


func test_saves_cannot_duplicate_or_forge_the_founder() -> void:
	var text: String = _saved_with_founder_inside()[1]
	var cases := {
		"a second founder": func(st: Dictionary) -> void:
			var copy: Array = _founder_entry(st).duplicate(true)
			copy[0] = int(st["sim"]["next_person_id"])
			st["sim"]["next_person_id"] = int(st["sim"]["next_person_id"]) + 1
			copy[3] = int(Person.State.AWAY)
			copy[14] = -1
			copy[15] = -1
			st["sim"]["people"].append(copy),
		"a founder with a different id": func(st: Dictionary) -> void:
			st["sim"]["founder_id"] = int(st["sim"]["founder_id"]) + 1 if int(st["sim"]["founder_id"]) + 1 < int(st["sim"]["next_person_id"]) else 1,
		"founder id not yet issued": func(st: Dictionary) -> void:
			st["sim"]["founder_id"] = int(st["sim"]["next_person_id"]),
		"founder id negative": func(st: Dictionary) -> void:
			st["sim"]["founder_id"] = -3,
		"founder id missing": func(st: Dictionary) -> void:
			st["sim"].erase("founder_id"),
		"founder waiting outside": func(st: Dictionary) -> void:
			var e := _founder_entry(st)
			e[3] = int(Person.State.AWAY)
			e[14] = -1
			e[15] = -1,
		"founder in a room his task doesn't name": func(st: Dictionary) -> void:
			var e := _founder_entry(st)
			for r: Dictionary in st["rooms"]:
				if int(r["id"]) != int(e[2]):
					e[2] = int(r["id"])
					break,
		"founder id given to a café visitor": func(st: Dictionary) -> void:
			_founder_entry(st)[1] = int(Person.Kind.VISITOR),
	}
	for what: String in cases:
		var res := SaveCodec.decode(_tampered(text, cases[what]), rules)
		check(not res.ok, "rejected: %s" % what)


func test_format_9_saves_upgrade_with_no_founder_yet() -> void:
	_cafe_street()
	var sim := TowerSim.new(state)
	_run_to(sim, 1, 8) # before his first visit
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	# Rewrite as a format 9 file: the format-9 state keys, no founder or names in the simulation.
	var st: Dictionary = doc["state"]
	st["sim"].erase("founder_id")
	st["sim"].erase("names")
	st["lift_gap_bays"] = rules.lift_min_gap_bays
	st["legacy_close_pairs"] = []
	doc["schema_version"] = 9
	doc["checksum"] = SaveCodec.checksum(st)
	var res := SaveCodec.decode(JSON.stringify(doc), rules)
	check(res.ok and res.sim != null, "format 9 loads: %s" % res.error)
	if res.sim == null:
		return
	check_eq(res.sim.founder_id, 0, "no founder yet")
	check(res.sim.names.is_empty(), "no names")
	res.sim.run(3 * 3600)
	check(res.sim.founder() != null, "he arrives that morning as usual")
	var bad: Dictionary = JSON.parse_string(JSON.stringify(doc))
	bad["state"]["sim"]["founder_id"] = 1
	bad["checksum"] = SaveCodec.checksum(bad["state"])
	check(not SaveCodec.decode(JSON.stringify(bad), rules).ok, "a format 9 file may not claim a founder")

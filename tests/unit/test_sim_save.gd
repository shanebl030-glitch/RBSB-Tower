## S3: saving and loading the people and lift simulation (save schema 3).
## Gate 5: a save made mid-journey restores everyone exactly and carries on identically.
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


## The lift tower of test_sim plus a second wing (bays 31-40) whose first-floor office is reached
## only by stairs, so a busy morning has people walking, waiting, riding and climbing at once.
func _busy_tower() -> RoomInstance:
	for b in [0, 9, 15, 21, 27, 33]:
		_b("lobby", b, 0)
	var lift := _b("lift", 6, 0, 7)
	for f in range(1, 7):
		_b("office", 9, f)
		_b("office", 17, f)
		_b("cafe", 0, f)
	_b("office", 31, 1) # cut off from the lift's floor 1 (bays 0-24) by the gap at 25-30
	_b("stairs", 39, 0) # bays 39-40, floors G-1
	return lift


## Runs into the morning until `want` returns true (at most four hours).
func _run_until(sim: TowerSim, want: Callable, what: String) -> bool:
	for i in 4 * 3600:
		sim.tick()
		if want.call(sim):
			return true
	fail("the morning never had %s" % what)
	return false


func _in(st: Person.State) -> Callable:
	return func(sim: TowerSim) -> bool: return sim.count_in_state(st) > 0


func _riding_and_waiting(sim: TowerSim) -> bool:
	return sim.count_in_state(Person.State.RIDING) > 0 and sim.count_in_state(Person.State.WAITING) > 0


func _snap(sim: TowerSim) -> String:
	return JSON.stringify(sim.snapshot())


## Parses a save, lets `change` edit its state dict, and re-seals it with a fresh checksum, so
## only the simulation's own validation stands between the edit and the game.
func _tampered(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	var st: Dictionary = doc["state"]
	change.call(st)
	doc["checksum"] = SaveCodec.checksum(st)
	return JSON.stringify(doc)


## A save made at the first moment `want` holds (default: people both riding and waiting).
func _saved_rush(want: Callable = _riding_and_waiting) -> String:
	state = TowerState.new(rules)
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	_run_until(sim, want, "the wanted travellers")
	return SaveCodec.encode(state, 1, sim)


func _person_entry(st: Dictionary, pred: Callable) -> Array:
	for p: Array in st["sim"]["people"]:
		if pred.call(p):
			return p
	return []


# --- round trip -------------------------------------------------------------------------------

func test_saves_throughout_the_morning_rush_restore_exactly() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	# The clock starts at 07:00 on day 1; save and load every 13 s until 10:00. Every save must
	# restore exactly, and between them they must catch people in every state.
	var covered: Dictionary[int, bool] = {}
	for i in 3 * 3600 / 13:
		sim.run(13)
		var result := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
		if not result.ok or result.sim == null:
			fail("save %d did not load: %s" % [i, result.error])
			return
		if _snap(result.sim) != _snap(sim):
			fail("save %d did not restore exactly" % i)
			return
		for p: Person in result.sim.people.values():
			covered[p.state] = true
	for st: int in Person.State.values():
		check(covered.has(st), "saves made while someone was %s" % Person.State.keys()[st])


func test_mid_journey_save_carries_on_identically() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	_run_until(sim, _riding_and_waiting, "riders and waiters")
	var result := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	check(result.ok and result.sim != null, "decodes: %s" % result.error)
	if not result.ok or result.sim == null:
		return
	var loaded := result.sim
	check(loaded.state == result.state and loaded.state != state, "the loaded simulation runs its own loaded tower")
	check(loaded.verify().is_empty(), "restored simulation is consistent")
	# The original and the loaded game run side by side through the rest of the day and the
	# evening rush, and stay identical.
	for hour in 14:
		sim.run(3600)
		loaded.run(3600)
		if _snap(sim) != _snap(loaded):
			fail("diverged within hour %d after loading" % (hour + 1))
			return
	check_eq(loaded.state.clock.seconds, state.clock.seconds, "same clock")
	check(loaded.verify().is_empty(), "still consistent after 14 hours")
	check(loaded.trips_completed > 100, "people kept travelling (%d trips)" % loaded.trips_completed)


func test_save_twice_gives_identical_files() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	_run_until(sim, _riding_and_waiting, "riders and waiters")
	var a := SaveCodec.encode(state, 1, sim)
	var loaded := SaveCodec.decode(a, rules)
	check(loaded.ok, "decodes")
	if loaded.ok:
		check_eq(SaveCodec.encode(loaded.state, 1, loaded.sim), a, "re-saving a loaded game reproduces the file")


func test_save_without_simulation_loads_with_none() -> void:
	_busy_tower()
	var result := SaveCodec.decode(SaveCodec.encode(state, 1), rules)
	check(result.ok and result.sim == null, "no sim block: the game starts the simulation afresh")


func test_saving_straight_after_building_includes_the_new_unit_and_later_its_people() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	sim.run(60)
	check(state.resize(state.room_at(6, 0).id, 0, 8).is_ok(), "extend the shaft to floor 7")
	var office := _b("office", 9, 7) # built after the last tick: the simulation has not seen it
	var result := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	check(result.ok, "decodes: %s" % result.error)
	if not result.ok:
		return
	check(not result.sim.is_let(office.id) and result.sim.move_in_time(office.id) > state.clock.seconds,
			"the new office is saved vacant with its tenant on the way")
	sim.run(sim.move_in_time(office.id) - sim.now())
	result = SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	check(result.ok, "decodes after the move-in: %s" % result.error)
	if result.ok:
		var staff := 0
		for p: Person in result.sim.people.values():
			if p.room_id == office.id:
				staff += 1
		check_eq(staff, rules.get_type("office").occupants, "the new office's staff are in the save")


func test_daily_accounts_survive_save_and_load_exactly() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(2 * SimClock.SECONDS_PER_DAY + 3 * 3600) # two closed days, and part of day 3 (10:00)
	check_eq(sim.book.history.size(), 2, "two closed days")
	check(sim.book.trips > 0, "today's trips so far")
	var text := SaveCodec.encode(state, 1, sim)
	var result := SaveCodec.decode(text, rules)
	check(result.ok, "decodes: %s" % result.error)
	if not result.ok:
		return
	check_eq(_snap(result.sim), _snap(sim), "accounts, occupancy and people restored exactly")
	sim.run(SimClock.SECONDS_PER_DAY)
	result.sim.run(SimClock.SECONDS_PER_DAY)
	check_eq(_snap(result.sim), _snap(sim), "identical a day later, including the next closing")
	check_eq(result.state.balance, state.balance, "same money")


func test_tampered_accounts_and_occupancy_are_rejected() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(SimClock.SECONDS_PER_DAY)
	var text := SaveCodec.encode(state, 1, sim)
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["tenancy"][0][1] = 0), "a let unit marked vacant while its people remain", "occupants")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["tenancy"].pop_back()), "a unit missing from the occupancy list", "occupancy")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["tenancy"][0][2] = 5), "a let unit also expecting a tenant", "expecting")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["history"][0]["income_booked"] = 999_999_999), "a report whose income does not add up", "add up")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["history"][0]["day"] = 99), "a report from the future", "order")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["history"][0]["income"]["casino"] = 5), "an unknown room type in a report", "income")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["today"] = [1, 2]), "malformed figures for today", "today")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"].erase("book")), "missing accounts", "accounts")


func test_schema_3_save_with_people_upgrades_with_every_unit_let() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(3 * 3600)
	# Rebuild the file a schema-3 build wrote: the same simulation without occupancy or accounts.
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	doc["schema_version"] = 3
	doc["state"]["sim"].erase("tenancy")
	doc["state"]["sim"].erase("book")
	doc["checksum"] = SaveCodec.checksum(doc["state"])
	var result := SaveCodec.decode(JSON.stringify(doc), rules)
	check(result.ok, "a schema-3 save with people loads: %s" % result.error)
	if not result.ok:
		return
	check_eq(result.sim.units_let(), sim.tenancy.size(), "every unit let, as schema 3 implied")
	check(result.sim.book.history.is_empty(), "no accounts yet")
	check_eq(JSON.stringify(result.sim.snapshot()["people"]), JSON.stringify(sim.snapshot()["people"]), "people unchanged")
	# A damaged schema-3 file is still refused.
	doc["state"]["balance"] = int(doc["state"]["balance"]) + 1
	check(not SaveCodec.decode(JSON.stringify(doc), rules).ok, "a damaged schema-3 save is refused")


func test_old_schema_2_save_upgrades_without_people() -> void:
	_busy_tower()
	var st := SaveCodec.state_to_dict(state)
	var text := JSON.stringify({"format": SaveCodec.FORMAT_ID, "schema_version": 2, "game_version": "0.2.0-s2",
		"saved_at_unix": 1, "state": st, "checksum": SaveCodec.checksum(st)})
	var result := SaveCodec.decode(text, rules)
	check(result.ok, "v2 save loads: %s" % result.error)
	check(result.ok and result.sim == null and result.state.room_count() == state.room_count(), "tower kept, no simulation")


func test_schema_2_save_cannot_smuggle_a_simulation() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	var st := SaveCodec.state_to_dict(state)
	st["sim"] = sim.snapshot()
	var text := JSON.stringify({"format": SaveCodec.FORMAT_ID, "schema_version": 2, "game_version": "x",
		"saved_at_unix": 1, "state": st, "checksum": SaveCodec.checksum(st)})
	check(not SaveCodec.decode(text, rules).ok, "a v2 file with a sim block is refused")


func test_save_store_keeps_the_simulation() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	_run_until(sim, _riding_and_waiting, "riders and waiters")
	var dir := TestCase.scratch("sim_save")
	TestCase.remove_tree(dir)
	var store := SaveStore.new(rules, dir)
	var w := store.save_slot(1, state, sim)
	check(w.ok, "saved: %s" % w.error)
	var l := store.load_slot(1)
	check(l.ok and l.sim != null, "loaded with its simulation: %s" % l.error)
	if l.ok and l.sim != null:
		check_eq(_snap(l.sim), _snap(sim), "identical after the disk round trip")
	TestCase.remove_tree(dir)


# --- rejection --------------------------------------------------------------------------------

func _expect_rejected(text: String, what: String, needle: String = "") -> void:
	var result := SaveCodec.decode(text, rules)
	check(not result.ok, "%s is rejected" % what)
	check(result.state == null and result.sim == null, "%s: nothing is loaded" % what)
	if needle != "" and not result.ok:
		check(result.error.contains(needle), "%s: message mentions '%s' (got: %s)" % [what, needle, result.error])


func test_edited_simulation_fails_the_checksum() -> void:
	var text := _saved_rush()
	var doc: Dictionary = JSON.parse_string(text)
	(doc["state"]["sim"]["people"][0] as Array)[5] = 7 # move someone, keep the old checksum
	_expect_rejected(JSON.stringify(doc), "an edited person", "integrity")


func test_simulation_structure_is_validated() -> void:
	var text := _saved_rush()
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void: st["sim"] = "people"), "sim as a string", "people and lifts")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void: st["sim"]["people"] = {}), "people as a dict")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void: st["sim"]["next_person_id"] = 0), "zero counter")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void: st["sim"]["next_person_id"] = 2.5), "fractional counter")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void: (st["sim"]["people"][0] as Array).append(1)), "person with 13 fields")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void: (st["sim"]["people"][0] as Array)[1] = 9), "unknown kind")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void: (st["sim"]["people"][0] as Array)[3] = -1), "unknown state")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void: (st["sim"]["people"][0] as Array)[0] = 1e9), "id beyond the counter")


func test_people_must_match_the_rooms() -> void:
	var text := _saved_rush()
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		var ps: Array = st["sim"]["people"]
		ps.append((ps[0] as Array).duplicate(true))), "a duplicated person", "twice")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		var ps: Array = st["sim"]["people"]
		for i in ps.size():
			if ps[i][1] == Person.Kind.WORKER and ps[i][3] == Person.State.AWAY:
				ps.remove_at(i)
				return), "a missing worker", "occupants")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[1] == Person.Kind.WORKER)
		p[2] = 999_999), "a worker of a room that does not exist", "does not exist")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.AWAY)
		p[9] = 0), "someone with plans in the past", "future")


func test_routes_must_be_real_and_connected() -> void:
	var climbing := _saved_rush(_in(Person.State.ON_STAIRS))
	_expect_rejected(_tampered(climbing, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.ON_STAIRS)
		p[11][p[7]][4] = 999_999), "climbing stairs that do not exist", "stairs")
	_expect_rejected(_tampered(climbing, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.ON_STAIRS)
		p[8] = 0), "on the stairs with no time left", "stairs")
	var walking := _saved_rush(_in(Person.State.WALKING))
	_expect_rejected(_tampered(walking, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.WALKING)
		p[11][p[7]][3] = 4000), "walking off the building")
	_expect_rejected(_tampered(walking, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.WALKING)
		p[11] = []), "walking with no route", "route")
	_expect_rejected(_tampered(walking, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.WALKING)
		var big: Array = []
		for i in 600:
			big.append([0, 0, 0, 10, -1])
		p[11] = big), "an enormous route", "route")
	_expect_rejected(_tampered(walking, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.WALKING)
		p[11].append([TransportNetwork.LegKind.LIFT, 5, 6, 70, (st["sim"]["cars"][0] as Array)[0]])), "a route that teleports to another floor", "broken")
	var riding := _saved_rush(_in(Person.State.RIDING))
	_expect_rejected(_tampered(riding, func(st: Dictionary) -> void:
		var p := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.RIDING)
		p[11][p[7]][2] = 40), "riding to a floor the shaft does not reach", "lift")


func test_lift_queues_must_agree_with_people() -> void:
	var text := _saved_rush()
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["cars"] = []), "no car for the shaft", "lift cars")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		(st["sim"]["cars"][0] as Array)[1] = 10_000), "a car outside its shaft")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		(st["sim"]["cars"][0] as Array)[6] = []), "riders missing from the car", "lift queues")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		(st["sim"]["cars"][0] as Array)[7] = []), "waiting people missing from the queues", "lift queues")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		var car: Array = st["sim"]["cars"][0]
		var queue: Array = car[7][0][1]
		queue.append(queue[0])), "someone queued twice")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		var car: Array = st["sim"]["cars"][0]
		var away := _person_entry(st, func(e: Array) -> bool: return e[3] == Person.State.AWAY)
		(car[6] as Array).append(away[0])), "someone outside carried in the car", "not riding")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		var car: Array = st["sim"]["cars"][0]
		car[1] = 1
		car[2] = 0
		car[3] = LiftCar.Door.OPEN), "doors open between floors", "between floors")


# --- fixes found while building save support ---------------------------------------------------

func test_people_never_share_a_route_list() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	# Two colleagues set off for the same office: their routes are equal (the route cache
	# answers the second), but each must own a separate list, because a shaft resized under
	# one of them rewrites that person's legs.
	var office := state.room_at(9, 3)
	var pair: Array[Person] = []
	for p: Person in sim.people.values():
		if p.room_id == office.id and pair.size() < 2:
			pair.append(p)
	check_eq(pair.size(), 2, "two workers of one office")
	for p: Person in pair:
		sim._depart(p, false)
	check(pair[0].legs.size() > 1 and pair[0].legs.size() == pair[1].legs.size(), "same route")
	check(not is_same(pair[0].legs, pair[1].legs), "but separate lists")
	pair[0].legs[0] = TransportNetwork.Leg.new(TransportNetwork.LegKind.WALK, 0, 0, 1)
	var fresh := sim.network.find_route(sim.network.lobby_points, [Vector2i(3, TransportNetwork.bay_center_x(9, 8))] as Array[Vector2i])
	check(fresh.legs[0].x != 1 and pair[1].legs[0].x != 1, "editing one person's route changes nobody else's")


func test_riders_put_down_early_by_a_shortened_shaft_never_count_as_arrived() -> void:
	var lift := _busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	var top_bound := func() -> int:
		var n := 0
		for p: Person in sim.people.values():
			if p.state == Person.State.RIDING and p.current_leg().to_floor == 6:
				n += 1
		return n
	var guard := 0
	while top_bound.call() == 0 and guard < 4 * 3600:
		sim.tick()
		guard += 1
	check(top_bound.call() > 0, "someone is riding to the top floor")
	check(state.resize(lift.id, 0, 6).is_ok(), "shorten the shaft to floors G-5")
	for i in 900:
		sim.tick()
	var problems := sim.verify()
	check(problems.is_empty(), "consistent: %s" % (problems[0] if not problems.is_empty() else ""))
	check(not sim.unreachable_rooms.is_empty(), "the top floor's offices are reported unreachable")

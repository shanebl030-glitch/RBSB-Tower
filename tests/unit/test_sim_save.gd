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


## P1: saving and loading on every tick of a lift stop (doors opening, people getting off and
## on, doors closing, moving off) restores exactly and then carries on identically, travel
## figures included.
func test_saves_on_every_tick_of_a_lift_stop_carry_on_identically() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var opening_with_riders := func(s: TowerSim) -> bool:
		for car: LiftCar in s.cars.values():
			if car.door != LiftCar.Door.OPENING or not car.waiting.has(car.floor_index()):
				continue
			for pid: int in car.passengers:
				if s.people[pid].current_leg().to_floor == car.floor_index():
					return true
		return false
	if not _run_until(sim, opening_with_riders, "a car opening where riders get off and people wait to get on"):
		return
	# Reference: one load made now, run without interruption; its snapshots 600..644 ticks ahead.
	var ref: TowerSim = SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules).sim
	ref.run(600)
	var expected: Array[String] = []
	for i in 45:
		expected.append(_snap(ref))
		ref.tick()
	var boarded := 0
	var alighted := 0
	for i in 45:
		var before := [sim.book.waits, sim.book.rides]
		var result := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
		if not result.ok:
			fail("tick %d: did not load: %s" % [i, result.error])
			return
		var loaded := result.sim
		if _snap(loaded) != _snap(sim):
			fail("tick %d: did not restore exactly" % i)
			return
		# Ten minutes on, the reloaded game matches the uninterrupted one exactly.
		loaded.run(600)
		if _snap(loaded) != expected[i]:
			fail("tick %d: diverged from the uninterrupted game after reloading" % i)
			return
		sim.tick()
		boarded += sim.book.waits - int(before[0])
		alighted += sim.book.rides - int(before[1])
	check(boarded > 0 and alighted > 0, "the stop saw people board (%d) and get off (%d)" % [boarded, alighted])


## P1 correction (James, 7938678641): a ride cut short because the shaft was shortened under the
## rider is not a completed ride. Only genuine rides may be recorded, also across a save and load
## made between the shortening and the forced stop; the cut-short trip counts as re-planned.
func test_a_ride_cut_short_by_shortening_the_shaft_is_not_recorded_as_a_ride() -> void:
	for reload in [false, true]:
		_check_cut_short_rides(reload)


func _check_cut_short_rides(reload: bool) -> void:
	state = TowerState.new(rules)
	var lift := _busy_tower() # lift G-6
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var car: LiftCar = sim.cars[lift.id]
	var bound_for_top := func(s: TowerSim) -> bool:
		for pid: int in car.passengers:
			if s.people[pid].current_leg().to_floor == 6:
				return true
		return false
	if not _run_until(sim, bound_for_top, "a rider bound for floor 6"):
		return
	var cut: Dictionary[int, bool] = {}
	for pid: int in car.passengers:
		if sim.people[pid].current_leg().to_floor == 6:
			cut[pid] = true
	check(state.resize(lift.id, 0, 6).is_ok(), "shorten the shaft to G-5 while riders are bound for 6")
	sim.ensure_synced()
	var label := "with a reload" if reload else "without a reload"
	if reload:
		var result := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
		check(result.ok, "%s: loads after shortening: %s" % [label, result.error])
		if not result.ok:
			return
		sim = result.sim
		state = result.state
	car = sim.cars[lift.id]
	for pid: int in cut:
		var p: Person = sim.people[pid]
		check(p.current_leg().to_floor == 5, "%s: rider %d now gets off at 5" % [label, pid])
		check_eq(p.boarded_at, -1, "%s: rider %d's interrupted ride is no longer timed" % [label, pid])
	var stamps: Dictionary[int, int] = {}
	for pid: int in car.passengers:
		stamps[pid] = sim.people[pid].boarded_at
	var genuine := 0
	var replans_before := sim.book.replans + sim.book.abandoned
	var mismatches: Array[String] = []
	var cut_left := cut.size()
	for i in 1200:
		var rides_before := sim.book.rides
		var total_before := sim.book.ride_total
		sim.tick()
		var t := sim.now()
		var want_rides := 0
		var want_total := 0
		for pid: int in stamps.keys():
			var p: Person = sim.people.get(pid)
			if p == null or p.state != Person.State.RIDING:
				if cut.has(pid):
					cut_left -= 1
				elif stamps[pid] >= 0:
					want_rides += 1
					want_total += t - stamps[pid]
				stamps.erase(pid)
		for p: Person in sim.people.values():
			if p.state == Person.State.RIDING and not stamps.has(p.id):
				stamps[p.id] = p.boarded_at
		genuine += want_rides
		if (sim.book.rides - rides_before != want_rides or sim.book.ride_total - total_before != want_total) and mismatches.size() < 3:
			mismatches.append("t=%d: %d genuine rides of %d s, recorded %d of %d s" % [t, want_rides, want_total,
				sim.book.rides - rides_before, sim.book.ride_total - total_before])
		if cut_left == 0 and i > 300:
			break
	check_eq(cut_left, 0, "%s: every cut-short rider got off" % label)
	check(genuine > 0, "%s: genuine rides happened meanwhile (%d)" % [label, genuine])
	check(mismatches.is_empty(), "%s: only genuine rides recorded: %s" % [label, mismatches])
	check(sim.book.replans + sim.book.abandoned - replans_before >= cut.size(),
			"%s: each cut-short trip counts as re-planned or abandoned, not completed" % label)
	check(sim.verify().is_empty(), "%s: consistent: %s" % [label, sim.verify()])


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
	# Schema 5 travel figures.
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["history"][0]["avg_ride"] = -1), "an unknown ride time on a measured day", "avg_ride")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["history"][0]["wait_basis"] = 0), "a measured day relabelled as legacy", "obtained")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["history"][0]["wait_basis"] = 3), "an unknown basis", "basis")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["history"][0]["max_ride"] = 0
		st["sim"]["book"]["history"][0]["avg_ride"] = 50), "an average ride above the longest", "inconsistent")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["today"][6] = 0
		st["sim"]["book"]["today"][5] = 40), "ride time with no rides", "rides")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["today"][12] = DayBook.WAIT_LEGACY), "today marked legacy", "basis")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		st["sim"]["book"]["today"][9] = int(st["sim"]["book"]["today"][0]) + 1), "more timed trips than trips", "trip")
	var home := func(p: Array) -> bool: return int(p[3]) in [Person.State.IN_ROOM, Person.State.AWAY]
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		_person_entry(st, home)[12] = 5), "a boarding time for someone not riding", "boarding")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		_person_entry(st, home)[13] = 5), "a trip start for someone at home", "route")
	_expect_rejected(_tampered(text, func(st: Dictionary) -> void:
		(st["sim"]["people"][0] as Array).resize(12)), "a schema 4 person in a schema 5 save", "person entry")


func test_schema_3_save_with_people_upgrades_with_every_unit_let() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.founder_visits = false # schema 3 builds had no founder (F1)
	sim.stage_full_occupancy()
	sim.run(3 * 3600)
	# Rebuild the file a schema-3 build wrote: the same simulation without occupancy or accounts.
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	doc["schema_version"] = 3
	doc["state"]["sim"].erase("tenancy")
	doc["state"]["sim"].erase("book")
	_strip_schema_5_person_fields(doc)
	doc["checksum"] = SaveCodec.checksum(doc["state"])
	var result := SaveCodec.decode(JSON.stringify(doc), rules)
	check(result.ok, "a schema-3 save with people loads: %s" % result.error)
	if not result.ok:
		return
	check_eq(result.sim.units_let(), sim.tenancy.size(), "every unit let, as schema 3 implied")
	check(result.sim.book.history.is_empty(), "no accounts yet")
	check_eq(result.sim.book.wait_basis, DayBook.WAIT_PARTIAL, "the upgrade day is marked partial")
	check_eq(JSON.stringify(_old_person_fields(result.sim.snapshot()["people"])),
			JSON.stringify(_old_person_fields(sim.snapshot()["people"])), "people unchanged")
	for p: Person in result.sim.people.values():
		check(p.boarded_at == -1 and p.trip_since == -1, "person %d: travel times unknown, not guessed" % p.id)
	# A damaged schema-3 file is still refused.
	doc["state"]["balance"] = int(doc["state"]["balance"]) + 1
	check(not SaveCodec.decode(JSON.stringify(doc), rules).ok, "a damaged schema-3 save is refused")


## Schema 3 and 4 people had 12 fields; schema 5 appended boarded_at and trip_since.
func _strip_schema_5_person_fields(doc: Dictionary) -> void:
	for person: Array in doc["state"]["sim"]["people"]:
		person.resize(12)
	_strip_schema_6_car_fields(doc)


## Cars as schema 5 and earlier wrote them: 8 fields, no transfer state.
## Back to the schema 5 layout: cars without the P2 transfer fields, people without the P3.1
## spot fields (schema 7).
func _strip_schema_6_car_fields(doc: Dictionary) -> void:
	for car: Array in doc["state"]["sim"]["cars"]:
		car.resize(8)
	for p: Array in doc["state"]["sim"]["people"]:
		if p.size() > 14:
			p.resize(14)


func _old_person_fields(people: Array) -> Array:
	return people.map(func(p: Array) -> Array: return p.slice(0, 12))


## Rewrites a current save document as a schema-4 build wrote it: 12-field people, five figures
## for today, and day reports without the schema 5 travel figures.
func _as_schema_4(doc: Dictionary) -> void:
	doc["schema_version"] = 4
	_strip_schema_5_person_fields(doc)
	var book: Dictionary = doc["state"]["sim"]["book"]
	book["today"] = (book["today"] as Array).slice(0, 5)
	for r: Dictionary in book["history"]:
		for k: String in DayBook.LEGACY_UNKNOWN_KEYS:
			r.erase(k)
		r.erase("wait_basis")
	doc["checksum"] = SaveCodec.checksum(doc["state"])


## P1: a schema-4 save upgrades without inventing travel times: closed days are marked legacy
## (their waits included the ride) with the new figures unknown; today's ride-inclusive waits
## are dropped and today is marked partial; riders and travellers keep going, untimed; the
## upgraded game then measures new waits correctly and saves as schema 5.
func test_schema_4_save_upgrades_marking_legacy_and_partial_travel_figures() -> void:
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.founder_visits = false # schema 4 builds had no founder (F1)
	sim.office_lunches = false # nor lunch breaks (L1, format 16): a real schema-4 file has none
	sim.stage_full_occupancy()
	sim.run(SimClock.SECONDS_PER_DAY + 2 * 3600) # one closed day, and a morning under way
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	_as_schema_4(doc)
	var result := SaveCodec.decode(JSON.stringify(doc), rules)
	check(result.ok, "a schema-4 save loads: %s" % result.error)
	if not result.ok:
		return
	var book := result.sim.book
	check_eq(book.history.size(), sim.book.history.size(), "closed days kept")
	for r: Dictionary in book.history:
		check_eq(int(r["wait_basis"]), DayBook.WAIT_LEGACY, "day %d marked legacy" % r["day"])
		for k: String in DayBook.LEGACY_UNKNOWN_KEYS:
			check_eq(int(r[k]), -1, "day %d: %s unknown" % [r["day"], k])
		var orig := sim.book.history[book.history.find(r)]
		for k: String in ["income_booked", "expenses_booked", "avg_wait", "max_wait", "trips"]:
			check_eq(int(r[k]), int(orig[k]), "day %d: %s kept as it was" % [r["day"], k])
	check_eq(book.wait_basis, DayBook.WAIT_PARTIAL, "today marked partial")
	check(book.waits == 0 and book.wait_total == 0 and book.rides == 0, "today's ride-inclusive waits dropped")
	check_eq(book.trips, sim.book.trips, "today's trip count kept")
	check_eq(result.sim.people.size(), sim.people.size(), "everyone kept")
	# Carry on: untimed riders get off without recording a ride; new boardings are measured.
	var resumed: TowerSim = result.sim
	resumed.run(4 * 3600) # through lunchtime café visits
	check(resumed.verify().is_empty(), "consistent after the upgrade: %s" % [resumed.verify()])
	check(resumed.book.waits > 0, "new waits measured after loading (%d)" % resumed.book.waits)
	check(resumed.book.rides <= resumed.book.waits, "only rides that began after loading are timed")
	var again := SaveCodec.decode(SaveCodec.encode(resumed.state, 1, resumed), rules)
	check(again.ok, "re-saves and loads as schema 5: %s" % again.error)
	if again.ok:
		check_eq(again.sim.book.wait_basis, DayBook.WAIT_PARTIAL, "still the partial upgrade day")
		check_eq(JSON.stringify(again.sim.snapshot()), JSON.stringify(resumed.snapshot()), "exact round trip")
	# The next midnight closes a partial day, then days are fully measured again.
	var closed := resumed.book.history.size()
	resumed.run(SimClock.SECONDS_PER_DAY)
	check_eq(resumed.book.history.size(), closed + 1, "one more day closed")
	check_eq(int(resumed.book.history[-1]["wait_basis"]), DayBook.WAIT_PARTIAL, "upgrade day closed as partial")
	check(int(resumed.book.history[-1]["avg_ride"]) >= 0, "with the rides measured after loading")
	resumed.run(SimClock.SECONDS_PER_DAY)
	check_eq(int(resumed.book.history[-1]["wait_basis"]), DayBook.WAIT_MEASURED, "the following day fully measured")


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


## Found by B3.2's dense-rush run: riders who got on at a floor the shortening then removes keep a
## ride that fits the shorter shaft (they count as boarded at its nearest end, or get off there if
## that is also where they were going), so every route and save stays valid on every tick.
func test_riders_who_boarded_on_a_removed_floor_keep_a_valid_ride() -> void:
	var lift := _busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var from_top := func() -> Array[Person]:
		var out: Array[Person] = []
		for p: Person in sim.people.values():
			if p.state == Person.State.RIDING and p.current_leg().floor == 6:
				out.append(p)
		return out
	var guard := 0
	while (from_top.call() as Array).is_empty() and guard < 12 * 3600:
		sim.tick()
		guard += 1
	var riders: Array[Person] = from_top.call()
	check(not riders.is_empty(), "someone got on at the top floor and is riding down")
	check(state.resize(lift.id, 0, 6).is_ok(), "shorten the shaft to floors G-5")
	for i in 900:
		sim.tick()
		var problems := sim.verify()
		if not problems.is_empty():
			fail("tick %d: %s" % [i, problems[0]])
			return
		if i % 60 == 0:
			var res := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
			if not check(res.ok, "tick %d: the save loads: %s" % [i, res.error]):
				return
	for p: Person in riders:
		check(p.state != Person.State.RIDING or sim.cars[lift.id].serves(p.current_leg().floor), "person %d rides within the shaft" % p.id)


## The two cut-short cases in one: a rider whose ride, cut to the shorter shaft, would start and
## end on the same floor gets off there and re-plans (never a ride from a floor to itself).
##   A: got on at 6 for 5, shaft shortened to G-5 (their boarding floor is gone);
##   B: got on at 4 for 6, car between 5 and 6, shaft shortened to G-4 (the car is put at 4).
func test_a_ride_cut_to_nothing_puts_the_rider_off_at_the_end() -> void:
	for spec: Array in [[6, 5, 6 * 8, 6, "A"], [4, 6, 5 * 8 + 4, 5, "B"]]:
		state = TowerState.new(rules)
		var lift := _busy_tower() # lift G-6
		var sim := TowerSim.new(state)
		sim.founder_visits = false
		var car: LiftCar = sim.cars[lift.id]
		var p := Person.new(sim.next_person_id, Person.Kind.VISITOR, state.base_at(0, 1).id)
		sim.next_person_id += 1
		p.state = Person.State.RIDING
		p.floor = spec[0]
		p.x = TransportNetwork.lift_x(lift)
		p.legs.assign([TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, spec[0], spec[1], p.x, lift.id)])
		sim.people[p.id] = p
		car.pos = spec[2]
		car.dir = signi(spec[1] - spec[0])
		car.passengers.append(p.id)
		car.slots[0] = p.id
		car.rebuild_cache(sim.people)
		var before := sim.verify()
		check(before.is_empty(), "%s: a valid ride to start with: %s" % [spec[4], before])
		check(state.resize(lift.id, 0, spec[3]).is_ok(), "%s: shorten to G-%d" % [spec[4], spec[3] - 1])
		sim.ensure_synced()
		check(not car.passengers.has(p.id), "%s: off the car" % spec[4])
		check(p.state != Person.State.RIDING, "%s: not riding" % spec[4])
		check_eq(p.boarded_at, -1, "%s: not a completed ride" % spec[4])
		for i in 600:
			sim.tick()
			var problems := sim.verify()
			if not problems.is_empty():
				fail("%s, tick %d: %s" % [spec[4], i, problems[0]])
				break
		var res := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
		check(res.ok, "%s: the save loads: %s" % [spec[4], res.error])


# --- P2: transfer state (schema 6) -------------------------------------------------------------

## True when some car is mid-transfer at a stop with more of its batch still to come.
func _mid_transfer(s: TowerSim) -> bool:
	for car: LiftCar in s.cars.values():
		if car.step > 0 and car.batch.size() >= 2 and car.passengers.size() >= 2:
			return true
	return false


## P2-DESIGN 4.8: save and load on every tick of a whole stop where riders get off and people get
## on, from the doors opening until they have closed again. Every reload restores exactly, and ten
## minutes later matches the ORIGINAL game, which ran on uninterrupted (review 7980106966: not a
## second decode of the same save).
func test_saves_on_every_tick_of_a_whole_p2_stop_carry_on_identically() -> void:
	const AHEAD := 600
	_busy_tower()
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var busy_stop := func(s: TowerSim) -> bool:
		for car: LiftCar in s.cars.values():
			if car.door != LiftCar.Door.OPENING or car.timer != 1:
				continue
			var off := 0
			for pid: int in car.passengers:
				if s.people[pid].current_leg().to_floor == car.floor_index():
					off += 1
			if off >= 2 and car.waiting.get(car.floor_index(), []).size() >= 2:
				return true
		return false
	if not _run_until(sim, busy_stop, "a car about to open with 2+ getting off and 2+ waiting"):
		return
	var car: LiftCar = null
	for c: LiftCar in sim.cars.values():
		if c.door == LiftCar.Door.OPENING:
			car = c
	# The original runs straight through: a save and a snapshot hash every tick of the stop, then
	# hashes on for AHEAD more ticks.
	var saves: Array[String] = []
	var hashes: Array[String] = []
	var saw_step := false
	var on := 0
	var off := 0
	var stop_ticks := -1
	var t := 0
	while true:
		if stop_ticks < 0:
			saves.append(SaveCodec.encode(state, 1, sim))
			saw_step = saw_step or car.step > 0
		hashes.append(_snap(sim).sha256_text())
		if stop_ticks >= 0 and t >= stop_ticks + AHEAD:
			break
		var before := [sim.book.waits, sim.book.rides]
		sim.tick()
		t += 1
		if stop_ticks < 0:
			on += sim.book.waits - int(before[0])
			off += sim.book.rides - int(before[1])
			if car.door == LiftCar.Door.CLOSED or t >= 400:
				stop_ticks = t
	for i in saves.size():
		var result := SaveCodec.decode(saves[i], rules)
		if not result.ok:
			fail("tick %d: did not load: %s" % [i, result.error])
			return
		if _snap(result.sim).sha256_text() != hashes[i]:
			fail("tick %d: did not restore exactly" % i)
			return
		result.sim.run(AHEAD)
		if _snap(result.sim).sha256_text() != hashes[i + AHEAD]:
			fail("tick %d: the reload diverged from the uninterrupted original %d ticks on" % [i, AHEAD])
			return
	check(saw_step, "saves were made mid-transfer")
	check(on >= 2 and off >= 2, "the stop saw boardings (%d) and exits (%d)" % [on, off])
	check(stop_ticks < 400, "covered the whole stop until the doors closed (%d ticks, %d saves)" % [stop_ticks, saves.size()])


func test_tampered_transfer_state_is_rejected() -> void:
	var text := _saved_rush(_mid_transfer)
	var with_car := func(change: Callable) -> Callable:
		return func(st: Dictionary) -> void:
			for c: Array in st["sim"]["cars"]:
				if int(c[8]) > 0 and (c[11] as Array).size() >= 2:
					change.call(c)
					return
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[8] = LiftCar.TRANSFER_TICKS + 1)),
		"a transfer step beyond the transfer time", "transfer")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[9] = 0)),
		"a transfer step with nobody crossing", "crossing")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[10] = 0)),
		"open doors without a stop direction", "stop direction")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[10] = -int(c[10]))),
		"a stop direction against the car's direction", "stop direction")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: (c[11] as Array).append(c[11][0]))),
		"a duplicated batch entry", "batch")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: (c[11] as Array).append(c[9]))),
		"the crossing person queued again in the batch", "batch")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: (c[11] as Array).append(999_999))),
		"a stranger in the batch", "batch")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: (c[11] as Array).reverse())),
		"a batch out of order (boarders before exits, or queue order broken)")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: (c[12] as Array).pop_back())),
		"too few slots", "transfer state")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void:
		var slots: Array = c[12]
		var i := slots.find(c[6][0])
		slots[i] = 0)), "a passenger without a slot", "slot")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void:
		var slots: Array = c[12]
		slots[slots.find(0)] = c[6][0])), "a passenger in two slots", "slot")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void:
		var slots: Array = c[12]
		slots[slots.find(0)] = 999_999)), "a stranger in a slot", "slot")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void:
		c[3] = LiftCar.Door.CLOSING
		c[4] = 1)), "someone crossing closing doors")


## Review 7980106966, finding 1: the crossing person must be someone who can be crossing: a
## rider of this car who just got on, or a person who just got off here (on this floor, not in a
## car or a queue). A never-created id, a person in their room or on another floor, or a passenger
## of the car posing as someone who got off are all rejected; so is an out-of-range marker.
func test_tampered_crossing_identity_is_rejected() -> void:
	var text := _saved_rush(_mid_transfer)
	var doc: Dictionary = JSON.parse_string(text)
	var next_id := int(doc["state"]["sim"]["next_person_id"])
	var in_room := -1
	for pe: Array in doc["state"]["sim"]["people"]:
		if int(pe[3]) == Person.State.IN_ROOM:
			in_room = int(pe[0])
			break
	check(in_room > 0, "the save has someone in their room")
	var with_car := func(change: Callable) -> Callable:
		return func(st: Dictionary) -> void:
			for c: Array in st["sim"]["cars"]:
				if int(c[8]) > 0 and (c[11] as Array).size() >= 2:
					change.call(c)
					return
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[9] = next_id + 99)),
		"a crossing person who was never created", "crossing")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[9] = next_id)),
		"a crossing person with the next unissued id", "crossing")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[9] = in_room)),
		"a crossing person who is in their room", "crossing")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[9] = -2)),
		"a crossing marker out of range", "transfer state")


## True when a car above ground is mid-transfer with someone getting ON (so every slot stays valid
## when `crossing` is changed, as in the reviewer's fixture), and someone else on that floor is in
## their room and someone else there is walking.
func _transfer_with_bystanders(s: TowerSim) -> bool:
	for car: LiftCar in s.cars.values():
		if car.step <= 0 or car.floor_index() < 1 or not car.passengers.has(car.crossing):
			continue
		var f := car.floor_index()
		var in_room := false
		var walking := false
		for p: Person in s.people.values():
			if p.floor != f or p.id == car.crossing:
				continue
			in_room = in_room or p.state == Person.State.IN_ROOM
			walking = walking or p.state == Person.State.WALKING
		if in_room and walking:
			return true
	return false


## Review 7983061483: an unrelated person on the SAME floor as the car (in their room, or walking
## by) is not someone who just got off: whoever got off still holds their car slot until their
## transfer ends, so a crossing person with no slot in this car is rejected.
func test_crossing_by_an_unrelated_person_on_the_same_floor_is_rejected() -> void:
	# Boardings above ground come when people go home, so run into the evening (not _saved_rush).
	state = TowerState.new(rules)
	_busy_tower()
	var live := TowerSim.new(state)
	live.stage_full_occupancy()
	var found := false
	for i in 18 * 3600:
		live.tick()
		if _transfer_with_bystanders(live):
			found = true
			break
	if not check(found, "a boarding above ground with same-floor bystanders came up"):
		return
	var text := SaveCodec.encode(state, 1, live)
	var loaded := SaveCodec.decode(text, rules)
	if not check(loaded.ok, "the fixture loads: %s" % loaded.error):
		return
	var sim := loaded.sim
	var picks := {}
	for car: LiftCar in sim.cars.values():
		if car.step <= 0 or car.floor_index() < 1 or not car.passengers.has(car.crossing):
			continue
		for p: Person in sim.people.values():
			if p.floor != car.floor_index() or p.id == car.crossing:
				continue
			var queued := false
			for q: Array in car.waiting.values():
				queued = queued or q.has(p.id)
			if queued:
				continue
			if p.state == Person.State.IN_ROOM and not picks.has("in_room"):
				picks["in_room"] = [car.lift_id, p.id]
			if p.state == Person.State.WALKING and not picks.has("walking"):
				picks["walking"] = [car.lift_id, p.id]
		if picks.size() == 2:
			break
	check(picks.size() == 2, "found same-floor bystanders in their room and walking: %s" % [picks])
	for what: String in picks:
		var lift_id: int = picks[what][0]
		var pid: int = picks[what][1]
		_expect_rejected(_tampered(text, func(s2: Dictionary) -> void:
			for c: Array in s2["sim"]["cars"]:
				if int(c[0]) == lift_id:
					c[9] = pid),
			"a crossing person %s on the same floor (person %d, car %d)" % [what, pid, lift_id], "crossing")


## True when some car is mid-transfer with an exit still due and a boarder after it in the batch.
func _exit_still_due(s: TowerSim) -> bool:
	for car: LiftCar in s.cars.values():
		if car.step <= 0 or car.batch.is_empty():
			continue
		var exits := 0
		var boarders := 0
		for pid: int in car.batch:
			if car.passengers.has(pid):
				exits += 1
			else:
				boarders += 1
		if exits >= 1 and boarders >= 1:
			return true
	return false


## Review 7980106966, finding 2: while the doors are open, every rider due out on this floor is in
## the committed batch, ahead of any boarder. A save that drops a due exit (all of the batch, or
## just the exits) is rejected instead of letting someone board ahead of them.
func test_a_save_that_drops_a_due_exit_is_rejected() -> void:
	var text := _saved_rush(_exit_still_due)
	var with_car := func(change: Callable) -> Callable:
		return func(st: Dictionary) -> void:
			for c: Array in st["sim"]["cars"]:
				if int(c[8]) > 0 and not (c[11] as Array).is_empty():
					change.call(c)
					return
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void: c[11] = [])),
		"an emptied batch with a rider still due out", "due")
	_expect_rejected(_tampered(text, with_car.call(func(c: Array) -> void:
		var kept: Array = []
		for pid: Variant in c[11]:
			if not (c[6] as Array).has(pid):
				kept.append(pid)
		c[11] = kept)), "a batch with its exits removed (boarders only)", "due")


## P2-DESIGN 7.3: a schema-5 car in each door state upgrades to schema 6 (no one mid-transfer,
## slots in passenger order, an open car in its dwell), passes verify(), and runs on with
## everybody delivered.
func test_schema_5_cars_upgrade_in_every_door_state() -> void:
	var seen: Dictionary[int, bool] = {}
	for door: int in LiftCar.Door.values():
		var in_state := func(s: TowerSim) -> bool:
			for car: LiftCar in s.cars.values():
				if int(car.door) == door and (not car.passengers.is_empty() or door == LiftCar.Door.CLOSED):
					return true
			return false
		var doc: Dictionary = JSON.parse_string(_saved_rush(in_state))
		doc["schema_version"] = 5
		_strip_schema_6_car_fields(doc)
		doc["checksum"] = SaveCodec.checksum(doc["state"])
		var result := SaveCodec.decode(JSON.stringify(doc), rules)
		var name: String = LiftCar.Door.keys()[door]
		check(result.ok, "%s: a schema-5 save loads: %s" % [name, result.error])
		if not result.ok:
			continue
		var sim := result.sim
		for c: LiftCar in sim.cars.values():
			if int(c.door) == door:
				seen[door] = true
				check(c.step == 0 and c.crossing == 0 and c.batch.is_empty(), "%s: nobody mid-transfer" % name)
				check_eq(c.slots.slice(0, c.passengers.size()), c.passengers, "%s: slots in passenger order" % name)
				check((c.stop_dir != 0) == (c.door == LiftCar.Door.OPEN), "%s: stop direction only with open doors" % name)
				check(c.timer <= maxi(LiftCar.DWELL_TICKS, LiftCar.DOOR_TICKS), "%s: timer within the dwell" % name)
		check(sim.verify().is_empty(), "%s: consistent after upgrading: %s" % [name, sim.verify()])
		for i in 1800:
			sim.tick()
		check(sim.verify().is_empty(), "%s: consistent half an hour on: %s" % [name, sim.verify()])
		check_eq(SaveCodec.decode(SaveCodec.encode(result.state, 1, sim), rules).ok, true, "%s: saves again as schema 6" % name)
	check_eq(seen.size(), LiftCar.Door.size(), "a car was upgraded in every door state")

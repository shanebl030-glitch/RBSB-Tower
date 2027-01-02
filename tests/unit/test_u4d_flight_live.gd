## Slice U4d with the people simulation running (RETROFIT-PROPOSAL §15 item 2): a flight moves
## only when it is clear. Anyone on it, or crossing its bays, makes the move (and its undo or redo)
## refuse with the count and "try again when the flight is clear"; paused, nobody moves, so it
## stays refused; nothing is deferred. Once moved, people heading for the old place re-plan,
## nobody is lost or stranded, every tick verifies, and the same actions give the same tower.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState
var history: ConstructionHistory
var sim: TowerSim


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = 50_000_000
	state = TowerState.new(rules)
	history = ConstructionHistory.new()


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := history.build(state, type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


## The U4d unit-test tower (lobbies 0-41, lift G-1 at 9, offices 4-35 on floors 1-2, the flight
## at bays 36-37 the only way up to floor 2), staffed and run to the morning rush.
func _tower(start: int) -> RoomInstance:
	for b in range(0, 42, 6):
		_b("lobby", b, 0)
	for f in [1, 2]:
		for b in range(4, 36, 8):
			_b("office", b, f)
	_b("lift", 9, 0, 2)
	var flight := _b("stairs", 36, 1)
	history.clear()
	sim = TowerSim.new(state)
	sim.stage_full_occupancy()
	history.flight_guard = sim.people_on_flight
	sim.run(start - sim.now())
	return flight


## Runs until the flight is busy (true) or clear (false), verifying every tick. Returns the ticks run.
func _until(flight_id: int, busy: bool, limit: int) -> int:
	for i in limit:
		if (sim.people_on_flight(flight_id) > 0) == busy:
			return i
		sim.tick()
		var problems := sim.verify()
		if not problems.is_empty():
			check(false, "verify while waiting: %s" % problems)
			return -1
	check(false, "the flight never became %s within %d ticks" % ["busy" if busy else "clear", limit])
	return -1


func _let_units() -> Array[int]:
	var out: Array[int] = []
	for rid: int in sim.tenancy:
		if sim.tenancy[rid].let:
			out.append(rid)
	out.sort()
	return out


func test_people_on_the_flight_are_counted() -> void:
	var flight := _tower(sim_morning())
	check(_until(flight.id, true, 4 * 3600) >= 0, "someone uses the flight in the morning")
	var n := sim.people_on_flight(flight.id)
	var counted := 0
	for p: Person in sim.people.values():
		var on_it := p.state == Person.State.ON_STAIRS and p.current_leg().link_id == flight.id
		var bay := p.x / TransportNetwork.X_UNITS_PER_BAY
		var crossing := p.state in [Person.State.WALKING, Person.State.WAITING] and flight.spans_floor(p.floor) \
				and bay >= flight.bay and bay < flight.end_bay()
		if on_it or crossing:
			counted += 1
	check(n > 0, "counted")
	check_eq(n, counted, "on the flight or crossing its bays")
	check_eq(sim.people_on_flight(9999), 0, "an unknown flight has nobody on it")


func test_a_busy_flight_refuses_the_move_until_it_is_clear() -> void:
	var flight := _tower(sim_morning())
	check(_until(flight.id, true, 4 * 3600) >= 0, "the flight is in use")
	var before := JSON.stringify(SaveCodec.state_to_dict(state))
	var n := sim.people_on_flight(flight.id)
	var r := history.move_stairs(state, flight.id, 2)
	check_eq(r.code, ActionResult.Code.FLIGHT_BUSY, "refused while in use: %s" % r.message)
	check(r.message.contains(str(n)) and r.message.contains("try again when the flight is clear"), "count and advice: %s" % r.message)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(state)), before, "nothing changed, nothing charged")
	# Paused: nobody moves, so asking again is refused again (no deferred move).
	check_eq(history.move_stairs(state, flight.id, 2).code, ActionResult.Code.FLIGHT_BUSY, "still refused while paused")
	check_eq(history.undo_count(), 0, "nothing recorded")
	check(_until(flight.id, false, 3600) >= 0, "the flight clears")
	var ok := history.move_stairs(state, flight.id, 2)
	check(ok.is_ok(), "moved once clear: %s" % ok.message)


func test_moving_mid_rush_keeps_everyone_and_every_tick_valid() -> void:
	var flight := _tower(sim_morning())
	check(_until(flight.id, true, 4 * 3600) >= 0, "the flight is in use")
	check(_until(flight.id, false, 3600) >= 0, "then clear")
	var let_before := _let_units()
	var people_before := sim.people.size()
	var abandoned := sim.book.abandoned
	var balance := state.balance
	check(history.move_stairs(state, flight.id, 2).is_ok(), "moved mid-rush")
	check_eq(state.balance, balance - 4000, "$4,000 once")
	sim.ensure_synced()
	var problems := sim.verify()
	check(problems.is_empty(), "valid straight after the move: %s" % problems)
	var used := 0
	for i in 2400:
		sim.tick()
		if sim.people_on_flight(flight.id) > 0:
			used += 1
		var p := sim.verify()
		if not p.is_empty():
			check(false, "tick %d after the move: %s" % [i, p])
			break
	check(used > 0, "people use the flight in its new place")
	check_eq(_let_units(), let_before, "every unit still let")
	check_eq(sim.people.size(), people_before, "nobody lost or added")
	check_eq(sim.book.abandoned, abandoned, "no trip abandoned: everyone re-planned to the new place")
	check(sim.unreachable_rooms.is_empty(), "no room unreachable")
	# Undo is guarded the same way, and exact.
	check(_until(flight.id, false, 3600) >= 0, "clear again")
	var u := history.undo(state)
	check(u.is_ok(), "undo: %s" % u.message)
	check_eq(state.balance, balance, "fee returned")
	check_eq(state.get_room(flight.id).bay, 36, "back in its old place")
	for i in 600:
		sim.tick()
		var p := sim.verify()
		if not p.is_empty():
			check(false, "tick %d after undo: %s" % [i, p])
			break


func test_undo_and_redo_are_refused_while_the_flight_is_in_use() -> void:
	var flight := _tower(sim_morning())
	check(_until(flight.id, true, 4 * 3600) >= 0, "in use")
	check(_until(flight.id, false, 3600) >= 0, "clear")
	check(history.move_stairs(state, flight.id, 2).is_ok(), "moved")
	check(_until(flight.id, true, 4 * 3600) >= 0, "in use in its new place")
	var before := JSON.stringify(SaveCodec.state_to_dict(state))
	check_eq(history.undo(state).code, ActionResult.Code.FLIGHT_BUSY, "undo refused while in use")
	check_eq(JSON.stringify(SaveCodec.state_to_dict(state)), before, "nothing changed")
	check_eq(history.undo_count(), 1, "the entry stays")
	check(_until(flight.id, false, 3600) >= 0, "clear")
	check(history.undo(state).is_ok(), "undo once clear")
	check(_until(flight.id, true, 4 * 3600) >= 0, "in use in its old place")
	check_eq(history.redo(state).code, ActionResult.Code.FLIGHT_BUSY, "redo refused while in use")


## The same move at the same tick gives the same tower; saving after the move and carrying on
## matches carrying on directly.
func test_a_move_is_deterministic_and_survives_save_and_load() -> void:
	var runs: Array[String] = []
	var move_tick := -1
	for attempt in 2:
		before_each()
		var flight := _tower(sim_morning())
		if move_tick < 0:
			_until(flight.id, true, 4 * 3600)
			_until(flight.id, false, 3600)
			move_tick = sim.now()
		else:
			sim.run(move_tick - sim.now())
		check(history.move_stairs(state, flight.id, 2).is_ok(), "moved (run %d)" % attempt)
		sim.ensure_synced() # as the game does straight after every construction action
		sim.run(3600)
		runs.append(SaveCodec.encode(state, 1, sim))
	check_eq(runs[0].sha256_text(), runs[1].sha256_text(), "same actions, same tower")
	# Save straight after the move, load, carry on: same as carrying on directly.
	before_each()
	var flight2 := _tower(sim_morning())
	sim.run(move_tick - sim.now())
	check(history.move_stairs(state, flight2.id, 2).is_ok(), "moved")
	sim.ensure_synced() # as the game does straight after every construction action
	var text := SaveCodec.encode(state, 1, sim)
	var loaded := SaveCodec.decode(text, rules)
	check(loaded.ok, "loads: %s" % loaded.error)
	loaded.sim.run(3600)
	check_eq(SaveCodec.encode(loaded.state, 1, loaded.sim).sha256_text(), runs[0].sha256_text(), "save, load and carry on matches")


## Found while testing U4d: someone riding the lift when the flight moves still planned to walk
## to its old place after getting off. A save made then was refused on load ("route walks where
## there is no floor"), and the walk would have crossed a cell that no longer exists. Riders whose
## remaining route no longer fits the tower now re-plan when they get off, and verify() checks
## every route the way loading does.
func test_a_rider_heading_for_the_moved_flight_replans_and_the_save_loads() -> void:
	var flight := _tower(sim_morning())
	var found := -1
	for i in 4 * 3600:
		if sim.people_on_flight(flight.id) == 0:
			for p: Person in sim.people.values():
				if p.state != Person.State.RIDING:
					continue
				for k in range(p.leg_index + 1, p.legs.size()):
					if p.legs[k].kind == TransportNetwork.LegKind.STAIRS and p.legs[k].link_id == flight.id:
						found = p.id
		if found >= 0:
			break
		sim.tick()
	check(found >= 0, "someone rides up planning to take the flight")
	check(history.move_stairs(state, flight.id, 2).is_ok(), "moved while they ride")
	sim.ensure_synced()
	var problems := sim.verify()
	check(problems.is_empty(), "every route fits the tower after the move: %s" % problems)
	var loaded := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	check(loaded.ok, "a save made now loads: %s" % loaded.error)
	var abandoned := sim.book.abandoned
	for i in 1200:
		sim.tick()
		var p := sim.verify()
		if not p.is_empty():
			check(false, "tick %d: %s" % [i, p])
			break
	check_eq(sim.book.abandoned, abandoned, "the rider re-planned to the new place; nobody gave up")
	var rider: Person = sim.people[found]
	check(rider != null, "still here")


func sim_morning() -> int:
	return TowerSim.new(TowerState.new(rules)).day_start(1) + 7 * 3600 + 30 * 60


## Finds someone riding the lift whose remaining route takes the given flight (-1 if nobody does
## within 4 hours), at a moment when nobody is on or crossing it.
func _rider_planning(flight_id: int) -> int:
	for i in 4 * 3600:
		if sim.people_on_flight(flight_id) == 0:
			for p: Person in sim.people.values():
				if p.state != Person.State.RIDING:
					continue
				for k in range(p.leg_index + 1, p.legs.size()):
					if p.legs[k].kind == TransportNetwork.LegKind.STAIRS and p.legs[k].link_id == flight_id:
						return p.id
		sim.tick()
	return -1


## The same stale route, from DEMOLISHING the flight rather than moving it (James 8061732211 asked
## for this directly; U4d had only inferred it). With a second flight to use, the rider re-plans
## to it when they get off: every route fits, a save made then loads, nobody gives up.
func test_a_rider_heading_for_a_demolished_flight_replans_and_the_save_loads() -> void:
	for b in range(0, 42, 6):
		_b("lobby", b, 0)
	for f in [1, 2]:
		for b in range(4, 36, 8):
			_b("office", b, f)
	_b("lift", 9, 0, 2)
	var flight := _b("stairs", 36, 1)
	var other := _b("stairs", 2, 1)
	history.clear()
	sim = TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(sim_morning() - sim.now())
	var found := _rider_planning(flight.id)
	check(found >= 0, "someone rides up planning to take the flight at bay 36")
	if found < 0:
		return
	check(history.demolish(state, flight.id).is_ok(), "demolished while they ride")
	sim.ensure_synced()
	var problems := sim.verify()
	check(problems.is_empty(), "every route fits the tower after the demolition: %s" % problems)
	var loaded := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	check(loaded.ok, "a save made now loads: %s" % loaded.error)
	var abandoned := sim.book.abandoned
	var used_other := false
	for i in 1800:
		sim.tick()
		var p := sim.verify()
		if not p.is_empty():
			check(false, "tick %d: %s" % [i, p])
			break
		var rider: Person = sim.people.get(found)
		if rider != null and rider.state == Person.State.ON_STAIRS and rider.current_leg().link_id == other.id:
			used_other = true
	check_eq(sim.book.abandoned, abandoned, "nobody gave up")
	check(used_other, "the rider took the other flight instead")
	check(SaveCodec.decode(SaveCodec.encode(state, 2, sim), rules).ok, "a save made later loads too")


## With no other way up, demolishing the only flight still leaves a consistent tower: routes are
## re-planned or dropped, every tick verifies and saves made then load. (People who can no longer
## reach floor 2 may give up: that is the game's ordinary rule for an unreachable room.)
func test_demolishing_the_only_flight_under_a_rider_never_breaks_routes_or_saves() -> void:
	var flight := _tower(sim_morning())
	var found := _rider_planning(flight.id)
	check(found >= 0, "someone rides up planning to take the only flight")
	if found < 0:
		return
	check(history.demolish(state, flight.id).is_ok(), "demolished while they ride")
	sim.ensure_synced()
	check(sim.verify().is_empty(), "every route fits: %s" % sim.verify())
	check(SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules).ok, "a save made now loads")
	for i in 1800:
		sim.tick()
		var p := sim.verify()
		if not p.is_empty():
			check(false, "tick %d: %s" % [i, p])
			break
	check(SaveCodec.decode(SaveCodec.encode(state, 2, sim), rules).ok, "a save made later loads")
	check(history.undo(state).is_ok(), "undo puts the flight back")
	sim.ensure_synced()
	for i in 600:
		sim.tick()
	check(sim.verify().is_empty(), "and the tower runs on cleanly: %s" % sim.verify())

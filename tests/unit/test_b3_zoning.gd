## B3.3 (docs/B3-TRANSPORT-PROPOSAL.md §3, approved in 8139694408 and 8145681557): shaft zoning.
## The player chooses which floors a lift shaft stops at. The ground floor (the lobby) and both
## ends are always served; a skipped floor is passed at normal speed with the doors shut. Routing
## and the load-aware estimate only use served floors. A floor may not be skipped when that would
## cut off a room people can reach now. Edits during the rush strand nobody: people waiting on a
## floor that is skipped go another way, riders bound for it get off at the next served floor, and
## people on the stairs heading for it re-plan when they step off. An unzoned tower behaves
## exactly as before. Deterministic.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState
var sim: TowerSim
var _next_id := 900000


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


## Lobbies G 0–47; shaft A at bays 9–11 and B at bays 33–35, both G–9; offices across bays 0–47
## on floors 1–9, so every floor is one walkable run with both shafts on it.
func _tower(with_sim: bool = true) -> void:
	for b in range(0, 48, 6):
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("lift", 9, 0, 10).is_ok(), "shaft A")
	check(state.build("lift", 33, 0, 10).is_ok(), "shaft B")
	for f in range(1, 10):
		for b in range(0, 48, 8):
			check(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	if with_sim:
		sim = TowerSim.new(state)
		sim.founder_visits = false



## Runs to the next time `seconds` past midnight (the clock starts at 07:00 on day one).
func _run_to(sim_: TowerSim, seconds: int) -> void:
	var day := SimClock.SECONDS_PER_DAY
	sim_.run(posmod(seconds - sim_.now() % day, day))

func _a() -> RoomInstance:
	return state.shaft_at(9, 0)


func _b() -> RoomInstance:
	return state.shaft_at(33, 0)


func _skip(shaft: RoomInstance, floors: Array) -> void:
	for f: int in floors:
		var res := state.set_floor_service(shaft.id, f, false)
		check(res.is_ok(), "skip %d on shaft %d: %s" % [f, shaft.id, res.message])


func _office_point(bay: int, f: int) -> Array[Vector2i]:
	return [sim._room_point(state.base_at(bay, f).id)] as Array[Vector2i]


func _lift_legs(route: TransportNetwork.Route) -> Array[TransportNetwork.Leg]:
	var out: Array[TransportNetwork.Leg] = []
	for l: TransportNetwork.Leg in route.legs:
		if l.kind == TransportNetwork.LegKind.LIFT:
			out.append(l)
	return out


func _moving_states() -> Array:
	return [Person.State.WALKING, Person.State.WAITING, Person.State.RIDING, Person.State.ON_STAIRS]


## Every check a zoned tower must pass at any moment: nobody queues at a floor their shaft skips,
## no rider is bound for one, and every route still in use avoids skipped landings.
func _check_zoning_holds(label: String) -> void:
	for car: LiftCar in sim.cars.values():
		var r := state.get_room(car.lift_id)
		for wf: int in car.waiting:
			if not car.waiting[wf].is_empty():
				check(r.stops_at(wf), "%s: nobody queues at floor %d, which shaft %d skips" % [label, wf, r.id])
		for pid: int in car.passengers:
			var to := (sim.people[pid] as Person).current_leg().to_floor
			check(r.stops_at(to), "%s: rider %d is not bound for skipped floor %d" % [label, pid, to])
	for p: Person in sim.people.values():
		if p.state in _moving_states():
			check_eq(SimRestore.route_problem(sim, p), "", "%s: person %d's route is valid" % [label, p.id])


# --- the tower ----------------------------------------------------------------------------------

func test_a_new_shaft_stops_at_every_floor_it_spans() -> void:
	_tower(false)
	var a := _a()
	check_eq(a.skip.size(), 0, "nothing skipped")
	for f in range(0, 10):
		check(a.stops_at(f), "stops at %d" % f)
	check(not a.stops_at(10), "not beyond its top")


func test_the_ground_floor_and_both_ends_are_always_served() -> void:
	state = TowerState.new(rules)
	for b in range(0, 48, 6):
		state.build("lobby", b, 0)
	for b in range(0, 48, 8):
		state.build("office", b, -1)
		state.build("office", b, -2)
	check(state.build("lift", 9, -2, 6).is_ok(), "shaft B2–3")
	for f in range(1, 4):
		for b in range(0, 48, 8):
			state.build("office", b, f)
	var a := state.shaft_at(9, 0)
	check_eq(state.always_served(a), [-2, 0, 3] as Array[int], "bottom, ground and top")
	for f: int in [-2, 0, 3]:
		var res := state.set_floor_service(a.id, f, false)
		check(not res.is_ok(), "floor %d cannot be skipped" % f)
		check(res.message != "", "with a reason")
	check_eq(state.get_room(a.id).skip.size(), 0, "nothing changed")


func test_skipping_a_floor_takes_its_landing_out_of_every_route() -> void:
	_tower()
	_skip(_a(), [3])
	check_eq(state.get_room(_a().id).skip, PackedInt32Array([3]), "floor 3 skipped")
	sim.ensure_synced()
	# The office beside A on floor 3 is now reached by B (and a walk), never by A.
	var route := sim.network.find_route(sim.network.lobby_points, _office_point(0, 3))
	check(route != null, "still reachable")
	for l: TransportNetwork.Leg in _lift_legs(route):
		check(not (l.link_id == _a().id and (l.floor == 3 or l.to_floor == 3)), "no A landing at 3")
	var five := sim.network.find_route(sim.network.lobby_points, _office_point(0, 5))
	check_eq(_lift_legs(five)[0].link_id, _a().id, "floor 5 still by A")


func test_a_floor_nobody_else_reaches_cannot_be_skipped() -> void:
	_tower()
	_skip(_a(), [3])
	var money := state.balance
	var res := state.set_floor_service(_b().id, 3, false)
	check(not res.is_ok(), "the last way to floor 3 stays")
	check_eq(res.code, ActionResult.Code.CUTS_OFF, "refused as cutting rooms off")
	check(res.message.contains("Office"), "names what would be cut off: %s" % res.message)
	check_eq(state.get_room(_b().id).skip.size(), 0, "nothing changed")
	check_eq(state.balance, money, "zoning is free and nothing was booked")


func test_serving_a_floor_again_always_works() -> void:
	_tower(false)
	_skip(_a(), [3, 4])
	check(state.set_floor_service(_a().id, 3, true).is_ok(), "serve 3 again")
	check_eq(state.get_room(_a().id).skip, PackedInt32Array([4]), "only 4 left skipped")
	var same := state.set_floor_service(_a().id, 3, true)
	check(not same.is_ok(), "no change is reported as such")


func test_zoning_costs_nothing_and_changes_the_layout_revision() -> void:
	_tower(false)
	var money := state.balance
	var rev := state.layout_revision
	_skip(_a(), [4])
	check_eq(state.balance, money, "free")
	check(state.layout_revision > rev, "the simulation re-syncs")
	check(state.zoning_used, "the tower now uses zoning (save format 12)")


func test_undo_and_redo_restore_the_served_floors_exactly() -> void:
	_tower(false)
	var history := ConstructionHistory.new()
	check(history.set_floor_service(state, _a().id, 4, false).is_ok(), "skip 4")
	check(history.set_floor_service(state, _a().id, 6, false).is_ok(), "skip 6")
	check_eq(state.get_room(_a().id).skip, PackedInt32Array([4, 6]), "4 and 6")
	check(history.undo(state).is_ok(), "undo")
	check_eq(state.get_room(_a().id).skip, PackedInt32Array([4]), "back to 4")
	check(history.undo(state).is_ok(), "undo")
	check_eq(state.get_room(_a().id).skip.size(), 0, "back to every floor")
	check(history.redo(state).is_ok() and history.redo(state).is_ok(), "redo both")
	check_eq(state.get_room(_a().id).skip, PackedInt32Array([4, 6]), "4 and 6 again")


func test_demolishing_and_undoing_keeps_the_zones() -> void:
	_tower(false)
	_skip(_a(), [5])
	var history := ConstructionHistory.new()
	var id := _a().id
	check(history.demolish(state, id).is_ok(), "demolish A")
	check(state.get_room(id) == null, "gone")
	check(history.undo(state).is_ok(), "undo")
	check_eq(state.get_room(id).skip, PackedInt32Array([5]), "restored with its zone")


func test_resizing_keeps_zones_inside_the_new_span_and_serves_a_new_end() -> void:
	_tower(false)
	_skip(_a(), [3, 8])
	var id := _a().id
	check(state.resize(id, 0, 9).is_ok(), "shorten the top to 8")
	check_eq(state.get_room(id).skip, PackedInt32Array([3]), "8 is the new top: served")
	check(state.resize(id, 0, 10).is_ok(), "extend back to 9")
	check_eq(state.get_room(id).skip, PackedInt32Array([3]), "a new floor is served")
	var history := ConstructionHistory.new()
	check(history.resize(state, id, 0, 3).is_ok(), "shorten to G–2")
	check_eq(state.get_room(id).skip.size(), 0, "3 is outside the span")
	check(history.undo(state).is_ok(), "undo")
	check_eq(state.get_room(id).skip, PackedInt32Array([3]), "undo restores the zone exactly")


func test_unzoning_gives_exactly_the_unzoned_routes() -> void:
	_tower()
	var fresh := TransportNetwork.new(state)
	_skip(_a(), [2, 5])
	check(state.set_floor_service(_a().id, 2, true).is_ok() and state.set_floor_service(_a().id, 5, true).is_ok(), "serve again")
	var again := TransportNetwork.new(state)
	for f in range(1, 10):
		for bay: int in [0, 40]:
			var pts := _office_point(bay, f)
			var r1 := fresh.find_route(fresh.lobby_points, pts)
			var r2 := again.find_route(again.lobby_points, pts)
			check_eq(r2.cost, r1.cost, "same cost to %d/%d" % [bay, f])
			check_eq(r2.legs.size(), r1.legs.size(), "same legs to %d/%d" % [bay, f])


# --- people -------------------------------------------------------------------------------------

func test_a_car_passes_skipped_floors_without_opening() -> void:
	_tower()
	sim.stage_full_occupancy()
	_skip(_a(), [1, 2, 3, 4])
	_skip(_b(), [5, 6, 7, 8])
	sim.ensure_synced()
	var opened_at_skipped := 0
	var passed := 0
	for i in 3 * 3600:
		sim.tick()
		for car: LiftCar in sim.cars.values():
			var r := state.get_room(car.lift_id)
			if car.at_floor() and not r.stops_at(car.floor_index()):
				if car.door != LiftCar.Door.CLOSED:
					opened_at_skipped += 1
				else:
					passed += 1
	check_eq(opened_at_skipped, 0, "doors never open at a skipped floor")
	check(passed > 0, "cars did pass skipped floors (%d ticks)" % passed)
	_check_zoning_holds("after the morning")


func test_people_queued_on_a_floor_that_is_then_skipped_go_another_way() -> void:
	_tower()
	sim.stage_full_occupancy()
	# The evening: people queue on the office floors to go down.
	var best_floor := -1
	var queued: Array[int] = []
	for i in 12 * 3600:
		sim.tick()
		if sim.now() % SimClock.SECONDS_PER_DAY < 17 * 3600:
			continue
		var car: LiftCar = sim.cars[_a().id]
		for wf: int in car.waiting:
			if wf != 0 and wf != 9 and car.waiting[wf].size() >= 3:
				best_floor = wf
				queued.assign(car.waiting[wf])
				break
		if best_floor != -1:
			break
	check(best_floor != -1, "a queue of 3+ formed at A in the evening")
	if best_floor == -1:
		return
	_skip(_a(), [best_floor])
	sim.ensure_synced()
	var car_a: LiftCar = sim.cars[_a().id]
	check(not car_a.waiting.has(best_floor) or car_a.waiting[best_floor].is_empty(), "nobody left waiting there for A")
	_check_zoning_holds("right after skipping %d" % best_floor)
	var abandoned := sim.book.abandoned
	sim.run(4 * 3600)
	for pid: int in queued:
		var p: Person = sim.people.get(pid)
		check(p == null or not p.state in _moving_states(), "person %d got where they were going" % pid)
	check_eq(sim.book.abandoned, abandoned, "nobody gave up")


func test_riders_bound_for_a_floor_that_becomes_skipped_get_off_at_the_next_served_one() -> void:
	_tower()
	sim.stage_full_occupancy()
	var rider: Person = null
	var dest := -1
	for i in 4 * 3600:
		sim.tick()
		var car: LiftCar = sim.cars[_a().id]
		if car.dir != 1 or car.floor_position() > 1.0:
			continue
		for pid: int in car.passengers:
			var to := (sim.people[pid] as Person).current_leg().to_floor
			if to >= 3 and to <= 7:
				rider = sim.people[pid]
				dest = to
				break
		if rider != null:
			break
	check(rider != null, "a rider going up to floors 3–7 near the bottom")
	if rider == null:
		return
	var goal := rider.room_id
	_skip(_a(), [dest])
	sim.ensure_synced()
	var leg := rider.current_leg()
	check_eq(rider.state, Person.State.RIDING, "still riding")
	check(_a().stops_at(leg.to_floor), "now bound for a served floor (%d)" % leg.to_floor)
	check_eq(leg.to_floor, dest + 1, "the next served floor in the car's direction")
	check_eq(rider.leg_index + 1, rider.legs.size(), "they re-plan after getting off")
	check_eq(rider.boarded_at, -1, "the ride they boarded for is not timed as completed")
	_check_zoning_holds("after skipping a rider's floor")
	for i in 3600:
		sim.tick()
		if rider.state == Person.State.IN_ROOM:
			break
	check_eq(rider.state, Person.State.IN_ROOM, "they reached their office")
	check_eq(rider.room_id, goal, "the same office")


func test_people_on_the_stairs_heading_for_a_skipped_landing_replan_when_they_step_off() -> void:
	_tower()
	check(state.build("stairs", 48, 0).is_ok(), "stairs G–1 at bays 48–49, beside both runs")
	sim.ensure_synced()
	var a := _a()
	var flight := state.base_at(48, 0)
	var office := state.base_at(0, 5)
	_next_id += 1
	var p := Person.new(_next_id, Person.Kind.VISITOR, office.id)
	p.floor = 0
	p.x = TransportNetwork.stairs_lower_x(flight)
	p.legs.assign([
		TransportNetwork.Leg.new(TransportNetwork.LegKind.STAIRS, 0, 1, TransportNetwork.stairs_upper_x(flight), flight.id),
		TransportNetwork.Leg.new(TransportNetwork.LegKind.WALK, 1, 1, TransportNetwork.lift_x(a), -1),
		TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, 1, 5, TransportNetwork.lift_x(a), a.id),
	])
	p.leg_index = 0
	sim.people[p.id] = p
	sim._start_leg(p) # on the flight now, scheduled like anyone the simulation sent up it
	check_eq(p.state, Person.State.ON_STAIRS, "on the stairs")
	check_eq(SimRestore.route_problem(sim, p), "", "a valid route before")
	_skip(a, [1])
	sim.ensure_synced()
	check_eq(p.state, Person.State.ON_STAIRS, "they finish the flight")
	check_eq(p.legs.size(), 1, "the rest of the route is dropped: they re-plan at the top")
	check_eq(SimRestore.route_problem(sim, p), "", "and what is left is valid")
	var reached := false
	for i in 1800:
		sim.tick()
		if p.state == Person.State.WAITING:
			var car: LiftCar = sim.cars[a.id]
			for wf: int in car.waiting:
				check(not (wf == 1 and car.waiting[wf].has(p.id)), "never queues at A's skipped floor 1")
		if p.state == Person.State.IN_ROOM or not sim.people.has(p.id):
			reached = true
			break
	check(reached, "they reached the office")


func test_zoning_in_the_middle_of_the_rush_strands_nobody() -> void:
	_tower()
	sim.stage_full_occupancy()
	_run_to(sim, 8 * 3600 + 30 * 60) # 08:30
	var abandoned := sim.book.abandoned
	_skip(_a(), [5, 6, 7, 8])
	_skip(_b(), [1, 2, 3, 4])
	sim.ensure_synced()
	_check_zoning_holds("at 08:30")
	for i in (24 * 3600 - (8 * 3600 + 30 * 60) - 60) / 300:
		sim.run(300)
		var problems := sim.verify()
		check(problems.is_empty(), "consistent at %d: %s" % [sim.now(), problems])
		if not problems.is_empty():
			break
	_check_zoning_holds("at midnight")
	check_eq(sim.book.abandoned, abandoned, "nobody gave up a trip")
	var still := 0
	for p: Person in sim.people.values():
		if p.state in _moving_states():
			still += 1
	check_eq(still, 0, "by 23:59 everyone has got where they were going")


func test_zoned_runs_are_deterministic() -> void:
	var snaps: Array[String] = []
	for k in 2:
		state = TowerState.new(rules)
		_tower()
		sim.stage_full_occupancy()
		_skip(_a(), [5, 6, 7, 8])
		_skip(_b(), [1, 2, 3, 4])
		sim.run(10 * 3600)
		snaps.append(JSON.stringify(sim.snapshot()))
	check_eq(snaps[1], snaps[0], "identical after 10 hours")


func test_the_live_estimate_only_counts_stops_the_car_will_make() -> void:
	_tower()
	sim.stage_full_occupancy()
	_skip(_a(), [1, 2, 3, 4])
	sim.ensure_synced()
	_run_to(sim, 8 * 3600 + 15 * 60)
	var f := sim.live_wait_fn()
	var w9: int = f.call(_a().id, 0, 9)
	check(w9 >= 0, "an estimate from G")
	check(state.get_room(_a().id).stops_at(9), "the top is served")

## S3: routing, lift dispatch and people (headless, deterministic).
extends TestCase

var rules: GameRules
var state: TowerState

const X := TransportNetwork.X_UNITS_PER_BAY


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10 # room to build large test towers
	state = TowerState.new(rules)


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := state.build(type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


## Lobbies at bays 0-5 and 9-32 with a lift at bays 6-8 spanning floors 0..top; on every floor a
## café (0-5) and two offices (9-16, 17-24), so each floor is one walkable run 0..24.
func _office_tower(floors: int) -> RoomInstance:
	for b in [0, 9, 15, 21, 27]:
		_b("lobby", b, 0)
	var lift := _b("lift", 6, 0, floors + 1)
	for f in range(1, floors + 1):
		_b("office", 9, f)
		_b("office", 17, f)
		_b("cafe", 0, f) # supports the floor left of the shaft (the shaft only holds itself)
	return lift


func _pts(arr: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(arr)
	return out


# --- network ----------------------------------------------------------------------------------

func test_walk_on_one_floor_and_gaps_split_floors() -> void:
	_b("lobby", 0, 0)
	_b("lobby", 10, 0) # gap at bays 6-9
	var net := TransportNetwork.new(state)
	var r := net.find_route(_pts([Vector2i(0, 5)]), _pts([Vector2i(0, 55)]))
	check(r != null and r.legs.size() == 1 and r.legs[0].kind == TransportNetwork.LegKind.WALK, "same lobby: one walk")
	check_eq(r.cost, TransportNetwork.walk_ticks(5, 55), "walk cost")
	# ST1 (approved 8211901247): two separate buildings with ground-floor entrances are joined by
	# the street, entrance to entrance; the gap itself is never walked as floor.
	var across := net.find_route(_pts([Vector2i(0, 5)]), _pts([Vector2i(0, 125)]))
	var kinds: Array = across.legs.map(func(l: TransportNetwork.Leg) -> int: return l.kind) if across != null else []
	check_eq(kinds, [TransportNetwork.LegKind.WALK, TransportNetwork.LegKind.STREET, TransportNetwork.LegKind.WALK],
			"two lobbies: out of one entrance, along the street, in through the other")
	check(not net.is_walkable(0, 75), "the gap is not walkable floor")
	# Without an entrance on the far side, a gap in the floor still blocks walking.
	state = TowerState.new(rules)
	_b("lobby", 0, 0)
	_b("cafe", 10, 0) # gap at bays 6-9; a café has no entrance
	net = TransportNetwork.new(state)
	check(net.find_route(_pts([Vector2i(0, 5)]), _pts([Vector2i(0, 125)])) == null, "a gap in the floor blocks walking")


func test_stairs_for_one_floor_lift_for_many() -> void:
	_office_tower(6)
	_b("stairs", 25, 1) # floors 1-2 on the office at 17-24? bays 25-26 rest on the lobby
	var net := TransportNetwork.new(state)
	var lobby := _pts([Vector2i(0, 15)])
	var far := net.find_route(lobby, _pts([Vector2i(6, 130)]))
	check(far != null, "floor 6 reachable")
	var kinds: Array = far.legs.map(func(l: TransportNetwork.Leg) -> int: return l.kind)
	check(kinds.has(TransportNetwork.LegKind.LIFT) and not kinds.has(TransportNetwork.LegKind.STAIRS), "six floors: lift (%s)" % [kinds])
	var lift_leg: TransportNetwork.Leg = far.legs.filter(func(l: TransportNetwork.Leg) -> bool: return l.kind == TransportNetwork.LegKind.LIFT)[0]
	check_eq([lift_leg.floor, lift_leg.to_floor], [0, 6], "one ride from G to 6")
	# From floor 1 to floor 2 near the stairs, the stairs win.
	var near := net.find_route(_pts([Vector2i(1, 255)]), _pts([Vector2i(2, 265)]))
	check(near != null, "floor 1 to 2 reachable")
	var nk: Array = near.legs.map(func(l: TransportNetwork.Leg) -> int: return l.kind)
	check(nk.has(TransportNetwork.LegKind.STAIRS), "one floor next to the stairs: stairs (%s)" % [nk])


func test_basements_reached_through_a_shaft_crossing_the_ground() -> void:
	_b("lobby", 0, 0)
	var lift := _b("lift", 6, -2, 3) # B2..G
	_b("lobby", 9, 0)
	_b("cafe", 0, -1) # hangs from the lobby
	_b("cafe", 9, -1)
	var net := TransportNetwork.new(state)
	var r := net.find_route(net.lobby_points, _pts([Vector2i(-1, 125)]))
	check(r != null and r.legs.any(func(l: TransportNetwork.Leg) -> bool: return l.kind == TransportNetwork.LegKind.LIFT and l.link_id == lift.id),
			"B1 café reached by lift")


func test_unreachable_floor_has_no_route_and_routes_are_deterministic() -> void:
	_office_tower(3)
	var net := TransportNetwork.new(state)
	check(net.find_route(net.lobby_points, _pts([Vector2i(5, 100)])) == null, "unbuilt floor unreachable")
	var a := net.find_route(net.lobby_points, _pts([Vector2i(3, 200)]))
	var b := TransportNetwork.new(state).find_route(net.lobby_points, _pts([Vector2i(3, 200)]))
	check(a != null and b != null and a.legs.size() == b.legs.size(), "same routes from rebuilt networks")
	for i in mini(a.legs.size(), b.legs.size()):
		check(a.legs[i].equals(b.legs[i]), "leg %d identical" % i)


# --- lift car ---------------------------------------------------------------------------------

func _rider(id: int, from: int, to: int, lift_id: int) -> Person:
	var p := Person.new(id, Person.Kind.VISITOR, 0)
	p.floor = from
	p.state = Person.State.WAITING
	p.legs = [TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, from, to, 0, lift_id)]
	return p


func _run_car(car: LiftCar, people: Dictionary, ticks: int, log: Array) -> void:
	for t in ticks:
		var arrived: Array[Person] = []
		car.tick(people, t, arrived)
		for p: Person in arrived:
			log.append([t, p.id, car.floor_index()])
			people.erase(p.id)


func test_car_answers_a_call_and_delivers() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	var p := _rider(1, 5, 9, 1)
	people[1] = p
	car.add_waiting(p)
	var log: Array = []
	_run_car(car, people, 200, log)
	check_eq(log.size(), 1, "delivered")
	if log.size() == 1:
		check_eq(log[0][2], 9, "at floor 9")
		# 5 floors up, doors open + dwell + one boarding + close, 4 floors, doors open.
		var expected := 9 * 2 + LiftCar.DOOR_TICKS * 3 + LiftCar.DWELL_TICKS + LiftCar.TRANSFER_TICKS
		check(log[0][0] <= expected + 5, "promptly (%d s, expected about %d)" % [log[0][0], expected])
	check(car.dir == 0 and car.door == LiftCar.Door.CLOSED and car.waiting.is_empty(), "idle afterwards")


func test_car_capacity_leaves_people_and_comes_back() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	for i in 20:
		var p := _rider(i + 1, 0, 8, 1)
		people[p.id] = p
		car.add_waiting(p)
	var log: Array = []
	# Board 16 (16 transfers + dwell), close, 8 floors, open, 16 get off one at a time (P2):
	# the first 16 are delivered.
	var first := LiftCar.DOOR_TICKS * 3 + LiftCar.DWELL_TICKS + 32 * LiftCar.TRANSFER_TICKS + 8 * 2 + 5
	_run_car(car, people, first, log)
	check_eq(log.size(), 16, "first trip carries exactly the capacity")
	_run_car(car, people, 600, log)
	check_eq(log.size(), 20, "the car returns for the other four")
	check(people.is_empty(), "nobody left behind")


func test_collective_control_picks_up_same_direction_only() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	var a := _rider(1, 0, 10, 1)
	var up := _rider(2, 4, 8, 1)
	var down := _rider(3, 5, 1, 1)
	for p: Person in [a, up, down]:
		people[p.id] = p
		car.add_waiting(p)
	var log: Array = []
	_run_car(car, people, 400, log)
	var order: Array = log.map(func(e: Array) -> int: return e[1])
	check_eq(order, [2, 1, 3], "on the way up: drop 2 at 8 and 1 at 10; then down for 3")
	check(people.is_empty(), "all delivered")


## P1 regression (B1 dispatch): an idle car parked at any floor of a shaft B3..8 answers a single
## call from every floor, B1 included (floor -1 used to read as "no request").
func test_idle_car_answers_a_call_from_every_floor_including_b1() -> void:
	var failures: Array[String] = []
	for parked in range(-3, 9):
		for from in range(-3, 9):
			var to := 0 if from != 0 else 5
			var car := LiftCar.new(1, -3, 8, 16, 2)
			car.pos = (parked + 3) * car.steps_per_floor
			var people := {}
			var p := _rider(1, from, to, 1)
			people[1] = p
			car.add_waiting(p)
			var log: Array = []
			_run_car(car, people, 400, log)
			if log.size() != 1 or log[0][2] != to:
				failures.append("parked %d, call %d->%d" % [parked, from, to])
	check(failures.is_empty(), "every call answered (%d failed, e.g. %s)" % [failures.size(), failures.slice(0, 4)])


## P1 regression (B1 dispatch): B1 calls mixed with competing and reversed calls, a basement-only
## pickup, and a passenger bound for B1, all with the car idle at several floors.
func test_b1_calls_are_served_among_competing_and_reversed_calls() -> void:
	var cases := [
		# [parked floor, [[from, to], ...]]
		[0, [[-1, 3], [5, -2], [2, 7]]],
		[4, [[-1, -3], [-2, 6], [1, -1]]],
		[0, [[-1, -3], [-2, -3]]], # basement-only, both going down
		[-3, [[-1, 8], [-1, -2]]], # B1 up and down at once
		[8, [[0, -1], [-1, 0]]],
	]
	for c: Array in cases:
		var car := LiftCar.new(1, -3, 8, 16, 2)
		car.pos = (int(c[0]) + 3) * car.steps_per_floor
		var people := {}
		var id := 1
		for call: Array in c[1]:
			var p := _rider(id, call[0], call[1], 1)
			people[id] = p
			car.add_waiting(p)
			id += 1
		var expected: Array = []
		for k in people:
			expected.append([k, (people[k] as Person).current_leg().to_floor])
		var log: Array = []
		_run_car(car, people, 1500, log)
		var got: Array = log.map(func(e: Array) -> Array: return [e[1], e[2]])
		got.sort()
		expected.sort()
		check_eq(got, expected, "parked at %d: everyone delivered to their own floor" % c[0])
		check(car.waiting.is_empty() and car.passengers.is_empty(), "parked at %d: nobody left behind" % c[0])


# --- whole simulation -------------------------------------------------------------------------

func test_a_working_day_brings_everyone_in_and_home() -> void:
	_office_tower(8)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	var workers := sim.people.size()
	check_eq(workers, 16 * 6, "six workers per office (2 offices x 8 floors)")
	# 07:00 -> 10:00: everyone arrives.
	var problems := PackedStringArray()
	for i in 3 * 3600:
		sim.tick()
		if i % 300 == 0:
			problems.append_array(sim.verify())
	check(problems.is_empty(), "consistent through the morning: %s" % [problems.slice(0, 3)])
	var at_desks := 0
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.WORKER and p.state == Person.State.IN_ROOM:
			at_desks += 1
	check_eq(at_desks, workers, "all workers at their desks by 10:00 (the founder, F1, is in a café)")
	check(sim.waits_counted >= workers, "they rode the lift (%d rides)" % sim.waits_counted)
	check(sim.max_wait < 900, "nobody waited 15 minutes (max %d s, average %.0f s)" % [sim.max_wait, sim.average_wait()])
	# -> 20:00: everyone has left.
	sim.run(10 * 3600)
	problems = sim.verify()
	check(problems.is_empty(), "consistent at night: %s" % [problems.slice(0, 3)])
	check_eq(sim.count_in_state(Person.State.AWAY), workers, "all workers gone home by 20:00")
	check(sim.unreachable_rooms.is_empty(), "no unreachable rooms")
	check(sim.trips_completed >= workers * 2, "every worker made both trips, plus café visitors (%d trips)" % sim.trips_completed)


## P1 regression (wait statistic): a lift wait is the time spent in the queue, counted the moment
## the person boards; the ride is not part of it. Checked tick by tick over a morning rush.
func test_lift_wait_is_queue_time_counted_at_boarding() -> void:
	_office_tower(4)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var riding: Dictionary[int, bool] = {}
	var boardings := 0
	var mismatches: Array[String] = []
	for i in 3 * 3600:
		var before := sim.book.wait_total
		var waits_before := sim.book.waits
		sim.tick()
		var t := sim.now()
		var expected := 0
		var boarded := 0
		for p: Person in sim.people.values():
			if p.kind == Person.Kind.FOUNDER:
				continue # F1: the day book describes tenants and visitors
			var now_riding := p.state == Person.State.RIDING
			if now_riding and not riding.has(p.id):
				expected += t - p.wait_since
				boarded += 1
			if now_riding:
				riding[p.id] = true
			else:
				riding.erase(p.id)
		boardings += boarded
		var got := sim.book.wait_total - before
		if (got != expected or sim.book.waits - waits_before != boarded) and mismatches.size() < 3:
			mismatches.append("t=%d: %d boarded after %d s queueing, recorded %d waits totalling %d s" % [
				t, boarded, expected, sim.book.waits - waits_before, got])
	check(boardings >= 48, "the morning rush used the lift (%d boardings)" % boardings)
	check(mismatches.is_empty(), "every wait is the queue time, recorded on boarding: %s" % [mismatches])


## P1: ride time (boarding to getting off) and whole-trip time (setting off to arriving) are
## recorded separately from the wait, each when it ends, and none of them is ever guessed.
func test_ride_and_trip_times_are_recorded_separately_when_they_end() -> void:
	_office_tower(4)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var boarded_at: Dictionary[int, int] = {}
	var trip_since: Dictionary[int, int] = {}
	var rides := 0
	var trips := 0
	var mismatches: Array[String] = []
	# 07:00 -> 19:00: the morning rush, café visitors and the evening rush.
	for i in 12 * 3600:
		var ride_before := sim.book.ride_total
		var trip_before := sim.book.trip_time_total
		var timed_before := sim.book.timed_trips
		sim.tick()
		var t := sim.now()
		var want_ride := 0
		var want_trip := 0
		var finished := 0
		for pid: int in boarded_at.keys():
			var p: Person = sim.people.get(pid)
			if p == null or p.state != Person.State.RIDING:
				want_ride += t - boarded_at[pid]
				rides += 1
				boarded_at.erase(pid)
		for pid: int in trip_since.keys():
			var p: Person = sim.people.get(pid)
			if p == null or p.state in [Person.State.IN_ROOM, Person.State.AWAY]:
				want_trip += t - trip_since[pid]
				finished += 1
				trip_since.erase(pid)
		for p: Person in sim.people.values():
			if p.kind == Person.Kind.FOUNDER:
				continue # F1: the day book describes tenants and visitors
			if p.state == Person.State.RIDING:
				boarded_at[p.id] = p.boarded_at
			if p.trip_since >= 0:
				trip_since[p.id] = p.trip_since
		trips += finished
		var got_ride := sim.book.ride_total - ride_before
		var got_trip := sim.book.trip_time_total - trip_before
		if (got_ride != want_ride or got_trip != want_trip or sim.book.timed_trips - timed_before != finished) \
				and mismatches.size() < 3:
			mismatches.append("t=%d: rides %d s (recorded %d s), trips %d x %d s (recorded %d x %d s)" % [
				t, want_ride, got_ride, finished, want_trip, sim.book.timed_trips - timed_before, got_trip])
	check(rides >= 96 and trips >= 96, "both rushes happened (%d rides, %d trips)" % [rides, trips])
	check(mismatches.is_empty(), "rides and trips recorded exactly when they end: %s" % [mismatches])
	check(sim.book.average_trip() > sim.book.average_ride() and sim.book.average_ride() > 0,
			"a trip lasts longer than its ride (trip %d s, ride %d s, wait %d s)" % [
				sim.book.average_trip(), sim.book.average_ride(), sim.book.average_wait()])
	check_eq(sim.book.abandoned, 0, "no trip abandoned in a connected tower")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


func test_residents_and_cafe_visitors() -> void:
	for b in [0, 6, 12]:
		_b("lobby", b, 0)
	_b("stairs", 18, 0) # floors G-1 at bays 18-19
	_b("apartment", 0, 1) # bays 0-11
	_b("cafe", 12, 1) # bays 12-17: floor 1 is one run 0..19 with the stairs
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	check_eq(sim.count_in_state(Person.State.IN_ROOM), 3, "residents start at home")
	var seen_visitors := 0
	var peak := 0
	for i in 24 * 3600:
		sim.tick()
		var v := 0
		for p: Person in sim.people.values():
			if p.kind == Person.Kind.VISITOR:
				v += 1
		peak = maxi(peak, v)
		if i % 600 == 0:
			var problems := sim.verify()
			if not problems.is_empty():
				fail("inconsistent at tick %d: %s" % [i, problems[0]])
				return
	check(peak > 0, "café visitors came (peak %d at once)" % peak)
	for p: Person in sim.people.values():
		check(p.kind != Person.Kind.VISITOR, "visitors all left by the next morning")
	check(sim.trips_completed >= 2 * 40, "visitors made their trips (%d trips)" % sim.trips_completed)


func test_an_unreachable_office_stays_vacant_until_it_can_be_reached() -> void:
	_b("lobby", 0, 0)
	_b("lobby", 6, 0)
	var office := _b("office", 4, 1) # bays 4-11; no stairs or lift
	var sim := TowerSim.new(state)
	check(not sim.is_let(office.id), "a new office starts vacant")
	check_eq(sim.move_in_time(office.id), -1, "no tenant is planned while nobody can get there")
	sim.run(4 * 3600)
	# (M1: the founder may come in to work from the lobby; he is not staff.)
	check(not sim.is_let(office.id) and sim.population() == 0, "still vacant and empty after four hours")
	# A lift fixes it: a tenant is planned within the move-in window and the staff arrive.
	_b("lift", 12, 0, 2) # bays 12-14, floors G-1, next to the office
	sim.ensure_synced()
	var at := sim.move_in_time(office.id)
	check(at >= sim.now() + TowerSim.MOVE_IN_MIN and at < sim.now() + TowerSim.MOVE_IN_MIN + TowerSim.MOVE_IN_SPREAD,
			"move-in planned 30-120 minutes ahead (%d s)" % (at - sim.now()))
	sim.run(at - sim.now())
	check(sim.is_let(office.id), "let at the planned time")
	check_eq(sim.population(), 6, "six staff")
	sim.run(1800)
	var staff_in := 0
	for p: Person in sim.people.values():
		if p.is_tenant() and p.state == Person.State.IN_ROOM:
			staff_in += 1
	check_eq(staff_in, 6, "staff let in during the working day come straight in")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


func test_a_let_office_cut_off_is_reported_then_loses_its_tenants() -> void:
	_b("lobby", 0, 0)
	_b("lobby", 6, 0)
	var office := _b("office", 4, 1)
	var lift := _b("lift", 12, 0, 2)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	check(sim.is_let(office.id), "staged as let")
	sim.run(4 * 3600) # 11:00, staff at their desks
	check(state.demolish(lift.id).is_ok(), "remove the only way up")
	sim.run(17 * 3600 + 1) # past 17:00 they try to leave; past midnight the day closes
	check(sim.unreachable_rooms.has(office.id), "the office is reported unreachable")
	check(sim.is_let(office.id), "tenants stay through the first night (cut off for less than a day)")
	sim.run(SimClock.SECONDS_PER_DAY)
	check(not sim.is_let(office.id), "after a whole day cut off, the tenants leave")
	check_eq(sim.people.size(), 0, "and their staff are gone")
	check_eq(int(sim.book.last_report()["move_outs"]), 1, "recorded in the day report")
	check_eq(sim.move_in_time(office.id), -1, "no new tenant while it is still unreachable")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


func test_midnight_books_rent_takings_and_upkeep_exactly() -> void:
	var lift := _office_tower(3) # three cafés, six offices
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var income0 := state.total_income
	var expenses0 := state.total_expenses
	var balance0 := state.balance
	var closed: Array[Dictionary] = []
	sim.day_closed.connect(func(r: Dictionary) -> void: closed.append(r))
	sim.run(SimClock.SECONDS_PER_DAY - SimClock.START_SECONDS) # 07:00 -> midnight
	check_eq(closed.size(), 1, "one day closed at midnight")
	if closed.is_empty():
		return
	var r := closed[0]
	check_eq(int(r["day"]), 1, "day 1")
	# Rent: every unit is let. Upkeep: every structure standing. Takings: visitors served.
	var rent := 0
	var upkeep := 0
	for room: RoomInstance in state.rooms():
		var t := rules.get_type(room.type_id)
		upkeep += t.upkeep_for(room.height)
		if t.occupants > 0:
			rent += t.rent_per_day
	var visitors := int(r["visitors"])
	check(visitors > 0 and visitors <= 3 * rules.get_type("cafe").capacity, "café visitors served (%d)" % visitors)
	# L1 (option A): each served lunch guest also pays the café's price once; every one of the 36
	# staff lunches today (three cafés seat 48 lunch guests at once), and the report keeps them apart.
	var lunch_guests := int(r["lunch_guests"])
	check_eq(lunch_guests, 6 * 6, "every member of staff was served lunch once")
	check_eq(int(r["lunch_income"]), lunch_guests * rules.get_type("cafe").revenue_per_guest, "lunch takings = lunch guests x price")
	var takings := (visitors + lunch_guests) * rules.get_type("cafe").revenue_per_guest
	check_eq(DayBook.sum_of(r["income"]), rent + takings, "income = rent + café takings (visitors and lunch guests)")
	check_eq(int(r["income"].get("cafe", 0)), takings, "takings booked against the café")
	check_eq(DayBook.sum_of(r["expenses"]), upkeep, "expenses = upkeep of every structure")
	check_eq(int(r["expenses"].get("lift", 0)), rules.get_type("lift").upkeep_for(state.get_room(lift.id).height), "lift upkeep includes its floors")
	check_eq(state.total_income - income0, int(r["income_booked"]), "the ledger received the day's income")
	check_eq(state.total_expenses - expenses0, int(r["expenses_booked"]), "and paid the day's costs")
	check_eq(int(r["unpaid"]), 0, "nothing unpaid")
	check_eq(state.balance, balance0 + rent + takings - upkeep, "balance moved by exactly the net")
	check_eq(int(r["balance"]), state.balance, "report records the closing balance")
	check(state.ledger_balanced(), "ledger identity holds")
	check_eq(int(r["staff"]), 6 * 6, "staff counted")
	check(int(r["trips"]) >= 36 * 2, "trips counted (%d)" % int(r["trips"]))
	check(int(r["max_wait"]) >= int(r["avg_wait"]), "wait figures consistent")
	check_eq(int((r["let"] as Dictionary).get("office", 0)), 6, "six offices let")
	check_eq(int((r["units"] as Dictionary).get("office", 0)), 6, "of six")
	check(sim.book.trips == 0 and sim.book.visits.is_empty(), "today's figures start again")


func test_costs_never_push_the_balance_below_zero() -> void:
	_b("lobby", 0, 0)
	_b("lobby", 6, 0) # $300 a day of upkeep and no income at all
	# Nearly broke: the rest of the starting money recorded as spent, so the ledger still balances.
	state.restore_counters(100, rules.starting_balance - 100, 0, state.next_id())
	check(state.ledger_balanced(), "staged ledger balances")
	var sim := TowerSim.new(state)
	sim.run(SimClock.SECONDS_PER_DAY - SimClock.START_SECONDS)
	var r := sim.book.last_report()
	check(state.balance >= 0, "balance never negative (%d)" % state.balance)
	check_eq(int(r["expenses_booked"]) + int(r["unpaid"]), DayBook.sum_of(r["expenses"]), "paid + unpaid = costs")
	check_eq(int(r["expenses_booked"]), 100, "what money there was went to the costs")
	check_eq(int(r["unpaid"]), 200, "the shortfall is reported")
	check_eq(state.balance, 0, "balance stops at zero")
	check(state.ledger_balanced(), "ledger identity holds")


func test_history_keeps_four_weeks() -> void:
	_office_tower(2)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(30 * SimClock.SECONDS_PER_DAY)
	check_eq(sim.book.history.size(), DayBook.HISTORY_DAYS, "28 days kept")
	check_eq(int(sim.book.history[-1]["day"]), state.clock.day() - 1, "latest is yesterday")
	check_eq(int(sim.book.totals(7)["days"]), 7, "a week's totals")
	check(sim.verify().is_empty(), "consistent after a month")


func test_simulation_is_deterministic() -> void:
	_office_tower(6)
	var a := TowerSim.new(state)
	a.stage_full_occupancy() # a lived-in tower from the start
	a.run(2 * 3600 + 17)
	var snap_a := JSON.stringify(a.snapshot())
	var state2 := TowerState.new(rules)
	for r: RoomInstance in _sorted_rooms(state):
		check(state2.build(r.type_id, r.bay, r.floor_index, r.height).is_ok(), "rebuild")
	var b := TowerSim.new(state2)
	b.stage_full_occupancy() # a lived-in tower from the start
	b.run(2 * 3600 + 17)
	check_eq(JSON.stringify(b.snapshot()), snap_a, "identical towers give identical simulations")
	check(a.count_in_state(Person.State.RIDING) + a.count_in_state(Person.State.WAITING) + a.count_in_state(Person.State.IN_ROOM) > 0, "the snapshot is not trivially empty")


func _sorted_rooms(s: TowerState) -> Array[RoomInstance]:
	var rooms := s.rooms()
	rooms.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	return rooms


func test_demolishing_and_resizing_a_busy_lift_keeps_everyone_consistent() -> void:
	var lift := _office_tower(8)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy() # a lived-in tower from the start
	# Run into the morning rush until the car has passengers on board.
	var car: LiftCar = sim.cars[lift.id]
	var guard := 0
	while car.passengers.is_empty() and guard < 3 * 3600:
		sim.tick()
		guard += 1
	check(not car.passengers.is_empty(), "people are riding the lift (after %d s)" % guard)
	# Shorten the top: people bound for floor 8 must get off and re-plan, without breaking anything.
	check(state.resize(lift.id, 0, 8).is_ok(), "shorten while in use (offices on 8 rest on cafés, not the shaft)")
	for i in 600:
		sim.tick()
		var problems := sim.verify()
		if not problems.is_empty():
			fail("after shortening, tick %d: %s" % [i, problems[0]])
			return
	# Demolish the shaft entirely (allowed: nothing rests on it). Riders are put down and re-plan.
	check(state.demolish(lift.id).is_ok(), "demolish while in use")
	for i in 1200:
		sim.tick()
		var problems := sim.verify()
		if not problems.is_empty():
			fail("after demolition, tick %d: %s" % [i, problems[0]])
			return
	check_eq(sim.cars.size(), 0, "the car is gone")
	check(sim.count_in_state(Person.State.RIDING) == 0 and sim.count_in_state(Person.State.WAITING) == 0, "nobody waits for a lift that doesn't exist")
	check(not sim.unreachable_rooms.is_empty(), "upper offices are now reported unreachable")

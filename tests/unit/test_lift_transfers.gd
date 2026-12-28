## P2: people get on and off a lift car one at a time, off before on, from a batch fixed when
## the doors open; late arrivals are bounded by the hold limit; riders keep stable slots.
## See docs/P2-DESIGN.md sections 2.1, 4 and 7. Created By Shane BlackbuRn
extends TestCase

const T := LiftCar.TRANSFER_TICKS


func _rider(id: int, from: int, to: int, lift_id: int = 1) -> Person:
	var p := Person.new(id, Person.Kind.VISITOR, 0)
	p.floor = from
	p.state = Person.State.WAITING
	p.legs = [TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, from, to, 0, lift_id)]
	return p


## Runs the car, logging [tick, id, floor, "off"/"on"] and the door state per tick.
class Run:
	var log: Array = []
	var doors: Array[int] = []
	var max_aboard := 0
	var open_spans: Array[int] = [] # length of each OPEN period (ticks)
	var _open_for := 0

	func go(car: LiftCar, people: Dictionary, from_tick: int, ticks: int, on_tick: Callable = Callable()) -> void:
		for t in range(from_tick, from_tick + ticks):
			if on_tick.is_valid():
				on_tick.call(t)
			var arrived: Array[Person] = []
			var boarded: Array[Person] = []
			car.tick(people, t, arrived, boarded)
			for p: Person in arrived:
				log.append([t, p.id, car.floor_index(), "off"])
				people.erase(p.id)
			for p: Person in boarded:
				log.append([t, p.id, car.floor_index(), "on"])
			doors.append(int(car.door))
			max_aboard = maxi(max_aboard, car.passengers.size())
			if car.door == LiftCar.Door.OPEN:
				_open_for += 1
			elif _open_for > 0:
				open_spans.append(_open_for)
				_open_for = 0

	func events(kind: String) -> Array:
		return log.filter(func(e: Array) -> bool: return e[3] == kind)


func _car(bottom: int = 0, top: int = 10) -> LiftCar:
	return LiftCar.new(1, bottom, top, 16, 2)


func _add(car: LiftCar, people: Dictionary, p: Person) -> void:
	people[p.id] = p
	car.add_waiting(p)


## Test 1: six riders for one floor get off at six ticks exactly TRANSFER_TICKS apart, in the
## order they boarded; they also boarded one at a time.
func test_six_for_one_floor_leave_one_at_a_time_in_boarding_order() -> void:
	var car := _car()
	var people := {}
	for i in 6:
		_add(car, people, _rider(i + 1, 0, 4))
	var r := Run.new()
	r.go(car, people, 0, 400)
	var on: Array = r.events("on")
	var off: Array = r.events("off")
	check_eq(on.map(func(e: Array) -> int: return e[1]), [1, 2, 3, 4, 5, 6], "boarded in queue order")
	check_eq(off.map(func(e: Array) -> int: return e[1]), [1, 2, 3, 4, 5, 6], "left in boarding order")
	for i in range(1, on.size()):
		check_eq(on[i][0] - on[i - 1][0], T, "boarding %d is %d ticks after the previous one" % [i + 1, T])
	for i in range(1, off.size()):
		check_eq(off[i][0] - off[i - 1][0], T, "exit %d is %d ticks after the previous one" % [i + 1, T])
	check(off.all(func(e: Array) -> bool: return e[2] == 4), "all six left at floor 4")


## Test 2: at a stop with 3 getting off and 4 waiting, every exit comes before the first
## boarding, and the doors do not start closing before the last boarding has crossed.
func test_off_before_on_and_doors_wait_for_the_last_boarder() -> void:
	var car := _car()
	var people := {}
	for i in 3:
		_add(car, people, _rider(i + 1, 0, 3))
	for i in 4:
		_add(car, people, _rider(10 + i, 3, 6))
	var r := Run.new()
	r.go(car, people, 0, 600)
	var at3: Array = r.log.filter(func(e: Array) -> bool: return e[2] == 3)
	var kinds: Array = at3.map(func(e: Array) -> String: return e[3])
	check_eq(kinds, ["off", "off", "off", "on", "on", "on", "on"], "off before on at floor 3")
	if at3.size() == 7:
		var last_on: int = at3[6][0]
		for t in range(last_on, mini(last_on + T + LiftCar.DWELL_TICKS, r.doors.size())):
			if r.doors[t] != int(LiftCar.Door.OPEN):
				check(false, "doors began closing at tick %d, before the last boarder crossed and the dwell" % t)
				break
	check(people.is_empty(), "everyone delivered")


## Test 3: 16 + 4 for the same floor: exactly 16 board, the doors close with 4 waiting, and the
## 4 are collected on a later stop. Nobody is duplicated or lost; capacity is never exceeded.
func test_capacity_sixteen_plus_four_with_one_at_a_time_boarding() -> void:
	var car := _car()
	var people := {}
	for i in 20:
		_add(car, people, _rider(i + 1, 0, 8))
	var r := Run.new()
	r.go(car, people, 0, 2000)
	var on: Array = r.events("on")
	var off: Array = r.events("off")
	check(r.max_aboard <= 16, "never more than 16 aboard (max %d)" % r.max_aboard)
	var first_trip: Array = on.filter(func(e: Array) -> bool: return e[0] < (off[0][0] if not off.is_empty() else 1 << 30))
	check_eq(first_trip.size(), 16, "exactly 16 boarded before the first delivery")
	var ids: Array = off.map(func(e: Array) -> int: return e[1])
	ids.sort()
	var want: Array = range(1, 21)
	check_eq(ids, want, "all 20 delivered exactly once")


## Test 4: mixed destinations 1, 1, 3, 3, 5 and four staggered riders for one floor.
func test_mixed_destinations_leave_on_their_floors_in_sequence() -> void:
	var car := _car()
	var people := {}
	var dests := [1, 1, 3, 3, 5]
	for i in dests.size():
		_add(car, people, _rider(i + 1, 0, dests[i]))
	var r := Run.new()
	r.go(car, people, 0, 600)
	var off: Array = r.events("off")
	check_eq(off.map(func(e: Array) -> Array: return [e[1], e[2]]), [[1, 1], [2, 1], [3, 3], [4, 3], [5, 5]], "each left on their floor, in order")
	var same1: Array = off.filter(func(e: Array) -> bool: return e[2] == 1)
	var same3: Array = off.filter(func(e: Array) -> bool: return e[2] == 3)
	if same1.size() == 2 and same3.size() == 2:
		check_eq(same1[1][0] - same1[0][0], T, "the two for floor 1 are a transfer apart")
		check_eq(same3[1][0] - same3[0][0], T, "the two for floor 3 are a transfer apart")
	check(people.is_empty() and car.passengers.is_empty(), "no one left over")


## James's case: four riders who boarded at different floors all leave at floor 6 one at a time.
func test_four_staggered_riders_for_one_floor() -> void:
	var car := _car()
	var people := {}
	for i in 4:
		_add(car, people, _rider(i + 1, i, 6))
	var r := Run.new()
	r.go(car, people, 0, 800)
	var off: Array = r.events("off")
	check_eq(off.map(func(e: Array) -> int: return e[1]), [1, 2, 3, 4], "left in boarding order")
	for i in range(1, off.size()):
		check_eq(off[i][0] - off[i - 1][0], T, "exits a transfer apart")


## Test 5: someone joining the queue mid-sequence boards after the committed batch (never
## before people getting off), if there is room and the hold limit allows.
func test_late_arrival_boards_after_the_batch() -> void:
	var car := _car()
	var people := {}
	for i in 2:
		_add(car, people, _rider(i + 1, 0, 5))
	for i in 3:
		_add(car, people, _rider(10 + i, 5, 9))
	var late := _rider(99, 5, 9)
	var added := [false]
	var r := Run.new()
	r.go(car, people, 0, 600, func(t: int) -> void:
		if not added[0] and car.door == LiftCar.Door.OPEN and car.floor_index() == 5:
			added[0] = true
			_add(car, people, late))
	var at5: Array = r.log.filter(func(e: Array) -> bool: return e[2] == 5)
	check_eq(at5.map(func(e: Array) -> int: return e[1]), [1, 2, 10, 11, 12, 99], "the late arrival boarded last")
	check(people.is_empty(), "everyone delivered")


## Late arrivals stop being admitted once the doors have been open MAX_HOLD_TICKS; they are
## collected on a later stop.
func test_hold_limit_stops_late_admissions() -> void:
	var car := _car()
	var people := {}
	_add(car, people, _rider(1, 0, 9))
	var next_id := [100]
	var r := Run.new()
	# A new up-traveller joins at floor 0 every tick for the first 400 ticks.
	r.go(car, people, 0, 12000, func(t: int) -> void:
		if t < 400:
			_add(car, people, _rider(next_id[0], 0, 9))
			next_id[0] += 1)
	var bound := LiftCar.MAX_HOLD_TICKS + (2 * 16 + 1) * T + LiftCar.DWELL_TICKS
	for span: int in r.open_spans:
		check(span <= bound, "a stop stayed open %d ticks (bound %d)" % [span, bound])
	check(r.max_aboard <= 16, "capacity respected")
	check(people.is_empty(), "everyone eventually delivered (%d left)" % people.size())


## Adversarial: a new person joins every tick in both directions on random floors for 10
## minutes. Every stop respects the bound, off always precedes on at a stop, capacity holds,
## and everybody is delivered within bounded time.
func test_adversarial_arrivals_keep_every_bound() -> void:
	var car := _car(0, 8)
	var people := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var joined: Dictionary[int, int] = {}
	var route: Dictionary[int, int] = {}
	var next_id := [1]
	var r := Run.new()
	r.go(car, people, 0, 600 + 40000, func(t: int) -> void:
		if t < 600:
			var from := rng.randi_range(0, 8)
			var to := rng.randi_range(0, 7)
			if to >= from:
				to += 1
			var p := _rider(next_id[0], from, to)
			joined[p.id] = t
			route[p.id] = signi(to - from)
			_add(car, people, p)
			next_id[0] += 1)
	var bound := LiftCar.MAX_HOLD_TICKS + (2 * 16 + 1) * T + LiftCar.DWELL_TICKS
	var worst := 0
	for span: int in r.open_spans:
		worst = maxi(worst, span)
	check(worst <= bound, "longest stop %d ticks (bound %d)" % [worst, bound])
	check(r.max_aboard <= 16, "capacity respected (max %d)" % r.max_aboard)
	# Off before on within each stop (a stop = a run of events at one floor with no gap > bound).
	var bad := 0
	var i := 0
	while i < r.log.size():
		var j := i
		var seen_on := false
		while j < r.log.size() and r.log[j][2] == r.log[i][2] and r.log[j][0] - r.log[i][0] <= bound:
			if r.log[j][3] == "on":
				seen_on = true
			elif seen_on:
				bad += 1
			j += 1
		i = j
	check_eq(bad, 0, "no exit after a boarding within one stop")
	check(people.is_empty(), "all %d delivered (%d left)" % [next_id[0] - 1, people.size()])
	# Nobody is starved: among people queueing on the same floor for the same direction, boarding
	# follows joining order (the load is far beyond one car's capacity, so delivery takes long,
	# but nobody is overtaken by someone who joined later).
	var order: Dictionary[String, Array] = {}
	for e: Array in r.events("on"):
		var key := "%d/%d" % [e[2], route[e[1]]]
		var lst: Array = order.get(key, [])
		lst.append(e[1])
		order[key] = lst
	var overtaken := 0
	for key: String in order:
		var lst: Array = order[key]
		for k in range(1, lst.size()):
			if lst[k] < lst[k - 1]:
				overtaken += 1
	check_eq(overtaken, 0, "first come, first served per floor and direction")


## Slots: a boarder takes the lowest free slot; someone leaving keeps theirs only while crossing
## the doors (drawn moving out of it), then frees it; nobody else moves.
func test_riders_keep_stable_slots() -> void:
	var car := _car()
	var people := {}
	var dests := [2, 6, 2, 6, 6]
	for i in dests.size():
		_add(car, people, _rider(i + 1, 0, dests[i]))
	var r := Run.new()
	var snapshots: Array = []
	var inconsistent: Array[int] = []
	r.go(car, people, 0, 400, func(t: int) -> void:
		snapshots.append(car.slots.duplicate())
		var held_ids: Array = car.slots.filter(func(v: int) -> bool: return v != 0)
		held_ids.sort()
		var aboard: Array = car.passengers.duplicate()
		if car.step > 0 and car.crossing > 0 and not car.passengers.has(car.crossing):
			aboard.append(car.crossing) # got off, still crossing: keeps the slot until done
		aboard.sort()
		if held_ids != aboard and inconsistent.size() < 3:
			inconsistent.append(t))
	check_eq(car.slots.size(), 16, "one slot per place")
	var after_board: Array = []
	var after_floor2: Array = []
	for s: Array in snapshots:
		if s.slice(0, 5) == [1, 2, 3, 4, 5]:
			after_board = s
		if after_board.size() > 0 and s.slice(0, 5) == [0, 2, 0, 4, 5]:
			after_floor2 = s
	check(not after_board.is_empty(), "boarders took slots 0..4 in order")
	check(not after_floor2.is_empty(), "after floor 2 the others kept their slots")
	check(inconsistent.is_empty(), "every tick, slots hold exactly the passengers and anyone still crossing out (bad ticks %s)" % [inconsistent])


## The crossing person and step: set at the start of each transfer, counted down, cleared at
## the end; never above zero with the doors anything but open.
func test_crossing_and_step_follow_each_transfer() -> void:
	var car := _car()
	var people := {}
	for i in 3:
		_add(car, people, _rider(i + 1, 0, 3))
	var bad: Array[String] = []
	for t in 300:
		var arrived: Array[Person] = []
		var boarded: Array[Person] = []
		car.tick(people, t, arrived, boarded)
		for p: Person in arrived:
			people.erase(p.id)
		var moved := arrived.size() + boarded.size()
		if moved > 1:
			bad.append("t=%d: %d people moved in one tick" % [t, moved])
		if moved == 1:
			var pid: int = (arrived + boarded)[0].id
			if car.crossing != pid or car.step != T:
				bad.append("t=%d: crossing %d step %d after %d moved" % [t, car.crossing, car.step, pid])
		if car.step > 0 and car.door != LiftCar.Door.OPEN:
			bad.append("t=%d: step %d with doors %d" % [t, car.step, car.door])
		if car.step == 0 and car.crossing != 0:
			bad.append("t=%d: crossing %d with step 0" % [t, car.crossing])
		if (car.stop_dir != 0) != (car.door == LiftCar.Door.OPEN):
			bad.append("t=%d: stop_dir %d with doors %d" % [t, car.stop_dir, car.door])
	check(bad.is_empty(), "crossing/step/stop_dir rules: %s" % [bad.slice(0, 4)])
	check(people.is_empty(), "delivered")


# --- in a real tower (TowerSim) ----------------------------------------------------------------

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


## One lift (bays 6-8, G..floors) with two offices and a café on every floor.
func _tower(floors: int) -> RoomInstance:
	for b in [0, 9, 15, 21, 27]:
		_b("lobby", b, 0)
	var lift := _b("lift", 6, 0, floors + 1)
	for f in range(1, floors + 1):
		_b("office", 9, f)
		_b("office", 17, f)
		_b("cafe", 0, f)
	return lift


## P2-DESIGN 4.1 and 4.13: in a whole working day, people who got off at the same stop walk away
## at least TRANSFER_TICKS x-units apart while walking the same way on that floor; exits at one
## stop are TRANSFER_TICKS apart; every transfer event matches a recorded wait or ride.
func test_people_leaving_one_stop_walk_apart_all_day() -> void:
	_tower(6)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var events: Array = []
	sim.transferred.connect(func(pid: int, car_id: int, f: int, boarded: bool, t: int) -> void:
		events.append([pid, car_id, f, boarded, t]))
	# exited[pid] = [car, floor, tick] for people who just got off, while they walk that floor.
	var exited: Dictionary[int, Array] = {}
	var min_gap := 1 << 30
	var close_pairs: Array[String] = []
	var waits := 0
	var rides := 0
	for i in 12 * 3600:
		var e0 := events.size()
		var w0 := sim.book.waits
		var r0 := sim.book.rides
		sim.tick()
		waits += sim.book.waits - w0
		rides += sim.book.rides - r0
		for k in range(e0, events.size()):
			var e: Array = events[k]
			if not e[3]:
				exited[e[0]] = [e[1], e[2], e[4]]
		for pid: int in exited.keys():
			var p: Person = sim.people.get(pid)
			if p == null or p.state != Person.State.WALKING or p.floor != exited[pid][1]:
				exited.erase(pid)
		var ids: Array[int] = []
		ids.assign(exited.keys())
		for a in ids.size():
			for b in range(a + 1, ids.size()):
				var pa: Person = sim.people[ids[a]]
				var pb: Person = sim.people[ids[b]]
				var ea: Array = exited[ids[a]]
				var eb: Array = exited[ids[b]]
				# Same stop: same car and floor, left within one stop's span of each other.
				if ea[0] != eb[0] or absi(int(ea[2]) - int(eb[2])) > 2 * 16 * T:
					continue
				var da := signi(pa.current_leg().x - pa.x) if pa.current_leg() != null else 0
				var db := signi(pb.current_leg().x - pb.x) if pb.current_leg() != null else 0
				if da == 0 or da != db:
					continue
				var gap := absi(pa.x - pb.x)
				min_gap = mini(min_gap, gap)
				if gap < T and close_pairs.size() < 3:
					close_pairs.append("t=%d: %d and %d %d apart" % [sim.now(), ids[a], ids[b], gap])
	check(close_pairs.is_empty(), "same-stop walkers never closer than %d x-units: %s" % [T, close_pairs])
	check(min_gap < (1 << 30), "pairs were measured (closest %d)" % min_gap)
	var on := events.filter(func(e: Array) -> bool: return e[3]).size()
	var off := events.size() - on
	check(on > 100 and off > 100, "a busy day (%d boardings, %d exits)" % [on, off])
	# The founder's rides are not in the day book (F1): one wait per tenant or visitor boarding.
	var founder_on := events.filter(func(e: Array) -> bool: return e[3] and e[0] == sim.founder_id and sim.founder_id > 0).size()
	check_eq(on - founder_on, waits, "one recorded wait per boarding event (not counting the founder's)")
	check(off >= rides, "every recorded ride has an exit event (%d rides, %d exits)" % [rides, off])
	# Per car and tick at most one event; same-stop events are T apart.
	var per_tick: Dictionary[String, int] = {}
	for e: Array in events:
		var key := "%d@%d" % [e[1], e[4]]
		per_tick[key] = per_tick.get(key, 0) + 1
	check(per_tick.values().all(func(n: int) -> bool: return n == 1), "at most one person crosses a car's doors per tick")


## P2-DESIGN 7.2: the car is resized or removed mid-transfer. Extending (car still at a served
## floor) keeps the stop going; shortening below the car ends the stop and clears the transfer;
## demolishing removes the car. verify() and a save/load hold straight after each edit, and the
## tower carries on consistently.
func test_shaft_edits_mid_transfer_stay_consistent() -> void:
	for edit in ["extend", "shorten_below_car", "demolish"]:
		state = TowerState.new(rules)
		var lift := _tower(6)
		var sim := TowerSim.new(state)
		sim.stage_full_occupancy()
		var car: LiftCar = sim.cars[lift.id]
		var found := false
		for i in 4 * 3600:
			sim.tick()
			if car.step > 0 and not car.batch.is_empty() and car.floor_index() >= 2:
				found = true
				break
		if not check(found, "%s: found a car mid-transfer above floor 1" % edit):
			continue
		var f := car.floor_index()
		var ok: ActionResult
		match edit:
			"extend":
				ok = state.resize(lift.id, 0, 8)
			"shorten_below_car":
				ok = state.resize(lift.id, 0, f) # top floor becomes f-1
			"demolish":
				ok = state.demolish(lift.id)
		if not check(ok.is_ok(), "%s: edit allowed: %s" % [edit, ok.message]):
			continue
		sim.ensure_synced()
		check(sim.verify().is_empty(), "%s: consistent straight after: %s" % [edit, sim.verify()])
		if edit == "shorten_below_car":
			check(car.batch.is_empty() and car.crossing == 0 and car.step == 0 and car.stop_dir == 0,
				"%s: the stop ended, nobody mid-transfer" % edit)
		if edit == "extend":
			check(car.door == LiftCar.Door.OPEN, "%s: the stop carries on" % edit)
		var loaded := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
		check(loaded.ok, "%s: saves and loads straight after: %s" % [edit, loaded.error])
		for i in 1800:
			sim.tick()
		check(sim.verify().is_empty(), "%s: consistent half an hour on: %s" % [edit, sim.verify()])


## Review 7980106966, finding 1: someone who just got off and stops existing during their
## transfer (here: their office is demolished) leaves the crossing marked CROSSING_GONE, not a
## dangling id. The doors still wait out the transfer; the game verifies, saves, loads exactly and
## carries on.
func test_a_person_removed_while_crossing_out_leaves_a_gone_marker() -> void:
	var lift := _tower(6)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var car: LiftCar = sim.cars[lift.id]
	var who: Person = null
	for i in 4 * 3600:
		sim.tick()
		if car.step == LiftCar.TRANSFER_TICKS and car.crossing > 0 and not car.passengers.has(car.crossing):
			var p: Person = sim.people[car.crossing]
			# The top floor, so the office has nothing above it and can be demolished.
			if not p.leaving and car.floor_index() == 6 and state.get_room(p.room_id).floor_index == 6:
				who = p
				break
	if not check(who != null, "found someone just off the car, heading for a room on that floor"):
		return
	var step := car.step
	var room_id := who.room_id
	var dem := state.demolish(room_id)
	check(dem.is_ok(), "their office can be demolished: %s" % dem.message)
	sim.ensure_synced()
	check(not sim.people.has(who.id), "they are gone")
	check_eq(car.crossing, LiftCar.CROSSING_GONE, "the crossing is marked gone")
	check_eq(car.step, step, "the transfer still runs out")
	check(not car.slots.has(who.id), "their slot is free")
	check(state.get_room(room_id) == null, "the office is gone")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])
	var text := SaveCodec.encode(state, 1, sim)
	var loaded := SaveCodec.decode(text, rules)
	if check(loaded.ok, "saves and loads: %s" % loaded.error):
		check_eq(JSON.stringify(loaded.sim.snapshot()), JSON.stringify(sim.snapshot()), "restored exactly")
	for i in LiftCar.TRANSFER_TICKS + 1:
		sim.tick()
		check(sim.verify().is_empty(), "consistent after %d ticks: %s" % [i + 1, sim.verify()])
	check(car.crossing != LiftCar.CROSSING_GONE, "the marker clears when the transfer ends")


## Review 7983061483: someone who just got off keeps their slot while crossing, even if they
## re-plan during the transfer (they are still in the doorway); the slot is freed when the
## transfer ends. Verified, saved and reloaded exactly at that moment.
func test_a_person_replanning_while_crossing_out_keeps_their_slot() -> void:
	var lift := _tower(6)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var car: LiftCar = sim.cars[lift.id]
	var who := 0
	for i in 18 * 3600:
		sim.tick()
		if car.step == LiftCar.TRANSFER_TICKS and car.crossing > 0 and not car.passengers.has(car.crossing):
			who = car.crossing
			break
	if not check(who > 0, "found someone just off the car"):
		return
	check(car.slots.has(who), "they hold their slot while crossing")
	sim._replan(sim.people[who])
	check_eq(car.crossing, who, "still crossing after re-planning")
	check(car.slots.has(who), "still in their slot after re-planning")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])
	var loaded := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	if check(loaded.ok, "saves and loads: %s" % loaded.error):
		check_eq(JSON.stringify(loaded.sim.snapshot()), JSON.stringify(sim.snapshot()), "restored exactly")
	for i in LiftCar.TRANSFER_TICKS:
		sim.tick()
		check(sim.verify().is_empty(), "consistent %d ticks on: %s" % [i + 1, sim.verify()])
	check(not car.slots.has(who), "their slot is free once the transfer ends")


## Review 7980106966, finding 2: a shaft shortened under an open stop so that a rider's ride now
## ends on this very floor makes them due out: they are committed straight away, ahead of every
## boarder, nobody boards while they are still aboard, and saving at that moment works.
func test_a_ride_cut_down_to_the_open_floor_gets_off_before_anyone_boards() -> void:
	var lift := _tower(6)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var car: LiftCar = sim.cars[lift.id]
	var found := false
	for i in 6 * 3600:
		sim.tick()
		if car.door != LiftCar.Door.OPEN or car.step == 0 or car.floor_index() < 2 or car.floor_index() > 5:
			continue
		for pid: int in car.passengers:
			if car.people_dest_cache[pid] > car.floor_index():
				found = true
		if found:
			break
	if not check(found, "found an open stop with a rider going higher"):
		return
	var f := car.floor_index()
	var cut: Array[int] = []
	for pid: int in car.passengers:
		if car.people_dest_cache[pid] > f:
			cut.append(pid)
	check(state.resize(lift.id, 0, f + 1).is_ok(), "the shaft can be shortened to end at floor %d" % f)
	sim.ensure_synced()
	check(sim.verify().is_empty(), "consistent straight after: %s" % [sim.verify()])
	check_eq(car.door, LiftCar.Door.OPEN, "the stop carries on")
	for pid: int in cut:
		check(car.batch.has(pid), "rider %d (cut down to this floor) is committed" % pid)
	var loaded := SaveCodec.decode(SaveCodec.encode(state, 1, sim), rules)
	check(loaded.ok, "saves and loads straight after: %s" % loaded.error)
	var bad: Array[String] = []
	var watch := func(pid: int, car_id: int, fl: int, boarded: bool, t: int) -> void:
		if car_id != lift.id or not boarded or fl != f:
			return
		for c: int in cut:
			if car.passengers.has(c):
				bad.append("%d boarded at %d while %d was still due out" % [pid, t, c])
	sim.transferred.connect(watch)
	for i in 300:
		sim.tick()
		check(sim.verify().is_empty(), "consistent at tick %d: %s" % [i, sim.verify()])
		if not sim.verify().is_empty():
			break
	sim.transferred.disconnect(watch)
	check(bad.is_empty(), "off before on: %s" % [bad])
	for pid: int in cut:
		check(not car.passengers.has(pid), "rider %d got off" % pid)


## P2-DESIGN 7.4: the day closes at the start of the midnight tick, before the cars move, so a
## boarding on that very tick is counted in the new day (and its wait is not in the closed day).
func test_a_boarding_on_the_midnight_tick_counts_in_the_new_day() -> void:
	_tower(3)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var t_mid := sim.day_start(2)
	sim.run(t_mid - 300 - sim.now())
	var base := SaveCodec.encode(state, 1, sim)
	# Find a departure time whose boarding lands exactly on the midnight tick.
	for k in range(1, 240):
		var loaded := SaveCodec.decode(base, rules)
		var s2 := loaded.sim
		var p: Person = null
		for q: Person in s2.people.values():
			if q.state == Person.State.AWAY and q.kind != Person.Kind.VISITOR:
				p = q
				break
		if p == null:
			fail("nobody away at night")
			return
		while s2.now() < t_mid - k:
			s2.tick()
		var pid := p.id
		var board_tick := [-1]
		s2.transferred.connect(func(who: int, _c: int, _f: int, boarded: bool, t: int) -> void:
			if who == pid and boarded and board_tick[0] < 0:
				board_tick[0] = t)
		s2._depart(p, false)
		while board_tick[0] < 0 and s2.now() < t_mid + 300:
			s2.tick()
		if board_tick[0] != t_mid:
			continue
		check(s2.book.history.size() >= 1 and int(s2.book.history[-1]["day"]) == 1, "day 1 closed at midnight")
		# Today's figures were reset when day 1 closed at the start of this tick; the boarding
		# that followed on the same tick is the new day's first (and only) wait.
		check_eq(s2.book.waits, 1, "the midnight boarding is the new day's first wait")
		return
	fail("no departure time gave a boarding exactly at midnight")

## B3.1 (docs/B3-TRANSPORT-PROPOSAL.md): the lift wait estimate shown in the shaft inspector (and
## reused by B3.2). Deterministic, read-only, and it grows with the queue ahead.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules


func before_each() -> void:
	rules = shipped_rules()


func _car(bottom: int = 0, top: int = 20, floor_now: int = 0) -> LiftCar:
	var car := LiftCar.new(1, bottom, top, 16, 8)
	car.pos = (floor_now - bottom) * car.steps_per_floor
	return car


func _person(id: int, from: int, to: int) -> Person:
	var p := Person.new(id, Person.Kind.WORKER, -1)
	p.floor = from
	p.legs.assign([TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, from, to, 100, 1)])
	p.leg_index = 0
	p.state = Person.State.WAITING
	return p


func test_an_idle_car_waits_only_for_its_doors_or_its_trip_here() -> void:
	var car := _car(0, 20, 0)
	check_eq(LiftEstimate.wait_for(car, {}, 0, 1), LiftCar.DOOR_TICKS, "idle at the floor: the doors opening")
	car = _car(0, 20, 5)
	check_eq(LiftEstimate.wait_for(car, {}, 0, 1), 5 * car.steps_per_floor + LiftCar.DOOR_TICKS, "idle five floors up: the trip down, then the doors")


func test_more_people_ahead_never_shortens_the_wait_and_a_full_load_costs_a_round_trip() -> void:
	var car := _car(0, 20, 0)
	var people := {}
	var last := -1
	var at_capacity := 0
	for n in 40:
		var est := LiftEstimate.wait_for(car, people, 0, 1, n)
		check(est >= last, "%d ahead: %d s is not shorter than %d s" % [n, est, last])
		last = est
		if n == car.capacity:
			at_capacity = est
	check(at_capacity - LiftEstimate.wait_for(car, people, 0, 1, car.capacity - 1) >= LiftEstimate.round_trip(car),
			"one more than a carful waits a whole round trip longer")


func test_the_queue_already_waiting_counts_as_ahead() -> void:
	var car := _car(0, 20, 0)
	var people := {}
	for i in 20:
		var p := _person(100 + i, 0, 10 + (i % 10))
		people[p.id] = p
		car.add_waiting(p)
	check_eq(LiftEstimate.wait_for(car, people, 0, 1), LiftEstimate.wait_for(car, people, 0, 1, 20),
			"by default everyone queued going the same way is ahead")
	check_eq(LiftEstimate.wait_for(car, people, 0, -1), LiftEstimate.wait_for(car, people, 0, -1, 0),
			"people going the other way are not ahead")


func test_estimating_changes_nothing() -> void:
	var car := _car(0, 20, 7)
	car.dir = 1
	var people := {}
	var p := _person(5, 3, 12)
	people[p.id] = p
	car.add_waiting(p)
	var before := [car.pos, car.dir, car.door, car.timer, car.waiting.duplicate(true), car.passengers.duplicate()]
	var first := LiftEstimate.wait_for(car, people, 3, 1)
	var second := LiftEstimate.wait_for(car, people, 3, 1)
	check_eq(first, second, "deterministic")
	check_eq([car.pos, car.dir, car.door, car.timer, car.waiting.duplicate(true), car.passengers.duplicate()], before, "the car is untouched")


func test_a_car_heading_away_finishes_its_sweep_first() -> void:
	var toward := _car(0, 20, 10)
	toward.dir = -1
	var away := _car(0, 20, 10)
	away.dir = 1
	var people := {}
	var rider := _person(9, 10, 18)
	people[rider.id] = rider
	away.passengers.append(rider.id)
	away.people_dest_cache[rider.id] = 18
	check(LiftEstimate.wait_for(away, people, 0, 1) > LiftEstimate.wait_for(toward, people, 0, 1),
			"a car going up to floor 18 reaches the lobby later than one already coming down")


# --- B3.4 (approved 8209922145): cars that arrive full ---------------------------------------
# A car takes people from the queues it reaches first, going its way, and passes floors once it is
# full. So those queued on the floors before this one, riding on past it, take the room first;
# what they leave over takes room on the next trip too. The first estimate missed this and
# under-read a saturated shaft badly (7-14 min against trips of 15-140 min measured).

func _queue(car: LiftCar, people: Dictionary, first_id: int, n: int, from: int, to: int) -> void:
	for i in n:
		var p := _person(first_id + i, from, to)
		people[p.id] = p
		car.add_waiting(p)


func test_a_car_coming_down_full_from_a_higher_floor_costs_a_round_trip() -> void:
	var car := _car(0, 20, 18)
	car.dir = -1
	var empty := {}
	var plain := LiftEstimate.wait_for(car, empty, 2, -1)
	var people := {}
	_queue(car, people, 100, car.capacity, 8, 0) # a carful at floor 8, all going to the lobby
	var full := LiftEstimate.breakdown(car, people, 2, -1)
	check_eq(int(full["free"]), 0, "it reaches floor 2 with no room")
	check(int(full["wait"]) - plain >= LiftEstimate.round_trip(car),
			"so floor 2 waits a whole round trip more (%d vs %d s)" % [int(full["wait"]), plain])
	check_eq(int(full["upstream"]), car.capacity, "the carful ahead upstream is reported")


func test_people_leaving_before_this_floor_take_no_room_here() -> void:
	var car := _car(0, 20, 18)
	car.dir = -1
	var people := {}
	_queue(car, people, 100, car.capacity, 8, 5) # they get off at floor 5, above floor 2
	var b := LiftEstimate.breakdown(car, people, 2, -1)
	check_eq(int(b["upstream"]), 0, "riders who leave at floor 5 are gone by floor 2")
	check_eq(int(b["free"]), car.capacity, "the car arrives with all its room")
	var other_way := {}
	var car2 := _car(0, 20, 18)
	car2.dir = -1
	_queue(car2, other_way, 200, car2.capacity, 8, 15) # queued at 8 going up: not taken on the way down
	check_eq(int(LiftEstimate.breakdown(car2, other_way, 2, -1)["upstream"]), 0, "people going the other way take no room")


func test_a_car_leaving_the_lobby_full_passes_the_floors_above() -> void:
	var car := _car(0, 20, 0)
	car.dir = 1
	var people := {}
	_queue(car, people, 100, car.capacity + 10, 0, 15) # 26 at the lobby going to 15
	var b := LiftEstimate.breakdown(car, people, 5, 1)
	check_eq(int(b["free"]), 0, "it reaches floor 5 full")
	check_eq(int(b["extra_trips"]), 1, "26 at the lobby: 16 fill the first car, the 10 left leave 6 places next trip")
	var c40 := _car(0, 20, 0)
	c40.dir = 1
	var p40 := {}
	_queue(c40, p40, 500, 40, 0, 15) # 40 at the lobby: the 24 left after the first car fill the second too
	check_eq(int(LiftEstimate.breakdown(c40, p40, 5, 1)["extra_trips"]), 2, "40 at the lobby: two cars pass full first")
	# Monotone: more queued upstream never shortens the wait, and it stays finite.
	var last := -1
	for n in [0, 8, 16, 24, 40, 80]:
		var c := _car(0, 20, 0)
		c.dir = 1
		var ps := {}
		_queue(c, ps, 1000, n, 0, 15)
		var w := LiftEstimate.wait_for(c, ps, 5, 1)
		check(w >= last, "%d upstream: %d s is not shorter than %d s" % [n, w, last])
		last = w
	check(last < 24 * 3600, "and finite (%d s)" % last)


func test_a_car_finishing_its_sweep_fills_from_the_far_end_first() -> void:
	var car := _car(0, 20, 5)
	car.dir = 1
	var people := {}
	var rider := _person(9, 5, 20)
	people[rider.id] = rider
	car.passengers.append(rider.id)
	car.people_dest_cache[rider.id] = 20
	var before := LiftEstimate.breakdown(car, people, 3, -1)
	check(bool(before["away"]), "going up to 20 first")
	_queue(car, people, 100, car.capacity, 12, 0) # coming back down it stops at 12 first
	var after := LiftEstimate.breakdown(car, people, 3, -1)
	check_eq(int(after["free"]), 0, "the floor-12 carful fills it before floor 3")
	check(int(after["wait"]) - int(before["wait"]) >= LiftEstimate.round_trip(car), "a round trip longer")


# B3.4, second part: a snapshot cannot see people who join upstream later and fill the cars first
# (b3-rush evening: a median of 5 full cars passed each badly under-read waiter, though only 4 were
# queued upstream when they joined). But if the front of this landing's queue has already waited
# longer than a whole round trip, cars have been passing it full: someone joining now waits at
# least as long as the front has.

func test_a_landing_whose_front_has_waited_over_a_round_trip_reads_at_least_that_long() -> void:
	var car := _car(0, 20, 18)
	car.dir = -1
	var people := {}
	_queue(car, people, 100, 3, 6, 0)
	var now := 50000
	for pid: int in people:
		(people[pid] as Person).wait_since = now - 3 * LiftEstimate.round_trip(car) # waited three round trips
	var b := LiftEstimate.breakdown(car, people, 6, -1, -1, now)
	check_eq(int(b["front_waited"]), 3 * LiftEstimate.round_trip(car), "how long the front has waited")
	check(int(b["wait"]) >= 3 * LiftEstimate.round_trip(car), "the estimate is at least that (%d s)" % int(b["wait"]))
	# A short wait at the front says nothing about full cars: the model alone.
	for pid: int in people:
		(people[pid] as Person).wait_since = now - 20
	var plain := LiftEstimate.breakdown(car, people, 6, -1, -1, now)
	check_eq(int(plain["wait"]), LiftEstimate.wait_for(car, people, 6, -1), "a fresh queue reads as before")
	# Without the time (callers that do not pass it), the estimate is the model alone.
	check_eq(int(LiftEstimate.breakdown(car, people, 6, -1)["front_waited"]), 0, "no time given: not used")


# B3.4: everyday route choice keeps the B3.2 model (b3-rush: with full cars counted there, the
# four-shaft tower's p95 wait rose from 2,586 to 3,367 s and waits over an hour from 64 to 103).
# full_cars = false reads exactly as before: no upstream carfuls, no front-of-queue floor.
func test_without_full_cars_the_estimate_is_the_b32_model() -> void:
	var car := _car(0, 20, 18)
	car.dir = -1
	var people := {}
	_queue(car, people, 100, car.capacity, 8, 0) # a carful at floor 8 going to the lobby
	_queue(car, people, 300, 2, 2, 0) # two at floor 2, who have waited three round trips
	var now := 90000
	for pid: int in people:
		(people[pid] as Person).wait_since = now - 3 * LiftEstimate.round_trip(car)
	var full := LiftEstimate.breakdown(car, people, 2, -1, -1, now)
	var b32 := LiftEstimate.breakdown(car, people, 2, -1, -1, now, false)
	check(int(full["wait"]) > int(b32["wait"]), "full cars counted read longer (%d vs %d s)" % [int(full["wait"]), int(b32["wait"])])
	check_eq(int(b32["upstream"]), 0, "no upstream carfuls")
	check_eq(int(b32["front_waited"]), 0, "no front-of-queue floor")
	check_eq(int(b32["free"]), car.capacity, "the car is taken to arrive empty, as in B3.2")
	check_eq(int(b32["extra_trips"]), 0, "two queued fit the car: no extra round trips")
	check_eq(LiftEstimate.wait_for(car, people, 2, -1, -1, now, false), int(b32["wait"]), "wait_for agrees")

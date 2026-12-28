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

## TI2 timing (Shano's beta 9 playtest, James 8273331650): LiftCar.ticks_until_open_for predicts, without
## changing anything, how many ticks until the car's doors are open at a floor for a direction. It
## follows the car's own decision rule (plan_step_from), so the prediction equals what the car then
## really does, and it answers -1 whenever that is not certain (another stop first, leaving, or idle).
## Drawing uses it to start a queue head's turn back as the car arrives. Created By Shane BlackbuRn
extends TestCase


func _rider(id: int, from: int, to: int) -> Person:
	var p := Person.new(id, Person.Kind.VISITOR, 0)
	p.floor = from
	p.state = Person.State.WAITING
	p.legs = [TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, from, to, 0, 1)]
	return p


func _add(car: LiftCar, people: Dictionary, p: Person) -> void:
	people[p.id] = p
	car.add_waiting(p)


## Ticks the real car until its doors are open at `f` with stop direction `d` (the tick count), or -1
## if that has not happened within `limit` ticks.
func _actual(car: LiftCar, people: Dictionary, f: int, d: int, limit: int = 400) -> int:
	for t in range(1, limit + 1):
		var arrived: Array[Person] = []
		var boarded: Array[Person] = []
		car.tick(people, t, arrived, boarded)
		for p: Person in arrived:
			people.erase(p.id)
		if car.door == LiftCar.Door.OPEN and car.at_floor() and car.floor_index() == f and car.stop_dir == d:
			return t
	return -1


func test_a_car_coming_down_that_reverses_at_the_floor_is_predicted() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	car.pos = 6 * 2
	_add(car, people, _rider(1, 0, 5))
	var eta := car.ticks_until_open_for(people, 0, 1, 200)
	check(eta > 0, "predicted (%d)" % eta)
	check_eq(eta, _actual(car, people, 0, 1), "exactly when the doors really open for them")


func test_a_car_coming_down_to_drop_someone_that_then_takes_them_up_is_predicted() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	_add(car, people, _rider(1, 8, 2))
	_actual(car, people, 8, -1) # (boards at 8 going down to 2)
	for t in range(1, 200):
		var arrived: Array[Person] = []
		car.tick(people, t, arrived)
		if not car.at_floor():
			break
	_add(car, people, _rider(2, 2, 9))
	var eta := car.ticks_until_open_for(people, 2, 1, 200)
	check(eta > 0, "predicted: it opens heading down, then takes them up (%d)" % eta)
	check_eq(eta, _actual(car, people, 2, 1), "exactly when the doors really open for them")


func test_a_car_passing_on_its_way_is_predicted() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	_add(car, people, _rider(1, 0, 9))
	_actual(car, people, 0, 1) # (it boards at 0)
	_add(car, people, _rider(2, 4, 8))
	check_eq(car.ticks_until_open_for(people, 4, 1, 200), -1, "doors still open at 0 (dwell not certain): not yet")
	for t in range(1, 200):
		var arrived: Array[Person] = []
		car.tick(people, t, arrived)
		if not car.at_floor():
			break
	check(not car.at_floor() and car.dir == 1, "now heading up")
	var eta := car.ticks_until_open_for(people, 4, 1, 200)
	check(eta > 0, "predicted (%d)" % eta)
	check_eq(eta, _actual(car, people, 4, 1), "exactly when the doors really open for them")


func test_another_stop_first_or_the_wrong_direction_is_not_certain() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	_add(car, people, _rider(1, 0, 3))
	_actual(car, people, 0, 1)
	_add(car, people, _rider(2, 6, 9))
	check_eq(car.ticks_until_open_for(people, 6, 1, 400), -1, "a passenger leaves at 3 first: not certain")
	var c2 := LiftCar.new(1, 0, 10, 16, 2)
	var p2 := {}
	_add(c2, p2, _rider(1, 0, 9))
	_actual(c2, p2, 0, 1)
	_add(c2, p2, _rider(2, 5, 1))
	check_eq(c2.ticks_until_open_for(p2, 5, -1, 400), -1, "going up past someone waiting to go down: not this trip")
	var c3 := LiftCar.new(1, 0, 10, 16, 2)
	check_eq(c3.ticks_until_open_for({}, 3, 1, 400), -1, "idle with nobody waiting: never")


func test_a_car_closing_at_the_floor_that_reopens_for_a_late_arrival_is_predicted() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	_add(car, people, _rider(1, 3, 7))
	car.pos = 3 * 2
	# run until the doors start closing after boarding
	for t in range(1, 200):
		var arrived: Array[Person] = []
		car.tick(people, t, arrived)
		if car.door == LiftCar.Door.CLOSING:
			break
	check_eq(car.door, LiftCar.Door.CLOSING, "closing")
	_add(car, people, _rider(2, 3, 8))
	var eta := car.ticks_until_open_for(people, 3, 1, 200)
	check(eta > 0, "predicted (%d)" % eta)
	check_eq(eta, _actual(car, people, 3, 1), "exactly when the doors really reopen for them")


func test_doors_opening_or_open_at_the_floor() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	_add(car, people, _rider(1, 0, 5))
	var arrived: Array[Person] = []
	car.tick(people, 1, arrived)
	check_eq(car.door, LiftCar.Door.OPENING, "opening")
	check_eq(car.ticks_until_open_for(people, 0, 1, 200), car.timer, "the opening's remaining ticks")
	check_eq(car.ticks_until_open_for(people, 0, 1, 200), _actual(car, people, 0, 1), "which is exact")
	check_eq(car.ticks_until_open_for(people, 0, 1, 200), 0, "open for them: now")


func test_plan_step_is_plan_step_from_its_own_position() -> void:
	var car := LiftCar.new(1, 0, 10, 16, 2)
	var people := {}
	_add(car, people, _rider(1, 4, 9))
	_add(car, people, _rider(2, 7, 1))
	for q in [0, 4, 8, 14, 20]:
		for d in [-1, 0, 1]:
			car.pos = q
			car.dir = d
			check_eq(car.plan_step(people), car.plan_step_from(people, q, d), "identical at pos %d dir %d" % [q, d])

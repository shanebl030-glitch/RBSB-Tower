## B3.4 (approved 8209922145): the full-car wait estimate depends only on saved state (queues,
## cars, each person's wait_since), so a jammed tower saved in the middle of the lunch window, with
## cars passing full and the front of a queue waiting longer than a round trip, plays on exactly
## as if it had never been saved: the same lunch choices, the same boardings, the same end state.
## Uses the b3-rush tower with one shaft (~660 people), the tower B3.4 was measured on.
## Created By Shane BlackbuRn
extends TestCase

const Rush := preload("res://tools/b3_rush.gd")


func _tower(rules: GameRules) -> TowerSim:
	var state: TowerState = Rush.build(rules, [16] as Array[int])
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	return sim


## The longest front-of-queue wait over a round trip anywhere in the tower (0 if none).
func _longest_front(sim: TowerSim) -> int:
	var best := 0
	for car: LiftCar in sim.cars.values():
		for f: int in car.waiting:
			for dir in [1, -1]:
				var b := LiftEstimate.breakdown(car, sim.people, f, dir, -1, sim.now())
				best = maxi(best, int(b["front_waited"]))
	return best


func test_a_jammed_tower_saved_at_lunch_plays_on_exactly_as_if_never_saved() -> void:
	var rules := shipped_rules()
	var sim := _tower(rules)
	var day := SimClock.SECONDS_PER_DAY
	sim.run(posmod(12 * 3600 + 1800 - sim.now() % day, day)) # to 12:30
	var front := _longest_front(sim)
	check(front > 0, "cars are passing someone full: the front has waited %d s, over a round trip" % front)
	var text := SaveCodec.encode(sim.state, 1, sim)
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "loads: %s" % res.error)
	if res.sim == null:
		return
	res.sim.founder_visits = false # the test hook is not saved
	check_eq(_longest_front(res.sim), front, "the loaded game sees the same front-of-queue wait")
	var a := []
	var b := []
	var la := []
	var lb := []
	var sims: Array[TowerSim] = [sim, res.sim]
	var logs := [[a, la], [b, lb]]
	var hooks := []
	for i in 2:
		var s_: TowerSim = sims[i]
		var tl: Array = logs[i][0]
		var ll: Array = logs[i][1]
		var clock: Array = [0] # updated each tick; the lambdas must not hold the sim (a reference cycle)
		var on_tick := func(t: int) -> void: clock[0] = t
		var on_transfer := func(pid: int, car: int, fl: int, on: bool, t: int) -> void: tl.append([pid, car, fl, on, t])
		var on_lunch := func(pid: int, ev: int, room: int, why: int) -> void: ll.append([pid, ev, room, why, clock[0]])
		s_.ticked.connect(on_tick)
		s_.transferred.connect(on_transfer)
		s_.lunch_logged.connect(on_lunch)
		hooks.append([s_, on_tick, on_transfer, on_lunch])
	sim.run(2 * 3600) # to 14:30, the end of the lunch window
	res.sim.run(2 * 3600)
	for h: Array in hooks:
		(h[0] as TowerSim).ticked.disconnect(h[1])
		(h[0] as TowerSim).transferred.disconnect(h[2])
		(h[0] as TowerSim).lunch_logged.disconnect(h[3])
	check(a.size() > 100 and la.size() > 50, "the afternoon happens (%d transfers, %d lunch events)" % [a.size(), la.size()])
	check_eq(JSON.stringify(b), JSON.stringify(a), "the same boardings and exits, tick for tick")
	check_eq(JSON.stringify(lb), JSON.stringify(la), "the same lunch decisions, tick for tick")
	check_eq(SaveCodec.encode(res.sim.state, 1, res.sim).sha256_text(), SaveCodec.encode(sim.state, 1, sim).sha256_text(), "the same end state")
	check(sim.verify().is_empty() and res.sim.verify().is_empty(), "both consistent")


## Where it is used: the lunch café choice weighs a trip against Lunch.MAX_TRIP and counts the
## front-of-queue wait; everyday route choice does not (in b3-rush it made people hop between
## shafts: 426 landing switches became 624 on the four-shaft tower).
## (On the two-shaft b3-rush tower at 10:30 the lobby queues are still the morning's, about 1 h 50
## min at the front, longer than the full-car model reads.)
func test_only_the_lunch_choice_counts_how_long_the_front_has_waited() -> void:
	var state: TowerState = Rush.build(shipped_rules(), [16, 40] as Array[int])
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	var day := SimClock.SECONDS_PER_DAY
	sim.run(posmod(10 * 3600 + 1800 - sim.now() % day, day))
	var best := [0, 0, 0]
	var car: LiftCar = null
	for c: LiftCar in sim.cars.values():
		for f: int in c.waiting:
			for dir in [1, -1]:
				var fw := int(LiftEstimate.breakdown(c, sim.people, f, dir, -1, sim.now())["front_waited"])
				if fw > LiftEstimate.wait_for(c, sim.people, f, dir) and fw > best[0]:
					best = [fw, f, dir]
					car = c
	check(best[0] > 0, "a landing whose front has waited longer than the model alone reads")
	if best[0] == 0:
		return
	var to := clampi(best[1] + 3 * best[2], 0, 20)
	var lunch_fn: Callable = sim.live_wait_fn(true)
	var route_fn: Callable = sim.live_wait_fn()
	check(int(lunch_fn.call(car.lift_id, best[1], to)) >= best[0], "the lunch choice sees at least the front's wait")
	check_eq(int(route_fn.call(car.lift_id, best[1], to)), LiftEstimate.wait_for(car, sim.people, best[1], best[2]), "route choice: the model alone")
	check(int(route_fn.call(car.lift_id, best[1], to)) < best[0], "which reads less than the front has waited")

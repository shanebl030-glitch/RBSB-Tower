## B3.2 (docs/B3-TRANSPORT-PROPOSAL.md §3): load-aware lift choice. A route's lift legs are costed
## with the live wait estimate (LiftEstimate) instead of a fixed 60 s, when the trip is planned and
## once more on reaching the landing. There, a person switches only when another route is clearly
## better (TowerSim.SWITCH_MARGIN), at most once per lift leg: after switching they go to the new
## landing and join its queue, whatever it looks like by then. Deterministic.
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
## on floors 1–5, so the office at bays 0–7 on floor 5 is next to A and every floor is one run.
func _tower() -> void:
	for b in range(0, 48, 6):
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("lift", 9, 0, 10).is_ok(), "shaft A")
	check(state.build("lift", 33, 0, 10).is_ok(), "shaft B")
	for f in range(1, 6): # floors need support: offices on 1–5
		for b in range(0, 48, 8):
			check(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	sim = TowerSim.new(state)
	sim.founder_visits = false


func _shaft(bay: int) -> RoomInstance:
	return state.shaft_at(bay, 0)


## `n` visitors queued at shaft `bay` on the ground floor, going up to floor 5.
func _queue(bay: int, n: int) -> Array[int]:
	var lift := _shaft(bay)
	var car: LiftCar = sim.cars[lift.id]
	var ids: Array[int] = []
	for i in n:
		_next_id += 1
		var p := Person.new(_next_id, Person.Kind.VISITOR, 0)
		p.floor = 0
		p.state = Person.State.WAITING
		p.x = TransportNetwork.lift_x(lift)
		p.wait_since = sim.now()
		p.legs.assign([TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, 0, 5, p.x, lift.id)])
		sim.people[p.id] = p
		car.add_waiting(p)
		ids.append(p.id)
	return ids


func _clear_queue(ids: Array[int]) -> void:
	for pid: int in ids:
		for car: LiftCar in sim.cars.values():
			car.remove_person(pid)
		sim.people.erase(pid)


## The office at bays 0–7 on floor 5 (next to shaft A).
func _target() -> Array[Vector2i]:
	return [sim._room_point(state.base_at(0, 5).id)] as Array[Vector2i]


func _lift_of(route: TransportNetwork.Route) -> int:
	for l: TransportNetwork.Leg in route.legs:
		if l.kind == TransportNetwork.LegKind.LIFT:
			return l.link_id
	return -1


func test_with_no_queues_the_nearest_shaft_is_chosen_as_before() -> void:
	_tower()
	var route := sim.plan_route(sim.network.lobby_points, _target())
	check_eq(_lift_of(route), _shaft(9).id, "shaft A, beside the office")


func test_a_long_queue_sends_new_trips_to_the_other_shaft() -> void:
	_tower()
	_queue(9, 60)
	var route := sim.plan_route(sim.network.lobby_points, _target())
	check_eq(_lift_of(route), _shaft(33).id, "shaft B, with no queue, though the office is beside A")
	sim.load_aware_lifts = false
	var classic := sim.plan_route(sim.network.lobby_points, _target())
	check_eq(_lift_of(classic), _shaft(9).id, "the classic fixed estimate still picks A")


func test_planning_never_changes_the_simulation() -> void:
	_tower()
	_queue(9, 40)
	var before := JSON.stringify(sim.snapshot())
	sim.plan_route(sim.network.lobby_points, _target())
	check_eq(JSON.stringify(sim.snapshot()), before, "estimating and planning change nothing")


## A worker heading for the office next to A walks to A's landing (no queue when they set off);
## a crowd forms there meanwhile. On arrival they switch to B, once: when they reach B, A's crowd
## has gone and B has a queue, but they join B anyway.
func test_on_reaching_the_landing_a_person_switches_once_and_then_stays() -> void:
	_tower()
	sim.stage_full_occupancy()
	var p: Person = null
	for q: Person in sim.people.values(): # the office's first arrival of the day
		if q.room_id == state.base_at(0, 5).id and (p == null or q.next_tick < p.next_tick):
			p = q
	check(p != null, "a worker of the office beside A")
	var guard := 0
	while p.state == Person.State.AWAY and guard < 6 * 3600: # until they set off from the street
		sim.tick()
		guard += 1
	check_eq(p.state, Person.State.WALKING, "walking to the lift")
	check_eq(_lift_of_person(p), _shaft(9).id, "planned via A")
	var crowd := _queue(9, 60)
	guard = 0
	while p.state == Person.State.WALKING and p.current_leg().kind == TransportNetwork.LegKind.WALK \
			and _lift_of_person(p) == _shaft(9).id and guard < 2000:
		sim.tick()
		guard += 1
	check_eq(_lift_of_person(p), _shaft(33).id, "switched to B at A's landing")
	check(p.lift_rechosen, "and remembers it has re-chosen this leg")
	_clear_queue(crowd)
	var b_queue := _queue(33, 60)
	guard = 0
	while p.state == Person.State.WALKING and guard < 3000:
		sim.tick()
		guard += 1
	check_eq(p.state, Person.State.WAITING, "joined B's queue, though A is now empty")
	check_eq(_lift_of_person(p), _shaft(33).id, "still B")
	check(not p.lift_rechosen, "the re-choice is spent once the leg starts")
	_clear_queue(b_queue) # the test's stand-in crowd belongs to no room
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


func test_switching_needs_a_clear_margin() -> void:
	check(not TowerSim.clearly_better(1000, 1000 - TowerSim.SWITCH_MARGIN), "exactly the margin is not enough")
	check(TowerSim.clearly_better(1000, 1000 - TowerSim.SWITCH_MARGIN - 1), "beyond the margin switches")
	check(not TowerSim.clearly_better(1000, 1200), "a worse route never")


func test_live_route_costs_count_the_estimate_for_every_lift_leg() -> void:
	_tower()
	_queue(9, 60)
	var a := _shaft(9)
	var car: LiftCar = sim.cars[a.id]
	var here := Vector2i(0, TransportNetwork.lift_x(a))
	var legs: Array[TransportNetwork.Leg] = []
	legs.assign([TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, 0, 5, here.y, a.id)])
	var est := LiftEstimate.wait_for(car, sim.people, 0, 1)
	check_eq(sim.network.legs_cost(here, legs, 0, sim.live_wait_fn()),
			est + TransportNetwork.LIFT_DOOR_ESTIMATE + 5 * rules.get_type("lift").seconds_per_floor, "wait + doors + travel")
	check_eq(sim.network.legs_cost(here, legs, 0, Callable()),
			TransportNetwork.LIFT_WAIT_ESTIMATE + TransportNetwork.LIFT_DOOR_ESTIMATE + 5 * rules.get_type("lift").seconds_per_floor,
			"the fixed estimate without a live one")


func _lift_of_person(p: Person) -> int:
	for i in range(p.leg_index, p.legs.size()):
		if p.legs[i].kind == TransportNetwork.LegKind.LIFT:
			return p.legs[i].link_id
	return -1


## Regression (found by the b3-rush benchmark): with live waits, riding a shaft up to a floor
## where nobody waits to go down, then down again, could look cheaper than waiting to go down.
## A route never rides the same shaft twice in a row, and every route is well formed: each leg
## starts where the one before ended.
func test_a_route_never_rides_the_same_shaft_twice_in_a_row() -> void:
	_tower()
	var a := _shaft(9)
	var b := _shaft(33)
	# Going down from floor 5 at A looks terrible; going up from 5 and down from 9 look free.
	var fn := func(link: int, from_floor: int, to_floor: int) -> int:
		if link == a.id and from_floor == 5 and to_floor < 5:
			return 100000
		if link == b.id:
			return 100000
		return 0
	var from: Array[Vector2i] = [Vector2i(5, TransportNetwork.lift_x(a))]
	var route := sim.network.find_route(from, sim.network.lobby_points, fn)
	check(route != null, "a route to the street")
	var last_lift := -1
	var at := from[0]
	for l: TransportNetwork.Leg in route.legs:
		check_eq(l.floor, at.x, "leg %s starts on the floor the last one ended on" % [l.to_array()])
		if l.kind == TransportNetwork.LegKind.LIFT:
			check(l.link_id != last_lift, "no second ride on the same shaft straight after the first: %s" % [l.to_array()])
			last_lift = l.link_id
		else:
			last_lift = -1
		at = Vector2i(l.to_floor, l.x)
	check(sim.network.lobby_points.has(at), "it ends at a lobby entrance: %s" % at)

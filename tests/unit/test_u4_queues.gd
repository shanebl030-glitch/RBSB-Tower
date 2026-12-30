## U4b (docs/RETROFIT-PROPOSAL.md §7, Queues): each lift queue keeps today's rules (up on the left,
## down on the right, 34 px from the doors, 11 px a place) but is capped to its half of the space
## to the next core serving that floor, and to the edge of what is built on the floor. Anyone
## beyond the cap is counted in a "+N" at the end of that line: nobody is lost, nobody is drawn
## twice, and neighbouring queues never draw over each other.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules
var state: TowerState
var sim: TowerSim
var layer: SimLayer
var _next_id := 900000


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


func after_each() -> void:
	if layer != null:
		layer.free()
		layer = null


func _lobbies(from_bay: int, to_bay: int) -> void:
	var b := from_bay
	while b + 6 <= to_bay:
		check(state.build("lobby", b, 0).is_ok(), "lobby at %d" % b)
		b += 6


func _start() -> void:
	sim = TowerSim.new(state)
	layer = SimLayer.new()
	layer.state = state
	layer.sim = sim


## `n` people waiting at lift `lift_bay` on floor 0, going up (dir 1) or down (dir -1).
func _wait(lift_bay: int, n: int, dir: int) -> Array[int]:
	var lift := state.shaft_at(lift_bay, 0)
	var car: LiftCar = sim.cars[lift.id]
	var ids: Array[int] = []
	for i in n:
		_next_id += 1
		var p := Person.new(_next_id, Person.Kind.VISITOR, 0)
		p.floor = 0
		p.state = Person.State.WAITING
		p.x = TransportNetwork.lift_x(lift)
		p.wait_since = -100000 # long settled in their place
		p.legs = [TransportNetwork.Leg.new(TransportNetwork.LegKind.LIFT, 0, 1 if dir > 0 else -1, p.x, lift.id)]
		sim.people[p.id] = p
		car.add_waiting(p)
		ids.append(p.id)
	return ids


func _centre(bay: int) -> float:
	return SimLayer.x_to_world(TransportNetwork.lift_x(state.shaft_at(bay, 0)))


func test_queues_between_cores_three_bays_apart_stay_in_their_halves() -> void:
	_lobbies(0, 36)
	check(state.build("lift", 10, -1, 4).is_ok(), "lift A (bays 10-12)")
	check(state.build("lift", 16, -1, 4).is_ok(), "lift B (bays 16-18), 3 clear bays from A")
	_start()
	var a_down := _wait(10, 30, -1) # right of A, towards B
	var b_up := _wait(16, 30, 1) # left of B, towards A
	var mid := (_centre(10) + _centre(16)) * 0.5
	var pos := layer.people_layout()
	var drawn_a := 0
	var drawn_b := 0
	for pid: int in a_down:
		if pos.has(pid):
			drawn_a += 1
			check((pos[pid] as Vector2).x < mid - 4.0, "A's down queue stays left of the midpoint (%.1f < %.1f)" % [(pos[pid] as Vector2).x, mid])
	for pid: int in b_up:
		if pos.has(pid):
			drawn_b += 1
			check((pos[pid] as Vector2).x > mid + 4.0, "B's up queue stays right of the midpoint")
	check(drawn_a >= 4 and drawn_a < 30, "A's queue is capped (%d drawn)" % drawn_a)
	check(drawn_b >= 4 and drawn_b < 30, "B's queue is capped (%d drawn)" % drawn_b)
	var over := layer.queue_overflow()
	var a_id := state.shaft_at(10, 0).id
	var b_id := state.shaft_at(16, 0).id
	check_eq(over.get(Vector3i(a_id, 0, 1), 0), 30 - drawn_a, "the rest of A's queue is counted: +%d" % (30 - drawn_a))
	check_eq(over.get(Vector3i(b_id, 0, -1), 0), 30 - drawn_b, "the rest of B's queue is counted")
	# The other sides are open lobby: up at A (left) and down at B (right) are not capped there.
	var a_up := _wait(10, 5, 1)
	pos = layer.people_layout()
	for pid: int in a_up:
		check(pos.has(pid), "a short queue on an open side is drawn in full")


func test_a_queue_stops_at_the_edge_of_what_is_built() -> void:
	_lobbies(0, 12)
	check(state.build("lift", 0, -1, 4).is_ok(), "lift at the tower's left edge")
	_start()
	var up := _wait(0, 6, 1) # up queues stand left of the doors: nothing is built there
	var pos := layer.people_layout()
	var shown := 0
	for pid: int in up:
		if pos.has(pid):
			shown += 1
			check((pos[pid] as Vector2).x >= 0.0, "nobody stands outside the building")
	check_eq(shown, 1, "only the place by the doors fits inside the lobby (the rest are +N)")
	check_eq(layer.queue_overflow().values().reduce(func(a: int, b: int) -> int: return a + b, 0), 5, "+5")


func test_grandfathered_close_cores_never_draw_their_queues_over_each_other() -> void:
	rules.lift_min_gap_bays = 0
	_lobbies(0, 30)
	check(state.build("lift", 10, -1, 4).is_ok(), "lift A")
	check(state.build("lift", 13, -1, 4).is_ok(), "lift B right beside it (legacy layout)")
	_start()
	var a := _wait(10, 10, -1)
	var b := _wait(13, 10, 1)
	var pos := layer.people_layout()
	var max_a := -INF
	var min_b := INF
	for pid: int in a:
		if pos.has(pid):
			max_a = maxf(max_a, (pos[pid] as Vector2).x)
	for pid: int in b:
		if pos.has(pid):
			min_b = minf(min_b, (pos[pid] as Vector2).x)
	check(max_a > -INF and min_b < INF, "both queues show someone")
	check(min_b - max_a >= 9.0, "the two queues keep at least a figure's width apart (%.1f)" % (min_b - max_a))


func test_nobody_is_lost_or_drawn_twice_and_queues_slide_out_of_the_count() -> void:
	_lobbies(0, 36)
	check(state.build("lift", 10, -1, 4).is_ok(), "lift A")
	check(state.build("lift", 16, -1, 4).is_ok(), "lift B")
	_start()
	var ids := _wait(16, 20, 1)
	var pos := layer.people_layout()
	var over: int = layer.queue_overflow().get(Vector3i(state.shaft_at(16, 0).id, 0, -1), 0)
	var drawn := 0
	for pid: int in ids:
		if pos.has(pid):
			drawn += 1
	check_eq(drawn + over, 20, "every waiter is drawn or counted, exactly once")
	# Places are continuous: someone in the count enters at the cap end, not mid-queue.
	var places := layer.queue_places()
	var cap := layer.queue_cap(state.shaft_at(16, 0), 0, -1.0)
	for pid: int in ids:
		check(pos.has(pid) == ((places[pid] as float) < cap), "drawn exactly when the place is inside the cap")


## James 8057139028 (polish): the "+N" overflow count must stay legible: its digits at least
## 14 screen pixels tall at every zoom the camera allows, larger than the ordinary count badges,
## so it reads at mid zoom beside the people and signs.
func test_the_overflow_count_is_legible_at_every_zoom() -> void:
	for zoom: float in [CameraController.MIN_ZOOM, 0.5, 1.0, 1.5, CameraController.MAX_ZOOM]:
		var plus := SimLayer.count_box(Vector2.ZERO, 12, zoom, false, true)
		var plain := SimLayer.count_box(Vector2.ZERO, 12, zoom, false, false)
		check(plus.size.y * zoom >= SimLayer.BOX_PER_DIGIT * 14.0, "zoom %.2f: +N box %.1f px tall on screen" % [zoom, plus.size.y * zoom])
		check(plus.size.y > plain.size.y, "zoom %.2f: larger than an ordinary count" % zoom)
		check(plus.size.x * zoom >= 30.0, "zoom %.2f: wide enough for '+12'" % zoom)


## L1 tuning found this (continuity test, person 117 at 13:26): when someone leaves a queue without
## boarding (giving up on a lunch, or rerouting at the landing), the people behind them moved up a
## whole place (11 px) in one frame. They now walk up to their new places.
func test_the_queue_walks_up_when_someone_leaves_it_without_boarding() -> void:
	_lobbies(0, 36)
	check(state.build("lift", 16, -1, 4).is_ok(), "lift (bays 16-18)")
	_start()
	var q := _wait(16, 4, 1)
	var car: LiftCar = sim.cars[state.shaft_at(16, 0).id]
	layer.alpha = 0.0
	var prev := layer.people_layout()
	# The front person gives up and leaves (they are drawn walking away elsewhere; here they go).
	car.remove_person(q[0])
	sim.people.erase(q[0])
	var worst := 0.0
	for t in 12:
		for k in 4:
			layer.alpha = float(k) / 4.0
			var now := layer.people_layout()
			for pid: int in q.slice(1):
				worst = maxf(worst, (now[pid] as Vector2).distance_to(prev[pid]))
			prev = now
		state.clock.seconds += 1
	check(worst <= 6.0, "nobody behind jumps (largest step %.1f px)" % worst)
	# Once they have walked up, they stand exactly where a fresh picture puts them.
	var fresh := SimLayer.new()
	fresh.state = state
	fresh.sim = sim
	layer.alpha = 0.0
	fresh.alpha = 0.0
	var settled := layer.people_layout()
	var expected := fresh.people_layout()
	for pid: int in q.slice(1):
		check((settled[pid] as Vector2).distance_to(expected[pid]) < 0.01, "person %d settles in their new place" % pid)
	fresh.free()

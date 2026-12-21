## The people and transport simulation (see docs/SIMULATION.md). Owns the people and the lift
## cars of one TowerState and advances them one tick (one game second) at a time. Deterministic:
## no random generator, no dependence on frame rate, and every place where order could matter
## (queues, wake-ups, spawns) is processed in id order.
class_name TowerSim
extends RefCounted

const WORKER_ARRIVE_FROM := 7 * 3600 + 1800 # 07:30, spread over 90 minutes
const WORKER_LEAVE_FROM := 17 * 3600 # 17:00, spread over 90 minutes
const WORK_SPREAD := 5400
const RESIDENT_LEAVE_FROM := 7 * 3600 # 07:00, spread over 2 hours
const RESIDENT_LEAVE_SPREAD := 7200
const RESIDENT_RETURN_FROM := 17 * 3600 + 1800 # 17:30, spread over 2.5 hours
const RESIDENT_RETURN_SPREAD := 9000
const VISITOR_FROM := 10 * 3600 # 10:00-20:00
const VISITOR_SPREAD := 10 * 3600
const VISIT_MIN := 1200 # 20-40 minutes
const VISIT_SPREAD := 1200
## Rooms in this category house residents; other rooms with occupants employ workers.
const RESIDENTIAL_CATEGORY := "Residential"
## When someone cannot get where they are going, they try again after this long.
const RETRY_TICKS := 600

var state: TowerState
var rules: GameRules
var network: TransportNetwork
var people: Dictionary[int, Person] = {}
var cars: Dictionary[int, LiftCar] = {}
var next_person_id: int = 1

# Statistics (not saved; they describe this session).
var trips_completed: int = 0
var wait_ticks_total: int = 0
var waits_counted: int = 0
var max_wait: int = 0
## Rooms whose people could not reach them (or leave them) at their last attempt.
var unreachable_rooms: Dictionary[int, bool] = {}

var _layout_seen: int = -1
var _wake: Dictionary[int, Array] = {} # tick -> person ids
var _active: Dictionary[int, bool] = {} # walking or on stairs
var _car_order: Array[int] = []
var _visitor_plan: Array[Array] = [] # [time, cafe_id, index], sorted, for the current day
var _visitor_next: int = 0
var _visitor_day: int = -1


## `restoring`: build an empty simulation for SimRestore to fill (no people are created).
func _init(p_state: TowerState, restoring: bool = false) -> void:
	state = p_state
	rules = state.rules
	if restoring:
		_layout_seen = state.layout_revision
		network = TransportNetwork.new(state)
		_sync_cars()
	else:
		sync()


## Restores a simulation saved with snapshot(), after strict validation against the tower.
## Returns the TowerSim, or a String saying why the data was rejected.
static func from_snapshot(p_state: TowerState, data: Variant) -> Variant:
	return SimRestore.restore(p_state, data)


## Rebuilds the derived bookkeeping (wake-up lists, the active set, lift caches) after the
## people and cars were restored. Visitor arrivals are re-planned on the next tick, skipping
## those already past, exactly as after any change to the tower.
func _rebuild_after_restore() -> void:
	_wake.clear()
	_active.clear()
	for p: Person in people.values():
		if p.next_tick >= 0:
			_schedule(p, p.next_tick)
		if p.state in [Person.State.WALKING, Person.State.ON_STAIRS]:
			_active[p.id] = true
	for car: LiftCar in cars.values():
		car.rebuild_cache(people)
	_visitor_day = -1


## Integer hash used for all per-person variety (stable across runs and platforms).
static func hash3(a: int, b: int, c: int) -> int:
	var h := 2166136261
	for v: int in [a, b, c]:
		h = ((h ^ (v & 0xFFFFFF)) * 16777619) & 0x7FFFFFFF
		h = ((h ^ ((v >> 24) & 0xFFFFFF)) * 16777619) & 0x7FFFFFFF
	return h


func now() -> int:
	return state.clock.seconds


func day() -> int:
	return state.clock.day()


func day_start(d: int) -> int:
	return (d - 1) * SimClock.SECONDS_PER_DAY


# --- tick -------------------------------------------------------------------------------------

## Advances the clock and the simulation by one tick.
func tick() -> void:
	state.clock.tick()
	if state.layout_revision != _layout_seen:
		sync()
	var t := now()
	if day() != _visitor_day:
		_plan_visitors()
	_spawn_visitors(t)
	_wake_people(t)
	# Walkers and climbers, in id order (joining a queue in the same tick is ordered by id).
	var ids: Array[int] = []
	ids.assign(_active.keys())
	ids.sort()
	for pid: int in ids:
		var p: Person = people.get(pid)
		if p != null:
			_advance(p)
	var arrived: Array[Person] = []
	for lid: int in _car_order:
		var before := arrived.size()
		cars[lid].tick(people, t, arrived)
		for i in range(before, arrived.size()):
			_alight(arrived[i], cars[lid])


func run(ticks: int) -> void:
	for i in ticks:
		tick()


# --- people movement --------------------------------------------------------------------------

func _advance(p: Person) -> void:
	match p.state:
		Person.State.WALKING:
			var leg := p.current_leg()
			var dx := leg.x - p.x
			var step := clampi(dx, -TransportNetwork.WALK_UNITS_PER_TICK, TransportNetwork.WALK_UNITS_PER_TICK)
			p.x += step
			if p.x == leg.x:
				p.leg_index += 1
				_start_leg(p)
		Person.State.ON_STAIRS:
			p.timer -= 1
			if p.timer <= 0:
				var leg := p.current_leg()
				p.floor = leg.to_floor
				p.x = leg.x
				p.leg_index += 1
				_start_leg(p)


func _start_leg(p: Person) -> void:
	var leg := p.current_leg()
	if leg == null:
		_finish_trip(p)
		return
	match leg.kind:
		TransportNetwork.LegKind.WALK:
			p.state = Person.State.WALKING
			_active[p.id] = true
			if p.x == leg.x:
				p.leg_index += 1
				_start_leg(p)
		TransportNetwork.LegKind.STAIRS:
			p.state = Person.State.ON_STAIRS
			p.timer = TransportNetwork.STAIR_TICKS_PER_FLOOR
			_active[p.id] = true
		TransportNetwork.LegKind.LIFT:
			var car: LiftCar = cars.get(leg.link_id)
			if car == null or not car.serves(leg.floor) or not car.serves(leg.to_floor):
				_replan(p)
				return
			_active.erase(p.id)
			p.state = Person.State.WAITING
			p.wait_since = now()
			car.add_waiting(p)


func _alight(p: Person, car: LiftCar) -> void:
	var leg := p.current_leg()
	var waited := now() - p.wait_since
	wait_ticks_total += waited
	waits_counted += 1
	max_wait = maxi(max_wait, waited)
	p.floor = leg.to_floor
	p.x = leg.x
	p.leg_index += 1
	_start_leg(p)


func _finish_trip(p: Person) -> void:
	if not _at_goal(p):
		# The route was cut short (a shaft was shortened under them): plan the rest from here.
		_replan(p)
		return
	_active.erase(p.id)
	p.legs = []
	p.leg_index = 0
	trips_completed += 1
	if p.leaving:
		p.state = Person.State.AWAY
		if p.kind == Person.Kind.VISITOR:
			people.erase(p.id)
			return
		_schedule(p, _next_arrival(p))
	else:
		p.state = Person.State.IN_ROOM
		_schedule(p, _next_leave(p))


# --- trips ------------------------------------------------------------------------------------

## True when the person stands where their current trip ends (a lobby when leaving, else their room).
func _at_goal(p: Person) -> bool:
	var here := Vector2i(p.floor, p.x)
	if p.leaving:
		return network.lobby_points.has(here)
	return state.get_room(p.room_id) != null and _room_point(p.room_id) == here

func _room_point(room_id: int) -> Vector2i:
	var r := state.get_room(room_id)
	return Vector2i(r.floor_index, TransportNetwork.bay_center_x(r.bay, r.width))


## Sets off for the room (from the street) or for the street (from where they are).
func _depart(p: Person, leaving: bool) -> void:
	var room := state.get_room(p.room_id)
	if room == null:
		_remove_person(p)
		return
	var sources: Array[Vector2i] = []
	var targets: Array[Vector2i] = []
	if leaving:
		sources.append(Vector2i(p.floor, p.x))
		targets.assign(network.lobby_points)
	else:
		sources.assign(network.lobby_points)
		targets.append(_room_point(p.room_id))
	var route := network.find_route(sources, targets) if not sources.is_empty() and not targets.is_empty() else null
	if route == null:
		unreachable_rooms[p.room_id] = true
		_schedule(p, now() + RETRY_TICKS)
		return
	unreachable_rooms.erase(p.room_id)
	p.leaving = leaving
	p.legs = route.legs.duplicate() # routes are cached and shared; each person owns a copy
	p.leg_index = 0
	p.floor = route.start.x
	p.x = route.start.y
	_start_leg(p)


## Plans again from the current position towards the same goal.
func _replan(p: Person) -> void:
	_active.erase(p.id)
	for car: LiftCar in cars.values():
		car.remove_person(p.id)
	var room := state.get_room(p.room_id)
	if room == null:
		_remove_person(p)
		return
	var targets: Array[Vector2i] = []
	if p.leaving:
		targets.assign(network.lobby_points)
	else:
		targets.append(_room_point(p.room_id))
	var here: Array[Vector2i] = [Vector2i(p.floor, p.x)]
	var route := network.find_route(here, targets) if network.is_walkable(p.floor, p.x) and not targets.is_empty() else null
	if route == null:
		# Stranded (their floor was cut off): they leave the building the way the game allows
		# and try again later. Counted as unreachable so the player can see the problem.
		unreachable_rooms[p.room_id] = true
		p.legs = []
		p.leg_index = 0
		if p.kind == Person.Kind.VISITOR:
			_remove_person(p)
			return
		p.state = Person.State.AWAY
		_schedule(p, now() + RETRY_TICKS)
		return
	p.legs = route.legs.duplicate()
	p.leg_index = 0
	_start_leg(p)


# --- schedules --------------------------------------------------------------------------------

func _time_in_day(d: int, from: int, spread: int, salt: int, pid: int) -> int:
	return day_start(d) + from + hash3(pid, d, salt) % spread


func _next_arrival(p: Person) -> int:
	var t := now()
	for d in [day(), day() + 1]:
		var at: int
		match p.kind:
			Person.Kind.WORKER:
				at = _time_in_day(d, WORKER_ARRIVE_FROM, WORK_SPREAD, 1, p.id)
			Person.Kind.RESIDENT:
				at = _time_in_day(d, RESIDENT_RETURN_FROM, RESIDENT_RETURN_SPREAD, 4, p.id)
			_:
				return -1
		if at > t:
			return at
	return t + 60


func _next_leave(p: Person) -> int:
	var t := now()
	match p.kind:
		Person.Kind.VISITOR:
			return t + VISIT_MIN + hash3(p.id, day(), 7) % VISIT_SPREAD
		Person.Kind.WORKER:
			var at := _time_in_day(day(), WORKER_LEAVE_FROM, WORK_SPREAD, 2, p.id)
			return at if at > t else t + 60
		Person.Kind.RESIDENT:
			for d in [day(), day() + 1, day() + 2]:
				if hash3(p.id, d, 3) % 3 == 0:
					continue # stays home that day
				var at := _time_in_day(d, RESIDENT_LEAVE_FROM, RESIDENT_LEAVE_SPREAD, 5, p.id)
				if at > t:
					return at
			return t + SimClock.SECONDS_PER_DAY
	return -1


func _schedule(p: Person, at: int) -> void:
	p.next_tick = at
	if at < 0:
		return
	var q: Array = _wake.get(at, [])
	q.append(p.id)
	_wake[at] = q


func _wake_people(t: int) -> void:
	if not _wake.has(t):
		return
	var ids: Array = _wake[t]
	_wake.erase(t)
	ids.sort()
	for pid: int in ids:
		var p: Person = people.get(pid)
		if p == null or p.next_tick != t:
			continue # removed or rescheduled since
		p.next_tick = -1
		if p.state == Person.State.AWAY:
			_depart(p, false)
		elif p.state == Person.State.IN_ROOM:
			_depart(p, true)


# --- visitors ---------------------------------------------------------------------------------

func _plan_visitors() -> void:
	_visitor_day = day()
	_visitor_plan.clear()
	var rooms := state.rooms()
	rooms.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	for r: RoomInstance in rooms:
		var t := rules.get_type(r.type_id)
		for i in t.capacity:
			_visitor_plan.append([_time_in_day(_visitor_day, VISITOR_FROM, VISITOR_SPREAD, 100 + i, r.id), r.id, i])
	_visitor_plan.sort()
	# Skip arrivals already past (after loading or a mid-day rebuild).
	_visitor_next = 0
	while _visitor_next < _visitor_plan.size() and _visitor_plan[_visitor_next][0] <= now() - 1:
		_visitor_next += 1


func _spawn_visitors(t: int) -> void:
	while _visitor_next < _visitor_plan.size() and _visitor_plan[_visitor_next][0] <= t:
		var plan: Array = _visitor_plan[_visitor_next]
		_visitor_next += 1
		if plan[0] < t or state.get_room(plan[1]) == null:
			continue
		var p := Person.new(next_person_id, Person.Kind.VISITOR, plan[1])
		next_person_id += 1
		people[p.id] = p
		_depart(p, false)
		if p.state == Person.State.AWAY:
			people.erase(p.id) # could not get in; they don't wait around


# --- keeping up with the tower ----------------------------------------------------------------

## Applies a pending tower change now (the sync the next tick would otherwise run), so a new or
## resized lift has its car and a new room its people straight away, even while paused.
func ensure_synced() -> void:
	if state.layout_revision != _layout_seen:
		sync()


## Rebuilds routes and cars after the tower changed, adds and removes residents and workers,
## and re-plans everyone on the move. Also used when starting or loading.
func sync() -> void:
	_layout_seen = state.layout_revision
	network = TransportNetwork.new(state)
	_sync_cars()
	_sync_population()
	var moving: Array[int] = []
	for p: Person in people.values():
		if p.state in [Person.State.WALKING, Person.State.WAITING, Person.State.ON_STAIRS]:
			moving.append(p.id)
	moving.sort()
	for pid: int in moving:
		var p: Person = people.get(pid)
		if p == null:
			continue
		if p.state == Person.State.ON_STAIRS and state.get_room(p.current_leg().link_id) != null:
			continue # finish the flight; it still exists
		if p.state == Person.State.ON_STAIRS:
			var leg := p.current_leg()
			p.floor = leg.floor
		_replan(p)
	_visitor_day = -1 # replanned next tick (cafés may have changed)


func _sync_cars() -> void:
	var keep: Dictionary[int, bool] = {}
	for r: RoomInstance in state.rooms():
		var t := rules.get_type(r.type_id)
		if not t.is_lift():
			continue
		keep[r.id] = true
		var car: LiftCar = cars.get(r.id)
		if car == null:
			cars[r.id] = LiftCar.new(r.id, r.floor_index, r.top_floor(), t.car_capacity, t.seconds_per_floor)
		elif car.bottom != r.floor_index or car.top != r.top_floor():
			_resize_car(car, r)
	for lid: int in cars.keys():
		if not keep.has(lid):
			_remove_car(cars[lid])
	_car_order.assign(cars.keys())
	_car_order.sort()


## The shaft was extended or shortened: keep the car where it is (clamped into the new span)
## and send riders whose floor is no longer served to the nearest end, then on by a new route.
func _resize_car(car: LiftCar, r: RoomInstance) -> void:
	var f := clampi(roundi(car.floor_position()), r.floor_index, r.top_floor())
	var exact := car.floor_position()
	var inside := exact >= r.floor_index and exact <= r.top_floor()
	var old_bottom := car.bottom
	car.bottom = r.floor_index
	car.top = r.top_floor()
	if inside:
		car.pos += (old_bottom - car.bottom) * car.steps_per_floor
	else:
		car.pos = (f - car.bottom) * car.steps_per_floor
		car.door = LiftCar.Door.CLOSED
	for pid: int in car.passengers:
		var p: Person = people[pid]
		var leg := p.current_leg()
		if not car.serves(leg.to_floor):
			var end := clampi(leg.to_floor, car.bottom, car.top)
			p.legs[p.leg_index] = TransportNetwork.Leg.new(leg.kind, leg.floor, end, leg.x, leg.link_id)
			# After getting off they re-plan from that floor.
			p.legs.resize(p.leg_index + 1)
	# Waiting people on floors no longer served re-plan (done by sync for all waiters).
	for wf: int in car.waiting.keys():
		if not car.serves(wf):
			car.waiting.erase(wf)
	car.rebuild_cache(people)


func _remove_car(car: LiftCar) -> void:
	var f := clampi(roundi(car.floor_position()), car.bottom, car.top)
	for pid: int in car.passengers:
		var p: Person = people.get(pid)
		if p == null:
			continue
		p.floor = f
		p.state = Person.State.WALKING
		_replan(p)
	cars.erase(car.lift_id)


func _sync_population() -> void:
	var counts: Dictionary[int, int] = {}
	for p: Person in people.values():
		if state.get_room(p.room_id) == null:
			continue
		counts[p.room_id] = counts.get(p.room_id, 0) + 1
	for pid: int in people.keys():
		var p: Person = people.get(pid)
		if p != null and state.get_room(p.room_id) == null:
			_remove_person(p)
	var rooms := state.rooms()
	rooms.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	for r: RoomInstance in rooms:
		var t := rules.get_type(r.type_id)
		if t.occupants <= 0:
			continue
		var kind := Person.Kind.RESIDENT if t.category == RESIDENTIAL_CATEGORY else Person.Kind.WORKER
		for i in range(counts.get(r.id, 0), t.occupants):
			var p := Person.new(next_person_id, kind, r.id)
			next_person_id += 1
			people[p.id] = p
			if kind == Person.Kind.RESIDENT and network.find_route(network.lobby_points, [_room_point(r.id)] as Array[Vector2i]) != null:
				# Residents start at home.
				p.state = Person.State.IN_ROOM
				var pt := _room_point(r.id)
				p.floor = pt.x
				p.x = pt.y
				_schedule(p, _next_leave(p))
			else:
				p.state = Person.State.AWAY
				_schedule(p, _next_arrival(p))
	unreachable_rooms.clear()


func _remove_person(p: Person) -> void:
	for car: LiftCar in cars.values():
		car.remove_person(p.id)
	_active.erase(p.id)
	people.erase(p.id)


# --- snapshot ---------------------------------------------------------------------------------

## Complete, ordered description of the simulation state (people, legs, queues and cars).
## Equal snapshots mean identical simulations; also the basis of the save format.
## Brings the simulation up to date with the tower first (the same sync the next tick would
## run), so a snapshot taken straight after building always includes the new room's people.
func snapshot() -> Dictionary:
	ensure_synced()
	var ps: Array = []
	var ids: Array[int] = []
	ids.assign(people.keys())
	ids.sort()
	for pid: int in ids:
		var p := people[pid]
		var legs: Array = []
		for l: TransportNetwork.Leg in p.legs:
			legs.append(l.to_array())
		ps.append([p.id, int(p.kind), p.room_id, int(p.state), p.floor, p.x, int(p.leaving), p.leg_index,
			p.timer, p.next_tick, p.wait_since, legs])
	var cs: Array = []
	for lid: int in _car_order:
		var c := cars[lid]
		var w: Array = []
		var floors: Array[int] = []
		floors.assign(c.waiting.keys())
		floors.sort()
		for f: int in floors:
			w.append([f, c.waiting[f].duplicate()])
		cs.append([c.lift_id, c.pos, c.dir, int(c.door), c.timer, c.held, c.passengers.duplicate(), w])
	return {"next_person_id": next_person_id, "people": ps, "cars": cs}


# --- queries ----------------------------------------------------------------------------------

func count_in_state(s: Person.State) -> int:
	var n := 0
	for p: Person in people.values():
		if p.state == s:
			n += 1
	return n


func average_wait() -> float:
	return float(wait_ticks_total) / waits_counted if waits_counted > 0 else 0.0


## Consistency check for tests and after loading. Returns problems found (empty = OK).
func verify() -> PackedStringArray:
	var out := PackedStringArray()
	var placed: Dictionary[int, int] = {}
	for lid: int in cars:
		var car := cars[lid]
		var r := state.get_room(lid)
		if r == null:
			out.append("Car %d has no shaft." % lid)
			continue
		if car.bottom != r.floor_index or car.top != r.top_floor():
			out.append("Car %d span differs from its shaft." % lid)
		if car.pos < 0 or car.pos > (car.top - car.bottom) * car.steps_per_floor:
			out.append("Car %d is outside its shaft." % lid)
		if car.passengers.size() > car.capacity:
			out.append("Car %d is over capacity." % lid)
		for pid: int in car.passengers:
			placed[pid] = placed.get(pid, 0) + 1
			var p: Person = people.get(pid)
			if p == null or p.state != Person.State.RIDING:
				out.append("Car %d carries person %d who is not riding." % [lid, pid])
		for f: int in car.waiting:
			for pid: int in car.waiting[f]:
				placed[pid] = placed.get(pid, 0) + 1
				var p: Person = people.get(pid)
				if p == null or p.state != Person.State.WAITING or p.floor != f:
					out.append("Person %d queued at car %d floor %d is not waiting there." % [pid, lid, f])
	for p: Person in people.values():
		if state.get_room(p.room_id) == null:
			out.append("Person %d belongs to a missing room." % p.id)
		var in_car: int = placed.get(p.id, 0)
		if p.state in [Person.State.WAITING, Person.State.RIDING] and in_car != 1:
			out.append("Person %d is %s but appears %d times in lifts." % [p.id, Person.State.keys()[p.state], in_car])
		elif not p.state in [Person.State.WAITING, Person.State.RIDING] and in_car != 0:
			out.append("Person %d appears in a lift while %s." % [p.id, Person.State.keys()[p.state]])
		if p.state == Person.State.IN_ROOM and state.get_room(p.room_id) != null \
				and _room_point(p.room_id) != Vector2i(p.floor, p.x):
			out.append("Person %d is counted in their room but stands at (%d, %d)." % [p.id, p.floor, p.x])
		if p.state in [Person.State.WALKING, Person.State.WAITING, Person.State.ON_STAIRS] and not network.is_walkable(p.floor, p.x):
			out.append("Person %d stands on an unbuilt cell (%d, %d)." % [p.id, p.floor, p.x])
	return out

## The people and transport simulation (see docs/SIMULATION.md). Owns the people and the lift
## cars of one TowerState and advances them one tick (one game second) at a time. Deterministic:
## no random generator, no dependence on frame rate, and every place where order could matter
## (queues, wake-ups, spawns) is processed in id order.
class_name TowerSim
extends RefCounted

## A day ended at midnight and its accounts were booked (see DayBook for the report's keys).
signal day_closed(report: Dictionary)
## The tenants of a unit left because it could not be reached for a whole day.
signal tenants_left(room_id: int)
## M1: the founder chose his next task (Outing.Task), its room, why (Outing.Reason) and up to three
## numbers for the reason. Emitted as he sets off.
signal founder_decided(task: int, room_id: int, reason: int, detail: Array)
## L1: something happened in an office worker's lunch break (Lunch.Event), at room `room_id` (the
## café, or their office), and why it is at the desk (Lunch.Why, NONE otherwise).
signal lunch_logged(person_id: int, event: int, room_id: int, why: int)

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
## B3.2: how much faster (ticks) another route must be, at a lift landing, before someone leaves
## the queue they walked to for it. Fixed, so nobody dithers between nearly equal choices.
const SWITCH_MARGIN := 90
## A vacant unit that can be reached from a lobby is let 30-120 minutes later.
const MOVE_IN_MIN := 1800
const MOVE_IN_SPREAD := 5400
## New staff come in straight away when their office is let between these times of day;
## otherwise they start the next morning.
const STAFF_START_FROM := 6 * 3600
const STAFF_START_UNTIL := 16 * 3600
## A let unit that nobody can reach for this long loses its tenants at the next midnight.
const MOVE_OUT_AFTER := SimClock.SECONDS_PER_DAY
## F1: the founder's permanent name, and his day: in at 09:00-09:30, out at 17:00-17:30. M1: he
## spends it as the tower's manager (FounderDay): desk work, rounds, investigations and at most two
## café breaks. He is not population, does no café business and is never counted as a visit.
const FOUNDER_NAME := "Shano"
const FOUNDER_ARRIVE_FROM := 9 * 3600
const FOUNDER_LEAVE_FROM := 17 * 3600
const FOUNDER_SPREAD := 1800
## Salt for the founder's daily hashes (his arrival and leaving times).
const _FOUNDER_SALT := 0x5A0
## M1: a lift landing queue this long is worth his investigating (FounderDay).
const FOUNDER_QUEUE_ALERT := 10
## N1: names are local plain text: at most this many characters of letters (any alphabet), digits,
## spaces and ' - . &, with no leading, trailing or repeated spaces.
const MAX_NAME_LENGTH := 24
static var _name_chars: RegEx = null
static var _non_letters: RegEx = null


## Occupancy of one unit (a room type with occupants: offices and apartments).
class Tenancy:
	var let: bool = false
	## Vacant: the tick the next tenant moves in (-1 = none planned: the unit can't be reached).
	var move_in_at: int = -1
	## Let: the tick since which the unit could not be reached (-1 = reachable).
	var cut_off_since: int = -1

## Instrumentation only (never saved, no effect on play): one person crossed a lift car's doors.
signal transferred(person_id: int, car_id: int, floor: int, boarded: bool, tick: int)
## Instrumentation only (never saved, no effect on play): the end of one tick (B3.1 statistics).
signal ticked(tick: int)

var state: TowerState
var rules: GameRules
var network: TransportNetwork
var people: Dictionary[int, Person] = {}
var cars: Dictionary[int, LiftCar] = {}
var next_person_id: int = 1
## F1: the founder's person id, issued on his first visit and kept for ever (0 = not met yet).
## He is in `people` only while in the building; there is never a hidden copy.
var founder_id: int = 0
## N1: custom names by person id (workers and residents only; the founder is always Shano).
var names: Dictionary[int, String] = {}
## Test hook, never saved: false keeps the founder away, so the recorded P2-baseline checks can
## still prove that later slices change nothing else. Play always has him (true).
var founder_visits: bool = true
## B3.2: cost lift legs with the live wait estimate (LiftEstimate) when planning and once at the
## landing. Not saved; true in play. Off, every lift leg costs the fixed estimate as before B3.2
## (the classic dispatch that the P2 baseline tests compare presentation features against).
var load_aware_lifts: bool = true
## Instrumentation (never saved): switches made at a landing since this simulation started.
var lift_switches: int = 0
## B3.2: someone in this tower has switched lifts at a landing, now or in a game it was loaded
## from. From then on it is saved as format 11 for good, so a slot steps up once (one pre-11 copy)
## instead of going back and forth with the moment of saving. Implied by the file's format.
var lift_rechoice_seen: bool = false
## Counts accepted name changes (never saved): lets the game tell that a rename is unsaved.
var identity_revision: int = 0
## L1: office workers take staggered lunch breaks. Test hook, never saved: false gives the day as
## before L1 (the comparison runs and an older build's behaviour). Play always has them (true).
var office_lunches: bool = true
## L1: lunch breaks under way, by worker id (saved from format 16).
var lunches: Dictionary[int, Lunch] = {}
## L1: workers whose lunch is over (or was given up) today, and the day that list belongs to.
var lunched: Dictionary[int, bool] = {}
var lunch_day: int = -1
## L1: a worker in this tower has had a lunch break (now, or in the game it was loaded from). From
## then on it is saved as format 16 for good (one pre-16 copy), like formats 11 and 13.
var lunch_seen: bool = false
## M1: current outings by person id (only the founder has one in M1; saved from format 13).
var outings: Dictionary[int, Outing] = {}
## M1: the founder's manager day: his desk, today's breaks, his memory of rooms and cooldowns.
var founder_day: FounderDay
## M1: his desk (an office, or a lobby when there is none; 0 = not chosen yet).
var founder_desk: int:
	get:
		return founder_day.desk

## Occupancy by unit (room id), for every room type with occupants.
var tenancy: Dictionary[int, Tenancy] = {}
## Today's figures and the closed days' reports (saved).
var book := DayBook.new()
## Room id -> type id as the tower stood at the last sync (not saved: rebuilt from the rooms), so a
## café demolished since can still be named by its type when its takings are set aside.
var _room_types: Dictionary[int, String] = {}

# Session statistics (not saved; the saved daily figures are in `book`).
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
var _next_move_in: int = -1
## P3.1 spots (drawing only): room id -> {spot: person id} for everyone IN_ROOM, and room id ->
## the ids of the unit's own people (workers or household), ascending, whose rank is their spot.
var _spot_holders: Dictionary[int, Dictionary] = {}
var _members: Dictionary[int, Array] = {}


## `restoring`: build an empty simulation for SimRestore to fill (no people are created).
func _init(p_state: TowerState, restoring: bool = false) -> void:
	state = p_state
	rules = state.rules
	founder_day = FounderDay.new(self)
	# L1: the day `lunched` belongs to; nobody has lunched yet. (A save older than format 16 is
	# given the same on load, so a reload before the first lunch restores exactly.)
	lunch_day = state.clock.day()
	if restoring:
		_layout_seen = state.layout_revision
		network = TransportNetwork.new(state)
		_sync_cars()
		_remember_room_types()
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
	_remember_room_types()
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
	_update_next_move_in()
	_spot_holders.clear()
	_members.clear()
	var ids: Array[int] = []
	ids.assign(people.keys())
	ids.sort()
	for pid: int in ids:
		var p := people[pid]
		if p.is_tenant():
			_add_member(p)
		if p.state == Person.State.IN_ROOM and p.spot >= 0:
			_holders(place_of(p))[p.spot] = p.id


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
	var new_day := state.clock.tick()
	if state.layout_revision != _layout_seen:
		sync()
	var t := now()
	if new_day:
		_close_day(day() - 1)
	if lunch_day != day():
		lunch_day = day()
		lunched.clear()
	if _next_move_in >= 0 and t >= _next_move_in:
		_process_move_ins(t)
	if day() != _visitor_day:
		_plan_visitors()
	_spawn_visitors(t)
	_founder_arrives(t)
	_wake_people(t)
	if not lunches.is_empty() and t % Lunch.WAIT_CHECK == 0:
		_lunch_give_up_waits(t)
	# Walkers and climbers, in id order (joining a queue in the same tick is ordered by id).
	var ids: Array[int] = []
	ids.assign(_active.keys())
	ids.sort()
	for pid: int in ids:
		var p: Person = people.get(pid)
		if p != null:
			_advance(p)
	var arrived: Array[Person] = []
	var boarded: Array[Person] = []
	for lid: int in _car_order:
		var before := arrived.size()
		var boarded_before := boarded.size()
		cars[lid].tick(people, t, arrived, boarded)
		var f := cars[lid].floor_index()
		for i in range(before, arrived.size()):
			var p := arrived[i]
			_alight(p, cars[lid])
			transferred.emit(p.id, lid, f, false, t)
		for i in range(boarded_before, boarded.size()):
			_board(boarded[i])
			transferred.emit(boarded[i].id, lid, f, true, t)
	ticked.emit(t)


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
		TransportNetwork.LegKind.WALK, TransportNetwork.LegKind.STREET:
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
			var shaft := state.get_room(leg.link_id)
			# B3.3: never queue at, or for, a floor the shaft passes (defence in depth: sync
			# already cuts such routes short).
			if car == null or not car.serves(leg.floor) or not car.serves(leg.to_floor) \
					or shaft == null or not shaft.stops_at(leg.floor) or not shaft.stops_at(leg.to_floor):
				_replan(p)
				return
			if p.lift_rechosen:
				p.lift_rechosen = false # already re-chosen for this leg: join, whatever the queue
			elif load_aware_lifts and _reconsider(p):
				return
			_active.erase(p.id)
			p.state = Person.State.WAITING
			p.wait_since = now()
			car.add_waiting(p)


## Counts the lift wait the moment someone gets on: the time since they joined the queue.
func _board(p: Person) -> void:
	if p.kind == Person.Kind.FOUNDER:
		return # F1: the day's figures describe tenants and visitors, not the founder
	var waited := now() - p.wait_since
	wait_ticks_total += waited
	waits_counted += 1
	max_wait = maxi(max_wait, waited)
	book.record_wait(waited)


func _alight(p: Person, car: LiftCar) -> void:
	var leg := p.current_leg()
	if p.boarded_at >= 0 and p.kind != Person.Kind.FOUNDER:
		book.record_ride(now() - p.boarded_at)
	p.boarded_at = -1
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
	p.lift_rechosen = false
	if p.kind != Person.Kind.FOUNDER:
		trips_completed += 1
		book.record_trip()
		if p.trip_since >= 0:
			book.record_trip_time(now() - p.trip_since)
	var travelled := now() - p.trip_since if p.trip_since >= 0 else -1
	p.trip_since = -1
	if p.kind == Person.Kind.VISITOR and not p.leaving:
		book.record_visit(p.room_id)
	if p.leaving:
		p.state = Person.State.AWAY
		if p.kind == Person.Kind.VISITOR or p.kind == Person.Kind.FOUNDER:
			outings.erase(p.id)
			people.erase(p.id) # gone home: visitors for good, the founder until tomorrow
			return
		_schedule(p, _next_arrival(p))
	else:
		p.state = Person.State.IN_ROOM
		var l: Lunch = lunches.get(p.id)
		if l != null:
			_lunch_arrived(p, l, travelled)
			return
		_take_spot(p)
		p.room_since = now()
		if p.kind == Person.Kind.FOUNDER:
			founder_day.arrived(p) # M1: his dwell, then his next decision
			return
		_schedule(p, _worker_next_wake(p) if p.kind == Person.Kind.WORKER else _next_leave(p))


# --- trips ------------------------------------------------------------------------------------

## True when the person stands where their current trip ends (a lobby when leaving, else their room).
func _at_goal(p: Person) -> bool:
	var here := Vector2i(p.floor, p.x)
	if p.leaving:
		return network.lobby_points.has(here)
	return state.get_room(place_of(p)) != null and stand_point(p) == here

## Where people arrive in a room: its centre, or (U4) the nearest uncovered stretch when a lift
## shaft covers the centre (TowerState.arrival_point, shared with the drawing).
func _room_point(room_id: int) -> Vector2i:
	var r := state.get_room(room_id)
	return Vector2i(r.floor_index, state.arrival_point(r))


## Where a person stands in their room: the room's arrival point, or (M1) the point the founder's
## outing names inside it (a lift landing he is looking at).
func stand_point(p: Person) -> Vector2i:
	var o: Outing = outings.get(p.id)
	if o != null and o.room_id == p.room_id and o.goal_x >= 0:
		return Vector2i(state.get_room(p.room_id).floor_index, o.goal_x)
	return _room_point(place_of(p))


## The room a person is in or heading for: (L1) the café while a lunch takes them there, else
## their own room. A worker's office stays their room (`room_id`) throughout.
func place_of(p: Person) -> int:
	var l: Lunch = lunches.get(p.id)
	if l != null and l.at_cafe_side() and not l.about_to_leave():
		return l.cafe_id
	return p.room_id


## B3.2: a route from `sources` to `targets` as it looks now: with the live wait estimate for every
## lift leg when load-aware, otherwise the cached fixed-estimate route. Read-only.
##
## ST2: `from_street`: the sources are people out on the street (on_street): in by an entrance.
func plan_route(sources: Array[Vector2i], targets: Array[Vector2i], from_street: bool = false) -> TransportNetwork.Route:
	if sources.is_empty() or targets.is_empty():
		return null
	return network.find_route(sources, targets, live_wait_fn() if load_aware_lifts else Callable(), from_street)


## B3.2: Callable(link id, from floor, to floor) -> the estimated wait for someone joining that
## shaft's queue now (LiftEstimate), each answer remembered for the life of the Callable (one plan).
## `full_cars` (B3.4): count cars arriving full (people queued upstream, and how long the front of
## the landing queue has waited). Used where a trip is weighed against a time limit (the lunch café
## choice). Everyday route choice keeps the B3.2 model: with full cars counted there, b3-rush got
## worse (four shafts: p95 wait 2,586 -> 3,367 s, waits over an hour 64 -> 103; B3.4 notes).
func live_wait_fn(full_cars: bool = false) -> Callable:
	var memo := {}
	return func(link_id: int, from_floor: int, to_floor: int) -> int:
		var key := Vector3i(link_id, from_floor, signi(to_floor - from_floor))
		if memo.has(key):
			return memo[key]
		var car: LiftCar = cars.get(link_id)
		var w := TransportNetwork.LIFT_WAIT_ESTIMATE if car == null else LiftEstimate.wait_for(car, people, from_floor, key.z, -1, now() if full_cars else -1, full_cars)
		memo[key] = w
		return w


## B3.2: whether a route costing `best` is clearly better than staying with one costing `current`.
static func clearly_better(current: int, best: int) -> bool:
	return best + SWITCH_MARGIN < current


## B3.2: at a lift landing, before joining the queue: switch to a clearly better route from here
## (another shaft, or the stairs), once. Returns true if they switched (and are on their way).
func _reconsider(p: Person) -> bool:
	var targets := _trip_targets(p)
	if targets.is_empty():
		return false
	var here: Array[Vector2i] = [Vector2i(p.floor, p.x)]
	var fn := live_wait_fn()
	var best := network.find_route(here, targets, fn)
	if best == null:
		return false
	var current := network.legs_cost(here[0], p.legs, p.leg_index, fn)
	if not clearly_better(current, best.cost):
		return false
	var first_lift := -1
	for l: TransportNetwork.Leg in best.legs:
		if l.kind == TransportNetwork.LegKind.LIFT:
			first_lift = l.link_id
			break
	p.legs = best.legs.duplicate()
	p.leg_index = 0
	p.lift_rechosen = first_lift >= 0
	lift_switches += 1
	lift_rechoice_seen = true
	_start_leg(p)
	return true


## ST1: whether they are walking along the street between two buildings.
func on_street(p: Person) -> bool:
	var leg := p.current_leg()
	return p.state == Person.State.WALKING and leg != null and leg.kind == TransportNetwork.LegKind.STREET


## Where the current trip is heading: the lobby entrances when leaving, else their room.
func _trip_targets(p: Person) -> Array[Vector2i]:
	var targets: Array[Vector2i] = []
	if p.leaving:
		targets.assign(network.lobby_points)
	elif state.get_room(place_of(p)) != null:
		targets.append(stand_point(p))
	return targets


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
	var route := plan_route(sources, targets)
	if route == null:
		unreachable_rooms[p.room_id] = true
		if p.state == Person.State.IN_ROOM:
			p.room_since = now() # drawn walking back in from the door (P3.1, drawing only)
		_schedule(p, now() + RETRY_TICKS)
		return
	unreachable_rooms.erase(p.room_id)
	if p.state == Person.State.IN_ROOM:
		_free_spot(p)
	p.leaving = leaving
	p.lift_rechosen = false
	p.legs = route.legs.duplicate() # routes are cached and shared; each person owns a copy
	p.leg_index = 0
	p.floor = route.start.x
	p.x = route.start.y
	p.trip_since = now()
	_start_leg(p)


## Plans again from the current position towards the same goal.
func _replan(p: Person) -> void:
	_active.erase(p.id)
	for car: LiftCar in cars.values():
		car.remove_person(p.id)
	p.boarded_at = -1 # a ride cut short is not a completed ride
	var lunch: Lunch = lunches.get(p.id)
	if lunch != null and lunch.phase == Lunch.Phase.GOING and state.get_room(lunch.cafe_id) == null:
		_lunch_lost(p, lunch, Lunch.Why.CAFE_LOST) # L1: the café went: back to the desk instead
	var room := state.get_room(p.room_id)
	if room == null:
		if p.kind == Person.Kind.FOUNDER and not p.leaving:
			_founder_redirect(p)
			return
		_remove_person(p)
		return
	var targets: Array[Vector2i] = []
	if p.leaving:
		targets.assign(network.lobby_points)
	else:
		targets.append(stand_point(p))
	var here: Array[Vector2i] = [Vector2i(p.floor, p.x)]
	p.lift_rechosen = false
	var street := on_street(p) # ST2: out on the pavement, they go in by an entrance
	var route := plan_route(here, targets, street) if network.can_route_from(p.floor, p.x) else null
	if route == null and lunch != null and lunch.phase == Lunch.Phase.GOING:
		# L1: the café can't be reached from here any more: back to the desk instead.
		_lunch_lost(p, lunch, Lunch.Why.CAFE_LOST)
		targets = [stand_point(p)] as Array[Vector2i]
		route = plan_route(here, targets, street) if network.can_route_from(p.floor, p.x) else null
	if route == null:
		# Stranded (their floor was cut off): they leave the building the way the game allows
		# and try again later. Counted as unreachable so the player can see the problem.
		if p.kind == Person.Kind.FOUNDER and not p.leaving:
			_founder_redirect(p) # M1: somewhere else from here, or home if stranded
			return
		unreachable_rooms[p.room_id] = true
		p.legs = []
		p.leg_index = 0
		p.trip_since = -1
		if p.kind != Person.Kind.FOUNDER:
			book.record_abandoned()
		if p.kind == Person.Kind.VISITOR or p.kind == Person.Kind.FOUNDER:
			_remove_person(p)
			return
		_lunch_given_up(p)
		p.state = Person.State.AWAY
		_schedule(p, now() + RETRY_TICKS)
		return
	if p.kind != Person.Kind.FOUNDER:
		book.record_replan()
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
		Person.Kind.FOUNDER:
			var at := founder_day.leave_time(day())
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
		elif p.state == Person.State.IN_ROOM and p.kind == Person.Kind.FOUNDER:
			founder_day.wake(p)
		elif p.state == Person.State.IN_ROOM and p.kind == Person.Kind.WORKER:
			_worker_wake(p)
		elif p.state == Person.State.IN_ROOM:
			_depart(p, true)


# --- lunch breaks (L1) -------------------------------------------------------------------------

## When worker `p` would start lunch on day `d`: spread evenly over the lunch window, 11:30 to
## 13:30, by one per-person, per-day hash, so colleagues never leave together and offices never
## empty at once (L1 tuning, approved 8209922145; the first L1 used the mean of two hashes, a bell
## that sent most staff out within about 40 minutes of 12:30). Saves keep each worker's wake-up
## time, so a game saved mid-morning finishes that day's lunches on its stored times.
func lunch_start_time(p: Person, d: int) -> int:
	return day_start(d) + Lunch.WINDOW_FROM + hash3(p.id, d, Lunch.SALT) % (Lunch.WINDOW_SPREAD + 1)


## Seconds at the café (or the desk) on lunch today.
func _lunch_length(p: Person) -> int:
	return Lunch.LENGTH_MIN + hash3(p.id, day(), Lunch.SALT + 2) % Lunch.LENGTH_SPREAD


## Whether worker `p` is yet to have lunch today (and lunches are on).
func _lunch_pending(p: Person) -> bool:
	return office_lunches and p.kind == Person.Kind.WORKER and not lunched.has(p.id) and not lunches.has(p.id)


## A worker has just sat down at their desk (arriving, or back from being stranded): their lunch
## if it is still to come today (at their slot; soon, if they came in after it), else going home.
func _worker_next_wake(p: Person) -> int:
	if _lunch_pending(p):
		var t := now()
		var at := lunch_start_time(p, day())
		if at > t:
			return at
		var latest := day_start(day()) + Lunch.LATEST_START
		if t < latest:
			return mini(t + Lunch.LATE_MIN + hash3(p.id, day(), Lunch.SALT + 4) % Lunch.LATE_SPREAD, latest)
	return _next_leave(p)


## Whether worker `p`, in a room, stays there at their next wake-up (a lunch decision, or the end of
## a lunch at the desk) rather than setting off: the people painter walks them to the door ahead
## of a departure only. Read-only.
func stays_at_wake(p: Person) -> bool:
	if p.kind != Person.Kind.WORKER or p.state != Person.State.IN_ROOM or p.next_tick < 0:
		return false
	var l: Lunch = lunches.get(p.id)
	if l != null:
		return l.phase == Lunch.Phase.AT_DESK
	if not _lunch_pending(p):
		return false
	var sod := p.next_tick - day_start(day())
	return sod >= Lunch.WINDOW_FROM and sod <= Lunch.LATEST_START


## A worker is woken at their desk or in the café: the end of a lunch, its start, or home time.
func _worker_wake(p: Person) -> void:
	var l: Lunch = lunches.get(p.id)
	if l != null and l.about_to_leave():
		_lunch_leave_desk(p, l)
		return
	if l != null and l.phase == Lunch.Phase.EATING:
		_lunch_head_back(p, l)
		return
	if l != null and l.phase == Lunch.Phase.AT_DESK:
		lunches.erase(p.id)
		lunched[p.id] = true
		lunch_logged.emit(p.id, Lunch.Event.DESK_END, p.room_id, int(l.why))
		_schedule(p, _next_leave(p))
		return
	var sod := now() - day_start(day())
	if l == null and _lunch_pending(p) and sod >= Lunch.WINDOW_FROM and sod <= Lunch.LATEST_START:
		_lunch_set_off(p)
		return
	_depart(p, true)


## Lunch workers heading for or eating in each café: café id -> count.
func lunch_counts() -> Dictionary[int, int]:
	var out: Dictionary[int, int] = {}
	for l: Lunch in lunches.values():
		if l.at_cafe_side():
			out[l.cafe_id] = out.get(l.cafe_id, 0) + 1
	return out


## Lunch guests now eating in café `cafe_id`.
func _lunch_eaters(cafe_id: int) -> int:
	var n := 0
	for l: Lunch in lunches.values():
		if l.cafe_id == cafe_id and l.phase == Lunch.Phase.EATING:
			n += 1
	return n


## The café a worker standing at `from` should go to: among cafés that take lunch guests and have
## room (those on the way counted), the nearest by floor are route-checked (at most
## Lunch.MAX_CANDIDATES reachable ones, bounded) and scored by travel plus crowding (everyone
## inside, visitors too, and lunch guests on the way); ties by the hash. A café further than
## Lunch.MAX_TRIP by the estimate (live lift waits) is passed over. Returns [café id, route,
## Lunch.Why]: café 0 and why NO_CAFE, ALL_FULL or TOO_BUSY (only too far) when there is none.
func _choose_cafe(p: Person, from: Vector2i, exclude: int = 0) -> Array:
	var counts := lunch_counts()
	var cands: Array = []
	var full := false
	for r: RoomInstance in state.rooms():
		var t := rules.get_type(r.type_id)
		if r.id == exclude or not RoomSpots.shares_spots(t) or t.lunch_capacity <= 0:
			continue
		if counts.get(r.id, 0) >= t.lunch_capacity:
			full = true
			continue
		cands.append([absi(r.floor_index - from.x), r.id])
	cands.sort()
	var fn := live_wait_fn(true) if load_aware_lifts else Callable()
	var best: Array = []
	var reachable := 0
	var too_far := 0
	var tries := 0
	for c: Array in cands:
		if reachable >= Lunch.MAX_CANDIDATES or tries >= 2 * Lunch.MAX_CANDIDATES:
			break
		tries += 1
		var cid: int = c[1]
		var route := network.find_route([from] as Array[Vector2i], [_room_point(cid)] as Array[Vector2i], fn)
		if route == null:
			continue
		reachable += 1
		if route.cost > Lunch.MAX_TRIP:
			too_far += 1
			continue
		var crowd: int = inside_count(cid) + counts.get(cid, 0) - _lunch_eaters(cid)
		var score: int = route.cost + Lunch.CROWD_SECONDS * crowd
		var tie := hash3(p.id, cid, Lunch.SALT + 3)
		if best.is_empty() or score < best[0] or (score == best[0] and (tie < best[1] or (tie == best[1] and cid < best[2]))):
			best = [score, tie, cid, route]
	if not best.is_empty():
		return [best[2], best[3], Lunch.Why.NONE]
	if too_far > 0:
		return [0, null, Lunch.Why.TOO_BUSY]
	return [0, null, Lunch.Why.ALL_FULL if full and reachable == 0 and cands.is_empty() else Lunch.Why.NO_CAFE]


## Lunchtime at the desk: a café with room is chosen (its place held) and they set off
## Lunch.DECIDE_LEAD later, or lunch at the desk now when there is none.
func _lunch_set_off(p: Person) -> void:
	lunch_seen = true
	var length := _lunch_length(p)
	var choice := _choose_cafe(p, Vector2i(p.floor, p.x))
	if choice[0] == 0:
		_lunch_at_desk(p, Lunch.new(p.id, 0, Lunch.Phase.AT_DESK, length, choice[2]))
		return
	var l := Lunch.new(p.id, choice[0], Lunch.Phase.GOING, length)
	l.until = now() + Lunch.DECIDE_LEAD
	lunches[p.id] = l
	_schedule(p, l.until)


## The moment to leave the desk for the chosen café: off by the route as it is now; if the café can
## no longer be reached from the desk, lunch at the desk instead.
func _lunch_leave_desk(p: Person, l: Lunch) -> void:
	var route := plan_route([Vector2i(p.floor, p.x)] as Array[Vector2i], [_room_point(l.cafe_id)] as Array[Vector2i]) \
			if state.get_room(l.cafe_id) != null and network.can_route_from(p.floor, p.x) else null
	if route == null:
		l.why = Lunch.Why.CAFE_LOST
		_lunch_at_desk(p, l)
		return
	_free_spot(p) # (at the desk: before setting off makes the café their place)
	l.until = -1
	lunch_logged.emit(p.id, Lunch.Event.SET_OFF, l.cafe_id, int(l.why))
	_lunch_go(p, route)


## Lunch at the desk for the lunch's length (they are already there).
func _lunch_at_desk(p: Person, l: Lunch) -> void:
	l.phase = Lunch.Phase.AT_DESK
	l.cafe_id = 0
	l.until = now() + l.length
	lunches[p.id] = l
	lunch_logged.emit(p.id, Lunch.Event.DESK_START, p.room_id, int(l.why))
	_schedule(p, l.until)


## Sets the worker off along `route` (to the café, or back to the desk).
func _lunch_go(p: Person, route: TransportNetwork.Route) -> void:
	_active.erase(p.id)
	p.next_tick = -1
	p.leaving = false
	p.lift_rechosen = false
	p.legs = route.legs.duplicate()
	p.leg_index = 0
	p.floor = route.start.x
	p.x = route.start.y
	p.trip_since = now()
	_start_leg(p)


## The trip of a lunch ended where it was going (`travelled`: its length, -1 if unknown).
func _lunch_arrived(p: Person, l: Lunch, travelled: int) -> void:
	if l.phase == Lunch.Phase.GOING:
		var t := rules.get_type(state.get_room(l.cafe_id).type_id)
		if _lunch_eaters(l.cafe_id) >= t.lunch_capacity:
			# Full on arrival (only if its capacity changed on the way): one other café, once.
			var other: Array = [0, null, Lunch.Why.ALL_FULL]
			if not l.rechosen:
				other = _choose_cafe(p, Vector2i(p.floor, p.x), l.cafe_id)
			if other[0] != 0:
				l.cafe_id = other[0]
				l.rechosen = true
				lunch_logged.emit(p.id, Lunch.Event.RECHOSE, l.cafe_id, int(l.why))
				_lunch_go(p, other[1])
			else:
				_lunch_lost(p, l, Lunch.Why.ALL_FULL)
				_lunch_back(p, l)
			return
		l.phase = Lunch.Phase.EATING
		l.eaten = true
		_take_spot(p)
		p.room_since = now()
		var back_by := day_start(day()) + Lunch.RETURN_BY - maxi(travelled, 0)
		l.until = now() + clampi(back_by - now(), Lunch.MIN_STAY, l.length)
		book.record_lunch(l.cafe_id)
		lunch_logged.emit(p.id, Lunch.Event.AT_CAFE, l.cafe_id, int(l.why))
		_schedule(p, l.until)
		return
	# Back at the desk.
	_take_spot(p)
	p.room_since = now()
	if l.eaten:
		lunches.erase(p.id)
		lunched[p.id] = true
		lunch_logged.emit(p.id, Lunch.Event.BACK, p.room_id, int(l.why))
		_schedule(p, _next_leave(p))
	else:
		_lunch_at_desk(p, l)


## The stay is over: they leave the café for their desk.
func _lunch_head_back(p: Person, l: Lunch) -> void:
	_free_spot(p) # (in the café: before the lunch stops making it their place)
	var cafe := l.cafe_id
	l.phase = Lunch.Phase.RETURNING
	l.cafe_id = 0
	l.until = -1
	lunch_logged.emit(p.id, Lunch.Event.LEFT_CAFE, cafe, int(l.why))
	_lunch_back(p, l)


## Sets off back to the desk from where they stand; with no way back they are stranded and leave
## the building, the way stranded workers already do (they come back in as usual).
func _lunch_back(p: Person, l: Lunch) -> void:
	var route := plan_route([Vector2i(p.floor, p.x)] as Array[Vector2i], [stand_point(p)] as Array[Vector2i]) \
			if network.can_route_from(p.floor, p.x) else null
	if route == null:
		unreachable_rooms[p.room_id] = true
		book.record_abandoned()
		_lunch_given_up(p)
		p.legs = []
		p.leg_index = 0
		p.trip_since = -1
		p.state = Person.State.AWAY
		p.spot = -1
		p.room_since = -1
		_schedule(p, now() + RETRY_TICKS)
		return
	_lunch_go(p, route)


## The café is lost (demolished, cut off or full): they head back to their desk and lunch there.
func _lunch_lost(p: Person, l: Lunch, why: Lunch.Why) -> void:
	l.phase = Lunch.Phase.RETURNING
	l.cafe_id = 0
	l.eaten = false
	l.until = -1
	l.why = why
	lunch_logged.emit(p.id, Lunch.Event.RECHOSE, p.room_id, int(why))


## L1: anyone off to lunch still waiting for a lift on their own floor Lunch.MAX_WAIT after setting
## off gives up: out of the queue and back to the desk, to lunch there (TOO_BUSY). In id order.
func _lunch_give_up_waits(t: int) -> void:
	var ids: Array[int] = []
	ids.assign(lunches.keys())
	ids.sort()
	for pid: int in ids:
		var l: Lunch = lunches[pid]
		var p: Person = people.get(pid)
		if p == null or l.phase != Lunch.Phase.GOING or p.state != Person.State.WAITING:
			continue
		var desk := state.get_room(p.room_id)
		if desk == null or p.floor != desk.floor_index or p.trip_since < 0 or t - p.trip_since < Lunch.MAX_WAIT:
			continue
		_lunch_lost(p, l, Lunch.Why.TOO_BUSY)
		_replan(p)


## A stranded worker's lunch ends (they left the building).
func _lunch_given_up(p: Person) -> void:
	var l: Lunch = lunches.get(p.id)
	if l == null:
		return
	lunches.erase(p.id)
	lunched[p.id] = true
	lunch_logged.emit(p.id, Lunch.Event.ABANDONED, p.room_id, int(l.why))


## After a change to the tower: guests of a café that went stop where they stand and head back to
## their desks (those eating were served; those on the way lunch at the desk).
func _sync_lunches() -> void:
	var ids: Array[int] = []
	ids.assign(lunches.keys())
	ids.sort()
	for pid: int in ids:
		var l: Lunch = lunches.get(pid)
		var p: Person = people.get(pid)
		if l == null or p == null or not l.at_cafe_side() or state.get_room(l.cafe_id) != null:
			continue
		if l.about_to_leave():
			l.why = Lunch.Why.CAFE_LOST # still at the desk: they lunch there
			_lunch_at_desk(p, l)
			continue
		if l.phase == Lunch.Phase.GOING:
			_lunch_lost(p, l, Lunch.Why.CAFE_LOST) # re-planned with everyone on the move
			continue
		_free_spot(p)
		var cafe := l.cafe_id
		l.phase = Lunch.Phase.RETURNING
		l.cafe_id = 0
		l.until = -1
		lunch_logged.emit(p.id, Lunch.Event.LEFT_CAFE, cafe, int(l.why))
		# They stand where they were and re-plan with everyone on the move (sync, below).
		p.next_tick = -1
		p.state = Person.State.WALKING
		p.legs = [TransportNetwork.Leg.new(TransportNetwork.LegKind.WALK, p.floor, p.floor, p.x, -1)]
		p.leg_index = 0
		p.trip_since = now()
		_active[p.id] = true


## True once this tower needs format 16 (someone has had a lunch break, now or before loading).
func has_lunches() -> bool:
	return lunch_seen or not lunches.is_empty()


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


# --- the founder (F1) --------------------------------------------------------------------------

## The name shown for a person: Shano for the founder, a custom name, or their role and id.
func person_name(p: Person) -> String:
	if p.kind == Person.Kind.FOUNDER:
		return FOUNDER_NAME
	if names.has(p.id):
		return names[p.id]
	return "%s %d" % [["Office worker", "Resident", "Visitor"][p.kind], p.id]


## Who can be given a name: workers and residents. The founder is always Shano, and visitors
## leave after their visit (a name would vanish with them).
func can_rename(p: Person) -> bool:
	return p != null and p.is_tenant()


## Sets (or, with an empty text, clears) a person's name. Returns "" or why it was refused; a
## refused name leaves the old one in place.
func set_person_name(person_id: int, text: String) -> String:
	var p: Person = people.get(person_id)
	if p == null:
		return "There is no such person in the tower."
	if p.kind == Person.Kind.FOUNDER:
		return "%s's name is permanent." % FOUNDER_NAME
	if not can_rename(p):
		return "Visitors leave after their visit, so they cannot be given a name."
	var n := normalise_name(text)
	if n.is_empty():
		if names.erase(person_id):
			identity_revision += 1
		return ""
	var problem := name_problem(n)
	if problem != "":
		return problem
	if names.get(person_id, "") != n:
		names[person_id] = n
		identity_revision += 1
	return ""


## Leading and trailing spaces removed, runs of spaces collapsed. Other characters are kept as
## typed (a tab or line break is then refused by name_problem, not silently changed).
static func normalise_name(text: String) -> String:
	var out := ""
	var last_space := true
	for ch: String in text:
		if ch == " ":
			if not last_space:
				out += ch
			last_space = true
		else:
			out += ch
			last_space = false
	return out.rstrip(" ")


## Why a normalised, non-empty name is not acceptable ("" = fine).
static func name_problem(n: String) -> String:
	if _name_chars == null:
		_name_chars = RegEx.create_from_string("^[\\p{L}\\p{M}\\p{N}' .&-]+$")
		_non_letters = RegEx.create_from_string("[^\\p{L}]")
	if n.length() > MAX_NAME_LENGTH:
		return "A name can be at most %d characters." % MAX_NAME_LENGTH
	if _name_chars.search(n) == null:
		return "A name may only use letters, digits, spaces and ' - . &"
	if _non_letters.sub(n, "", true).to_lower() == FOUNDER_NAME.to_lower():
		return "%s is the founder's name and is reserved for him." % FOUNDER_NAME
	return ""


## People found by name: the founder (while in the building) when his name matches, then named
## workers and residents in ascending id. Case-insensitive substring; an empty query finds nobody.
func find_people(query: String) -> Array[int]:
	var q := query.strip_edges().to_lower()
	var out: Array[int] = []
	if q.is_empty():
		return out
	if founder() != null and FOUNDER_NAME.to_lower().contains(q):
		out.append(founder_id)
	var ids: Array[int] = []
	ids.assign(names.keys())
	ids.sort()
	for pid: int in ids:
		if String(names[pid]).to_lower().contains(q):
			out.append(pid)
	return out


## The founder while he is in the building, else null.
func founder() -> Person:
	return people.get(founder_id) if founder_id > 0 else null


## When the founder comes in on day `d`.
func founder_arrival_time(d: int) -> int:
	return day_start(d) + FOUNDER_ARRIVE_FROM + hash3(_FOUNDER_SALT, d, 1) % FOUNDER_SPREAD


## M1: his current outing while he is in the building (his task, its room and why), else null.
func founder_outing() -> Outing:
	return outings.get(founder_id) if founder() != null else null


## Why the founder is not in the building ("" while he is).
func founder_absence_reason() -> String:
	if founder() != null:
		return ""
	if not founder_day.can_enter():
		return "%s can't come in: the tower has no lobby to enter by." % FOUNDER_NAME
	var at := founder_arrival_time(day())
	if now() < at:
		return "%s has not arrived yet today. He comes in at about 09:00." % FOUNDER_NAME
	return "%s has gone home for the day. He will be back at about 09:00 tomorrow." % FOUNDER_NAME


## At his arrival time he sets off from the street for his desk, under his own id (issued the
## first time). Never while he is already in the building.
func _founder_arrives(t: int) -> void:
	if not founder_visits or t != founder_arrival_time(day()) or founder() != null:
		return
	if not founder_day.can_enter() or founder_day.pick_desk() == 0:
		return
	var new_id := founder_id == 0
	var pid := next_person_id if new_id else founder_id
	var p := Person.new(pid, Person.Kind.FOUNDER, founder_day.pick_desk())
	people[p.id] = p
	if new_id:
		founder_id = pid
		next_person_id += 1
	if not founder_day.arrive(p):
		people.erase(p.id) # could not get in after all; he tries again tomorrow
		outings.erase(p.id)


## M1: sets the founder off along `route` to `room_id` (FounderDay has recorded the outing).
func _founder_set_off(p: Person, room_id: int, route: TransportNetwork.Route) -> void:
	if p.state == Person.State.IN_ROOM:
		_free_spot(p)
	_active.erase(p.id)
	p.next_tick = -1
	p.room_id = room_id
	p.leaving = false
	p.lift_rechosen = false
	p.legs = route.legs.duplicate()
	p.leg_index = 0
	p.floor = route.start.x
	p.x = route.start.y
	p.trip_since = now()
	_start_leg(p)


## M1: the founder sets off home from where he is; with no way out he is taken out of the building
## (stranded, the way visitors are) and comes back tomorrow.
func _founder_leave(p: Person) -> void:
	outings.erase(p.id)
	var route := plan_route([Vector2i(p.floor, p.x)] as Array[Vector2i], network.lobby_points, on_street(p)) \
			if network.can_route_from(p.floor, p.x) else null
	if route == null:
		_remove_person(p)
		return
	if p.state == Person.State.IN_ROOM:
		_free_spot(p)
	_active.erase(p.id)
	p.next_tick = -1
	p.leaving = true
	p.lift_rechosen = false
	p.legs = route.legs.duplicate()
	p.leg_index = 0
	p.trip_since = now()
	_start_leg(p)


## M1: his trip can't go on (its room went, or can't be reached from here): he decides again from
## where he stands.
func _founder_redirect(p: Person) -> void:
	_active.erase(p.id)
	for car: LiftCar in cars.values():
		car.remove_person(p.id)
	p.legs = []
	p.leg_index = 0
	p.trip_since = -1
	if p.state != Person.State.IN_ROOM:
		p.state = Person.State.WALKING
	founder_day.redirect(p)


# --- keeping up with the tower ----------------------------------------------------------------

## U4d: how many people are on stair flight `room_id` (climbing it) or crossing its bays (walking
## or standing on either storey it joins) right now. A flight moves only when this is 0, so
## nobody is ever left on a storey cell that stops existing.
func people_on_flight(room_id: int) -> int:
	var r := state.get_room(room_id)
	if r == null:
		return 0
	var n := 0
	for p: Person in people.values():
		if p.state == Person.State.ON_STAIRS:
			var leg := p.current_leg()
			if leg != null and leg.link_id == room_id:
				n += 1
		elif p.state in [Person.State.WALKING, Person.State.WAITING] and r.spans_floor(p.floor):
			var bay := p.x / TransportNetwork.X_UNITS_PER_BAY
			if bay >= r.bay and bay < r.end_bay():
				n += 1
	return n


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
	_apply_zones()
	_sync_population()
	_sync_lunches()
	_sync_tenancy()
	_sync_takings()
	# U4: people at home or at work stand at their room's arrival point, which moves when a
	# shaft is built over (or removed from) its centre. Drawing only: nobody re-plans.
	for p: Person in people.values():
		if p.state == Person.State.IN_ROOM and state.get_room(p.room_id) != null:
			var o: Outing = outings.get(p.id)
			if o != null and o.goal_x >= 0 and not network.is_walkable(state.get_room(p.room_id).floor_index, o.goal_x):
				o.goal_x = -1 # the landing he stood at went: he stands in the room itself
			var pt := stand_point(p)
			p.floor = pt.x
			p.x = pt.y
	founder_day.forget_missing()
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
			# Finish the flight; it still exists. If the rest of the route no longer fits (B3.3:
			# it boards a lift at a floor the shaft now passes), re-plan at the top.
			if p.leg_index + 1 < p.legs.size() and SimRestore.route_problem(self, p) != "":
				p.legs.resize(p.leg_index + 1)
			continue
		if p.state == Person.State.ON_STAIRS:
			var leg := p.current_leg()
			p.floor = leg.floor
		_replan(p)
	# Riders keep their ride, but the rest of their route may no longer fit (a floor they would
	# walk was cut, a flight moved or went): they then re-plan when they get off (found in U4d).
	var riders: Array[int] = []
	for p: Person in people.values():
		if p.state == Person.State.RIDING and p.leg_index + 1 < p.legs.size():
			riders.append(p.id)
	riders.sort()
	for pid: int in riders:
		var p: Person = people[pid]
		if SimRestore.route_problem(self, p) != "":
			p.legs.resize(p.leg_index + 1)
	_visitor_day = -1 # replanned next tick (cafés may have changed)


## Hotfix (James 8293104018): today's takings follow the tower's changes. A café that has gone keeps
## what it earned today, set aside by its type for the day's close (DayBook.closed), so the id-keyed
## maps only ever name rooms that exist (a save names nothing that is gone); an undo that brings the
## same room back (ids are never reused) gives its takings back to it.
func _sync_takings() -> void:
	var ids: Array[int] = []
	for id: int in book.visits:
		if not ids.has(id):
			ids.append(id)
	for id: int in book.lunch_visits:
		if not ids.has(id):
			ids.append(id)
	ids.sort()
	for id: int in ids:
		if state.get_room(id) != null:
			continue
		var type_id: String = _room_types.get(id, "")
		assert(type_id != "", "café %d earned today but its type was never seen" % id)
		var e: Array = book.closed.get(id, [type_id, 0, 0])
		e[1] = int(e[1]) + int(book.visits.get(id, 0))
		e[2] = int(e[2]) + int(book.lunch_visits.get(id, 0))
		book.closed[id] = e
		book.visits.erase(id)
		book.lunch_visits.erase(id)
	var back: Array[int] = []
	back.assign(book.closed.keys())
	back.sort()
	for id: int in back:
		var room := state.get_room(id)
		var e: Array = book.closed[id]
		if room == null or room.type_id != String(e[0]):
			continue
		if int(e[1]) > 0:
			book.visits[id] = int(book.visits.get(id, 0)) + int(e[1])
		if int(e[2]) > 0:
			book.lunch_visits[id] = int(book.lunch_visits.get(id, 0)) + int(e[2])
		book.closed.erase(id)
	_remember_room_types()


func _remember_room_types() -> void:
	_room_types.clear()
	for r: RoomInstance in state.rooms():
		_room_types[r.id] = r.type_id


## B3.3: after a zone change nobody may wait for a car at a floor its shaft passes, or ride
## towards one. People queued there re-plan (sync re-plans everyone waiting). Riders bound for a
## skipped floor get off at the next floor the shaft stops at beyond it, in their direction of
## travel (there always is one: the shaft's end is always served), and re-plan from there; the
## ride they boarded for is no longer timed as completed. Unzoned shafts are untouched.
func _apply_zones() -> void:
	for lid: int in _car_order:
		var r := state.get_room(lid)
		if r == null or r.skip.is_empty():
			continue
		var car: LiftCar = cars[lid]
		var changed := false
		for pid: int in car.passengers:
			var p: Person = people[pid]
			var leg := p.current_leg()
			if r.stops_at(leg.to_floor):
				continue
			var d := signi(leg.to_floor - leg.floor)
			if d == 0:
				d = car.dir if car.dir != 0 else 1
			var to := leg.to_floor + d
			while not r.stops_at(to) and r.spans_floor(to):
				to += d
			if not r.stops_at(to):
				# Not possible while the ends are served; kept safe: the nearest end.
				to = r.top_floor() if d > 0 else r.floor_index
			p.legs[p.leg_index] = TransportNetwork.Leg.new(leg.kind, leg.floor, to, leg.x, leg.link_id)
			p.legs.resize(p.leg_index + 1)
			p.boarded_at = -1
			changed = true
		for wf: int in car.waiting.keys():
			if not r.stops_at(wf):
				car.waiting.erase(wf)
				changed = true
		if changed:
			car.rebuild_cache(people)
			car.recommit_exits(people)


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
		# The stop is over: nobody is mid-transfer any more (P2-DESIGN 7.2).
		car.batch.clear()
		car.end_transfer()
		car.stop_dir = 0
	var put_off: Array[int] = []
	for pid: int in car.passengers:
		var p: Person = people[pid]
		var leg := p.current_leg()
		var from := clampi(leg.floor, car.bottom, car.top)
		if from == clampi(leg.to_floor, car.bottom, car.top):
			# Cut to nothing (B3.2 review): what is left of the ride would start and end on one
			# floor, so they get off there and go on by a new route.
			put_off.append(pid)
			continue
		if not car.serves(leg.floor):
			# They got on at a floor that is gone (found by B3.2's dense-rush run): their ride
			# now counts from the nearest end, and it is no longer the ride they boarded for.
			leg = TransportNetwork.Leg.new(leg.kind, from, leg.to_floor, leg.x, leg.link_id)
			p.legs[p.leg_index] = leg
			p.floor = from
			p.boarded_at = -1
		if not car.serves(leg.to_floor):
			var end := clampi(leg.to_floor, car.bottom, car.top)
			p.legs[p.leg_index] = TransportNetwork.Leg.new(leg.kind, leg.floor, end, leg.x, leg.link_id)
			# After getting off they re-plan from that floor.
			p.legs.resize(p.leg_index + 1)
			# The ride they boarded for can no longer be completed: stop timing it, so getting
			# off at the new end is not recorded as a completed ride. (Their trip continues and
			# counts as re-planned or, with no way on, abandoned.)
			p.boarded_at = -1
	for pid: int in put_off:
		var p: Person = people[pid]
		car.remove_person(pid)
		p.floor = clampi(p.current_leg().floor, car.bottom, car.top)
		p.boarded_at = -1
		p.state = Person.State.WALKING
		p.legs.resize(p.leg_index) # the ride is over; sync re-plans everyone walking
	# Waiting people on floors no longer served re-plan (done by sync for all waiters).
	for wf: int in car.waiting.keys():
		if not car.serves(wf):
			car.waiting.erase(wf)
	car.rebuild_cache(people)
	# Car still stopped at a served floor: every rider now due out here (a ride cut down to this
	# floor included) is committed first, then the boarders still queued here (review 7980106966).
	if car.door == LiftCar.Door.OPEN:
		car.recommit_exits(people)


func _remove_car(car: LiftCar) -> void:
	var f := clampi(roundi(car.floor_position()), car.bottom, car.top)
	# A copy: re-planning takes each rider out of the car's own list.
	for pid: int in car.passengers.duplicate():
		var p: Person = people.get(pid)
		if p == null:
			continue
		p.floor = f
		p.state = Person.State.WALKING
		_replan(p)
	cars.erase(car.lift_id)


## Removes the people of rooms that no longer exist and makes sure every let unit has its full
## household or staff (a unit is only ever let or emptied as a whole, so this is a safeguard).
func _sync_population() -> void:
	var counts: Dictionary[int, int] = {}
	for pid: int in people.keys():
		var p: Person = people.get(pid)
		if p == null:
			continue
		if state.get_room(p.room_id) == null:
			if p.kind == Person.Kind.FOUNDER and p.state == Person.State.IN_ROOM:
				_founder_redirect_from_removed(p)
			elif p.kind != Person.Kind.FOUNDER:
				_remove_person(p) # (the founder on the way re-plans with everyone moving)
		elif p.is_tenant():
			counts[p.room_id] = counts.get(p.room_id, 0) + 1
	var ids: Array[int] = []
	ids.assign(tenancy.keys())
	ids.sort()
	for rid: int in ids:
		var r := state.get_room(rid)
		if r != null and tenancy[rid].let:
			_add_occupants(r, rules.get_type(r.type_id).occupants - counts.get(rid, 0), false)
	unreachable_rooms.clear()


## M1: the room he stood in was demolished: he stands where he was, and decides again from there
## once the tower is up to date (or, with no floor left under him, leaves for the day).
func _founder_redirect_from_removed(p: Person) -> void:
	_free_spot(p)
	p.next_tick = -1
	p.state = Person.State.WALKING
	p.legs = [TransportNetwork.Leg.new(TransportNetwork.LegKind.WALK, p.floor, p.floor, p.x, -1)]
	p.leg_index = 0
	p.trip_since = now()
	_active[p.id] = true


# --- occupancy --------------------------------------------------------------------------------

func _is_unit(r: RoomInstance) -> bool:
	return rules.get_type(r.type_id).occupants > 0


## True when someone can walk (and ride) from a lobby to the unit.
func _reachable(room_id: int) -> bool:
	if network.lobby_points.is_empty():
		return false
	return network.find_route(network.lobby_points, [_room_point(room_id)] as Array[Vector2i]) != null


## After a change to the tower: track new and removed units, plan move-ins for vacant units that
## can now be reached (and cancel them for those that can't), and note when let units are cut off.
func _sync_tenancy() -> void:
	for rid: int in tenancy.keys():
		if state.get_room(rid) == null:
			tenancy.erase(rid)
	var rooms := state.rooms()
	rooms.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	for r: RoomInstance in rooms:
		if not _is_unit(r):
			continue
		if not tenancy.has(r.id):
			tenancy[r.id] = Tenancy.new()
		_review_unit(r.id)
	_update_next_move_in()


func _review_unit(rid: int) -> void:
	var tn: Tenancy = tenancy[rid]
	var reach := _reachable(rid)
	if tn.let:
		if reach:
			tn.cut_off_since = -1
		elif tn.cut_off_since < 0:
			tn.cut_off_since = now()
	elif not reach:
		tn.move_in_at = -1
	elif tn.move_in_at < 0:
		tn.move_in_at = now() + MOVE_IN_MIN + hash3(rid, now(), 11) % MOVE_IN_SPREAD


func _update_next_move_in() -> void:
	_next_move_in = -1
	for tn: Tenancy in tenancy.values():
		if not tn.let and tn.move_in_at >= 0 and (_next_move_in < 0 or tn.move_in_at < _next_move_in):
			_next_move_in = tn.move_in_at


func _process_move_ins(t: int) -> void:
	var ids: Array[int] = []
	ids.assign(tenancy.keys())
	ids.sort()
	for rid: int in ids:
		var tn: Tenancy = tenancy[rid]
		if not tn.let and tn.move_in_at >= 0 and tn.move_in_at <= t:
			_move_in(rid)
	_update_next_move_in()


## The unit is let: its household or staff arrive from the street, a few seconds apart.
func _move_in(rid: int) -> void:
	var tn: Tenancy = tenancy[rid]
	tn.let = true
	tn.move_in_at = -1
	tn.cut_off_since = -1
	book.move_ins += 1
	var r := state.get_room(rid)
	_add_occupants(r, rules.get_type(r.type_id).occupants, true)


## Creates `n` occupants for a let unit. `arriving`: they come in from the street now (staff only
## during the working day); otherwise residents start at home and staff the next morning.
func _add_occupants(r: RoomInstance, n: int, arriving: bool) -> void:
	var kind := Person.Kind.RESIDENT if rules.get_type(r.type_id).category == RESIDENTIAL_CATEGORY else Person.Kind.WORKER
	var sod := state.clock.second_of_day()
	for i in maxi(n, 0):
		var p := Person.new(next_person_id, kind, r.id)
		next_person_id += 1
		people[p.id] = p
		_add_member(p)
		p.state = Person.State.AWAY
		if arriving and (kind == Person.Kind.RESIDENT or (sod >= STAFF_START_FROM and sod < STAFF_START_UNTIL)):
			_schedule(p, now() + 1 + i * 20)
		elif not arriving and kind == Person.Kind.RESIDENT and _reachable(r.id):
			p.state = Person.State.IN_ROOM
			var pt := _room_point(r.id)
			p.floor = pt.x
			p.x = pt.y
			_take_spot(p) # already at home: drawn in place (room_since stays -1)
			_schedule(p, _next_leave(p))
		else:
			_schedule(p, _next_arrival(p))


## The tenants leave: everyone belonging to the unit is removed and it becomes vacant.
func _move_out(rid: int) -> void:
	for pid: int in people.keys():
		var p: Person = people.get(pid)
		if p != null and p.room_id == rid and p.is_tenant():
			_remove_person(p)
	var tn: Tenancy = tenancy[rid]
	tn.let = false
	tn.cut_off_since = -1
	tn.move_in_at = -1
	unreachable_rooms.erase(rid)
	tenants_left.emit(rid)


## Lets every vacant unit that can be reached at once, with residents at home and staff due the
## next morning. For QA staging and tests that need a lived-in tower; play never calls it.
func stage_full_occupancy() -> void:
	ensure_synced()
	var ids: Array[int] = []
	ids.assign(tenancy.keys())
	ids.sort()
	for rid: int in ids:
		var tn: Tenancy = tenancy[rid]
		if not tn.let and _reachable(rid):
			tn.let = true
			tn.move_in_at = -1
			_add_occupants(state.get_room(rid), rules.get_type(state.get_room(rid).type_id).occupants, false)
	_update_next_move_in()


func is_let(room_id: int) -> bool:
	var tn: Tenancy = tenancy.get(room_id)
	return tn != null and tn.let


## The tick a vacant unit's tenant moves in (-1 = none planned or not a vacant unit).
func move_in_time(room_id: int) -> int:
	var tn: Tenancy = tenancy.get(room_id)
	return tn.move_in_at if tn != null and not tn.let else -1


func units_let() -> int:
	var n := 0
	for tn: Tenancy in tenancy.values():
		if tn.let:
			n += 1
	return n


# --- the daily accounts -----------------------------------------------------------------------

## Midnight: book rent from every let unit, café takings for the visitors served, and upkeep for
## every structure standing, then record the day; then tenants cut off for a whole day leave.
func _close_day(closed_day: int) -> void:
	var r := {}
	for k: String in DayBook.REPORT_INT_KEYS:
		r[k] = 0
	for k: String in DayBook.REPORT_TYPE_KEYS:
		r[k] = {}
	r["day"] = closed_day
	var rooms := state.rooms()
	rooms.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.id < b.id)
	for room: RoomInstance in rooms:
		var t := rules.get_type(room.type_id)
		var up := t.upkeep_for(room.height)
		if up > 0:
			_add_to(r["expenses"], t.id, up)
		if t.occupants > 0:
			_add_to(r["units"], t.id, 1)
			if is_let(room.id):
				_add_to(r["let"], t.id, 1)
				if t.rent_per_day > 0:
					_add_to(r["income"], t.id, t.rent_per_day)
		if t.capacity > 0:
			var v: int = book.visits.get(room.id, 0)
			r["visitors"] += v
			if v > 0 and t.revenue_per_guest > 0:
				_add_to(r["income"], t.id, v * t.revenue_per_guest)
			# L1 (decision A, 8174395992): each lunch guest served pays once, like a visitor.
			var lv: int = book.lunch_visits.get(room.id, 0)
			r["lunch_guests"] += lv
			if lv > 0 and t.revenue_per_guest > 0:
				_add_to(r["income"], t.id, lv * t.revenue_per_guest)
				r["lunch_income"] += lv * t.revenue_per_guest
	# Hotfix: cafés demolished today are paid for the guests they served before they went.
	var gone: Array[int] = []
	gone.assign(book.closed.keys())
	gone.sort()
	for id: int in gone:
		var e: Array = book.closed[id]
		var t := rules.get_type(String(e[0]))
		var v := int(e[1])
		var lv := int(e[2])
		r["visitors"] += v
		r["lunch_guests"] += lv
		if t.revenue_per_guest > 0:
			if v > 0:
				_add_to(r["income"], t.id, v * t.revenue_per_guest)
			if lv > 0:
				_add_to(r["income"], t.id, lv * t.revenue_per_guest)
				r["lunch_income"] += lv * t.revenue_per_guest
	var income := DayBook.sum_of(r["income"])
	var expenses := DayBook.sum_of(r["expenses"])
	var income_before := state.total_income
	var expenses_before := state.total_expenses
	r["unpaid"] = state.settle(income, expenses)
	r["income_booked"] = state.total_income - income_before
	r["expenses_booked"] = state.total_expenses - expenses_before
	r["balance"] = state.balance
	for p: Person in people.values():
		if p.kind == Person.Kind.WORKER:
			r["staff"] += 1
		elif p.kind == Person.Kind.RESIDENT:
			r["residents"] += 1
	book.fill_travel(r)
	r["move_ins"] = book.move_ins
	# Tenants who have had no way in or out for a whole day leave now.
	var ids: Array[int] = []
	ids.assign(tenancy.keys())
	ids.sort()
	for rid: int in ids:
		var tn: Tenancy = tenancy[rid]
		if not tn.let:
			_review_unit(rid)
			continue
		if _reachable(rid):
			tn.cut_off_since = -1
		elif tn.cut_off_since < 0:
			tn.cut_off_since = now()
		elif now() - tn.cut_off_since >= MOVE_OUT_AFTER:
			_move_out(rid)
			r["move_outs"] += 1
	_update_next_move_in()
	book.close(r)
	day_closed.emit(r)


static func _add_to(by_type: Dictionary, type_id: String, amount: int) -> void:
	by_type[type_id] = int(by_type.get(type_id, 0)) + amount


func _remove_person(p: Person) -> void:
	for car: LiftCar in cars.values():
		car.forget_person(p.id)
	_active.erase(p.id)
	if p.state == Person.State.IN_ROOM:
		_free_spot(p)
	if _members.has(p.room_id):
		_members[p.room_id].erase(p.id)
		if _members[p.room_id].is_empty():
			_members.erase(p.room_id)
	names.erase(p.id) # gone for good: their name goes with them
	lunches.erase(p.id)
	lunched.erase(p.id)
	people.erase(p.id)


## L1: every lunch belongs to an office worker in the matching state; a café lunch names a café
## that takes lunch guests and none holds more than its capacity; nobody is both at lunch and done.
func _verify_lunches() -> PackedStringArray:
	var out := PackedStringArray()
	for pid: int in lunches:
		var l: Lunch = lunches[pid]
		var p: Person = people.get(pid)
		if p == null or p.kind != Person.Kind.WORKER or l.person_id != pid:
			out.append("Lunch record %d is not for an office worker." % pid)
			continue
		if lunched.has(pid):
			out.append("Worker %d is at lunch and also done with it." % pid)
		var r := state.get_room(l.cafe_id) if l.cafe_id > 0 else null
		if l.at_cafe_side() != (r != null) or (r != null and rules.get_type(r.type_id).lunch_capacity <= 0):
			out.append("Worker %d's lunch names the wrong café." % pid)
		var in_room := p.state == Person.State.IN_ROOM
		var waits := l.phase == Lunch.Phase.EATING or l.phase == Lunch.Phase.AT_DESK or l.about_to_leave()
		if in_room != waits or (l.until >= 0) != waits or (waits and p.next_tick != l.until):
			out.append("Worker %d's lunch does not match where they are." % pid)
		if l.about_to_leave() and (l.until - now() > Lunch.DECIDE_LEAD or l.eaten or l.rechosen):
			out.append("Worker %d sets off for lunch at an invalid time." % pid)
	var counts := lunch_counts()
	for cid: int in counts:
		var r := state.get_room(cid)
		if r != null and counts[cid] > rules.get_type(r.type_id).lunch_capacity:
			out.append("Café %d has more lunch guests than it takes." % cid)
	return out


# --- spots (P3.1: drawing only, no simulation decision reads them) ------------------------------

## Someone in a room holds one legal spot that nobody else there holds (their own, for workers and
## residents); nobody else holds one; `room_since` is never in the future; the index agrees.
func _verify_spots() -> PackedStringArray:
	var out := PackedStringArray()
	var seen: Dictionary = {}
	var held_count := 0
	for p: Person in people.values():
		if p.state != Person.State.IN_ROOM:
			if p.spot != -1 or p.room_since != -1:
				out.append("Person %d holds a spot outside a room." % p.id)
			continue
		var place := place_of(p)
		var r := state.get_room(place)
		if r == null:
			continue # reported elsewhere
		if p.kind == Person.Kind.FOUNDER and p.spot == -1 and not RoomSpots.shares_spots(rules.get_type(r.type_id)):
			if p.room_since > now():
				out.append("Person %d came into their room in the future." % p.id)
			continue # M1: outside cafés he holds no spot
		if not RoomSpots.is_legal(rules.get_type(r.type_id), p.spot):
			out.append("Person %d holds an invalid spot %d." % [p.id, p.spot])
			continue
		var key := Vector2i(place, p.spot)
		if seen.has(key):
			out.append("Persons %d and %d share spot %d in room %d." % [seen[key], p.id, p.spot, place])
		seen[key] = p.id
		if p.is_tenant() and place == p.room_id and p.spot != own_spot(p):
			out.append("Person %d is not at their own spot." % p.id)
		if p.room_since > now():
			out.append("Person %d came into their room in the future." % p.id)
		if _spot_holders.get(place, {}).get(p.spot, -1) != p.id:
			out.append("Person %d's spot is not on record." % p.id)
	for rid: int in _spot_holders:
		held_count += (_spot_holders[rid] as Dictionary).size()
	if held_count != seen.size():
		out.append("The spot record lists %d spots for %d people in rooms." % [held_count, seen.size()])
	return out

## How many people are inside a room right now: everyone IN_ROOM there holds one spot, except
## (M1) the founder outside cafés, who stands at his point and is counted as well.
func inside_count(room_id: int) -> int:
	var n := (_spot_holders[room_id] as Dictionary).size() if _spot_holders.has(room_id) else 0
	return n + (1 if founder_standing_in() == room_id else 0)


## M1: the room the founder stands in without a spot (an office, flat or lobby), else 0.
func founder_standing_in() -> int:
	var f := founder()
	return f.room_id if f != null and f.state == Person.State.IN_ROOM and f.spot < 0 else 0


## Rooms with anyone inside: room id -> {spot: person id}. Read-only for drawing.
func spot_holders() -> Dictionary:
	return _spot_holders


## The spot that belongs to a worker or resident: their rank, by id, within their unit's people.
func own_spot(p: Person) -> int:
	var m: Array = _members.get(p.room_id, [])
	return m.find(p.id)


func _add_member(p: Person) -> void:
	var m: Array = _members.get(p.room_id, [])
	var i := m.bsearch(p.id)
	if i >= m.size() or m[i] != p.id:
		m.insert(i, p.id)
	_members[p.room_id] = m


func _holders(room_id: int) -> Dictionary:
	if not _spot_holders.has(room_id):
		_spot_holders[room_id] = {}
	return _spot_holders[room_id]


## On coming in: their own spot, or (café guests) the lowest spot nobody present holds.
func _take_spot(p: Person) -> void:
	if p.kind == Person.Kind.FOUNDER and not RoomSpots.shares_spots(rules.get_type(state.get_room(p.room_id).type_id)):
		p.spot = -1 # M1: outside cafés he stands at his point and holds no spot
		return
	var place := place_of(p)
	var held := _holders(place)
	if p.is_tenant() and place == p.room_id:
		p.spot = own_spot(p)
	else:
		var s := 0
		while held.has(s):
			s += 1
		p.spot = s
	held[p.spot] = p.id


func _free_spot(p: Person) -> void:
	if p.spot < 0:
		p.room_since = -1
		return
	var place := place_of(p)
	var held := _holders(place)
	if held.get(p.spot, -1) == p.id:
		held.erase(p.spot)
	if held.is_empty():
		_spot_holders.erase(place)
	p.spot = -1
	p.room_since = -1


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
			p.timer, p.next_tick, p.wait_since, legs, p.boarded_at, p.trip_since, p.spot, p.room_since])
	var cs: Array = []
	for lid: int in _car_order:
		var c := cars[lid]
		var w: Array = []
		var floors: Array[int] = []
		floors.assign(c.waiting.keys())
		floors.sort()
		for f: int in floors:
			w.append([f, c.waiting[f].duplicate()])
		cs.append([c.lift_id, c.pos, c.dir, int(c.door), c.timer, c.held, c.passengers.duplicate(), w,
			c.step, c.crossing, c.stop_dir, c.batch.duplicate(), c.slots.duplicate()])
	var ts: Array = []
	var tids: Array[int] = []
	tids.assign(tenancy.keys())
	tids.sort()
	for rid: int in tids:
		var tn: Tenancy = tenancy[rid]
		ts.append([rid, int(tn.let), tn.move_in_at, tn.cut_off_since])
	var ns: Array = []
	var nids: Array[int] = []
	nids.assign(names.keys())
	nids.sort()
	for nid: int in nids:
		ns.append([nid, names[nid]])
	# F1/N1: SaveCodec leaves "founder_id" and "names" out of files written in an older format
	# (only possible while they are 0 and empty) and puts them back when reading such a file.
	# B3.2: SaveCodec leaves "lift_rechosen" out of files older than format 11 (only possible
	# while it is empty) and supplies it empty when reading one.
	var rechosen: Array = []
	for p: Person in people.values():
		if p.lift_rechosen:
			rechosen.append(p.id)
	rechosen.sort()
	# M1: SaveCodec leaves "outings" and "founder_day" out of files older than format 13 (written
	# only before his first task) and SimRestore starts his day afresh when reading one.
	var os: Array = []
	var oids: Array[int] = []
	oids.assign(outings.keys())
	oids.sort()
	for oid: int in oids:
		os.append(outings[oid].to_array())
	# L1: SaveCodec leaves "lunches" out of files older than format 16 (written only before anyone's
	# first lunch break).
	var la: Array = []
	var lids: Array[int] = []
	lids.assign(lunches.keys())
	lids.sort()
	for lid: int in lids:
		la.append(lunches[lid].to_array())
	var done: Array[int] = []
	done.assign(lunched.keys())
	done.sort()
	return {"next_person_id": next_person_id, "people": ps, "cars": cs, "tenancy": ts, "book": book.to_dict(),
		"founder_id": founder_id, "names": ns, "lift_rechosen": rechosen, "outings": os,
		"founder_day": founder_day.to_dict(), "lunches": {"day": lunch_day, "done": Array(done), "active": la}}


## M1: true once the founder has had a task: the tower is saved as format 13 from then on.
func has_founder_day() -> bool:
	return founder_day.used


## B3.2: true once this tower needs format 11: someone has switched lifts at a landing (now, or
## in the game it was loaded from).
func has_lift_rechoices() -> bool:
	return lift_rechoice_seen or has_lift_rechoices_pending()


## B3.2: true while someone is on the way to a lift they re-chose at a landing.
func has_lift_rechoices_pending() -> bool:
	for p: Person in people.values():
		if p.lift_rechosen:
			return true
	return false


## True once the simulation holds something only format 10 can store (the founder or a name).
func has_identity_records() -> bool:
	return founder_id > 0 or not names.is_empty()


# --- queries ----------------------------------------------------------------------------------

func count_in_state(s: Person.State) -> int:
	var n := 0
	for p: Person in people.values():
		if p.state == s:
			n += 1
	return n


## Office staff and residents (everyone but visitors).
func population() -> int:
	var n := 0
	for p: Person in people.values():
		if p.is_tenant():
			n += 1
	return n


func average_wait() -> float:
	return float(wait_ticks_total) / waits_counted if waits_counted > 0 else 0.0


## Consistency check for tests and after loading. Returns problems found (empty = OK).
func verify() -> PackedStringArray:
	var out := PackedStringArray()
	out.append_array(_verify_spots())
	out.append_array(_verify_lunches())
	var placed: Dictionary[int, int] = {}
	var crossers: Dictionary[int, bool] = {}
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
		var tp := car.transfer_problem(people)
		if tp != "":
			out.append("Car %d %s." % [lid, tp])
		if car.crossing > 0:
			if crossers.has(car.crossing):
				out.append("Person %d is crossing the doors of two cars." % car.crossing)
			crossers[car.crossing] = true
		for pid: int in car.passengers:
			placed[pid] = placed.get(pid, 0) + 1
			var p: Person = people.get(pid)
			if p == null or p.state != Person.State.RIDING:
				out.append("Car %d carries person %d who is not riding." % [lid, pid])
			elif not r.stops_at(p.current_leg().to_floor):
				out.append("Person %d rides car %d to floor %d, which it passes." % [pid, lid, p.current_leg().to_floor])
		for f: int in car.waiting:
			for pid: int in car.waiting[f]:
				placed[pid] = placed.get(pid, 0) + 1
				var p: Person = people.get(pid)
				if p == null or p.state != Person.State.WAITING or p.floor != f:
					out.append("Person %d queued at car %d floor %d is not waiting there." % [pid, lid, f])
				if not r.stops_at(f):
					out.append("Person %d is queued at car %d on floor %d, which it passes." % [pid, lid, f])
	var household: Dictionary[int, int] = {}
	for p: Person in people.values():
		if p.is_tenant():
			household[p.room_id] = household.get(p.room_id, 0) + 1
	for r: RoomInstance in state.rooms():
		var t := rules.get_type(r.type_id)
		if t.occupants > 0:
			if not tenancy.has(r.id):
				out.append("Unit %d has no occupancy record." % r.id)
			elif household.get(r.id, 0) != (t.occupants if tenancy[r.id].let else 0):
				out.append("Unit %d has %d occupants but is %s." % [r.id, household.get(r.id, 0), "let" if tenancy[r.id].let else "vacant"])
	for rid: int in tenancy:
		if state.get_room(rid) == null or not _is_unit(state.get_room(rid)):
			out.append("Occupancy record %d is not a unit." % rid)
	for p: Person in people.values():
		if state.get_room(p.room_id) == null:
			out.append("Person %d belongs to a missing room." % p.id)
		var in_car: int = placed.get(p.id, 0)
		if p.state in [Person.State.WAITING, Person.State.RIDING] and in_car != 1:
			out.append("Person %d is %s but appears %d times in lifts." % [p.id, Person.State.keys()[p.state], in_car])
		elif not p.state in [Person.State.WAITING, Person.State.RIDING] and in_car != 0:
			out.append("Person %d appears in a lift while %s." % [p.id, Person.State.keys()[p.state]])
		if p.state == Person.State.IN_ROOM and state.get_room(p.room_id) != null \
				and stand_point(p) != Vector2i(p.floor, p.x):
			out.append("Person %d is counted in their room but stands at (%d, %d)." % [p.id, p.floor, p.x])
		if p.state in [Person.State.WALKING, Person.State.WAITING, Person.State.ON_STAIRS] and not network.is_walkable(p.floor, p.x) \
				and not (on_street(p) and network.is_street_point(p.floor, p.x)):
			out.append("Person %d stands on an unbuilt cell (%d, %d)." % [p.id, p.floor, p.x])
		elif p.state in [Person.State.WALKING, Person.State.WAITING, Person.State.ON_STAIRS, Person.State.RIDING] \
				and state.layout_revision == _layout_seen:
			# Every route must fit the tower as loading would check it (a pending change is
			# applied, and routes re-planned, by the next tick's sync).
			var bad := SimRestore.route_problem(self, p)
			if bad != "":
				out.append(bad)
	return out

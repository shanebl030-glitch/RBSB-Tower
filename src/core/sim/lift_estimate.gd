## B3.1 (docs/B3-TRANSPORT-PROPOSAL.md): how long someone joining a lift queue now would wait,
## estimated from the car's current state only. Deterministic and read-only: it never changes the
## car or anyone in it. Shown in the shaft inspector as an estimate; B3.2 will use it for route
## choice. Times are in ticks (seconds).
##
## The model, in plain words:
## - The car first has to reach the floor heading the right way. If it is idle it comes straight
##   there. If it is already heading there the right way it comes straight there too, stopping at
##   the floors it has to on the way. Otherwise it finishes its sweep (to its farthest request,
##   then back), stopping on the way.
## - People already queued at that floor going the same way are ahead. If more are ahead than the
##   car will have room for, each extra carful costs one round trip.
## - B3.4 (approved 8209922145): on its way here the car first takes people from the queues it
##   reaches before this floor, going the same way, and passes floors once it is full. Those of
##   them still aboard past this floor take its room first, and whoever it leaves behind there
##   boards ahead of this floor on the next trip too. (The first estimate missed this and read
##   7-14 minutes on a saturated shaft whose trips measured 15-140.) Queues reached later are not
##   foreseen from the queues: it is an estimate from the car's state now.
## - B3.4: but when the front of this landing's queue has already waited longer than a whole
##   round trip, cars have been passing it full (people joining upstream after it fill them), so
##   someone joining now is told at least as long as the front has waited. Needs `now`.
## - Then the doors open.
## Where the full-car parts are used (B3.4): the shaft inspector and the lunch café choice, where
## a trip is weighed against a time limit. Everyday route choice passes full_cars = false and keeps
## the B3.2 model exactly (counting full cars there made the b3-rush towers' waits worse).
## Created By Shane BlackbuRn
class_name LiftEstimate
extends RefCounted


## One stop: doors open, the minimum dwell after the last crossing, doors close.
static func stop_ticks() -> int:
	return 2 * LiftCar.DOOR_TICKS + LiftCar.DWELL_TICKS


## A full round trip of the shaft under load: down and up its whole span, a stop at most floors
## (at most one per passenger aboard and one per person boarding), and everyone crossing the doors.
static func round_trip(car: LiftCar) -> int:
	var span := car.top - car.bottom
	var stops := mini(span, car.capacity)
	return 2 * span * car.steps_per_floor + stops * stop_ticks() + 2 * car.capacity * LiftCar.TRANSFER_TICKS


## The estimated wait for someone joining the queue at `floor` to travel in `dir` (+1 up, -1 down).
## `ahead`: how many are in front of them; -1 counts everyone already queued there going `dir`.
## `now`: the current tick, for the front-of-queue check (B3.4); -1 leaves it out.
## `full_cars` (B3.4): count cars arriving full (upstream queues, the front-of-queue floor). False
## gives the B3.2 model exactly; everyday route choice uses that (see TowerSim.live_wait_fn).
static func wait_for(car: LiftCar, people: Dictionary, floor: int, dir: int, ahead: int = -1, now: int = -1,
		full_cars: bool = true) -> int:
	return int(breakdown(car, people, floor, dir, ahead, now, full_cars)["wait"])


## The estimate and its parts, for explaining it: wait (ticks), ahead (people in front), free
## (room the car will have on arrival), stops (on the way), away (true if it finishes a sweep
## elsewhere first), upstream (people queued on the floors it reaches first, going this way and
## riding past here: B3.4), extra_trips (round trips spent on the carfuls ahead) and front_waited
## (how long the front of this landing's queue has waited, when over a round trip: B3.4).
static func breakdown(car: LiftCar, people: Dictionary, floor: int, dir: int, ahead: int = -1, now: int = -1,
		full_cars: bool = true) -> Dictionary:
	if ahead < 0:
		ahead = queued(car, people, floor, dir)
	var at := car.floor_position()
	var spf := car.steps_per_floor
	var reach := 0.0
	var free := car.capacity
	var toward := signi(floor - roundi(at * 1000.0) / 1000.0) if absf(floor - at) > 0.001 else 0
	var stops := 0
	var away := false
	var leg_from := at # where the car starts its last run to this floor, heading `dir`
	if car.dir == 0 or (car.dir == dir and (toward == dir or toward == 0)):
		# Idle, or already coming this way: straight there, stopping where it must on the way.
		stops = _stops_between(car, at, float(floor))
		reach = absf(floor - at) * spf + stops * stop_ticks()
		if car.dir == dir:
			free = car.capacity - _staying_past(car, floor, dir)
	else:
		# Heading elsewhere: finish the sweep to the farthest request, then come back.
		away = true
		var end := _sweep_end(car, at)
		leg_from = end
		stops = _stops_between(car, at, end) + _stops_between(car, end, float(floor))
		reach = (absf(end - at) + absf(end - floor)) * spf + stops * stop_ticks()
	# B3.4: the queues it reaches first on that run take its room (going this way, riding past here).
	var upstream := 0
	if full_cars and (toward == dir or away or car.dir == 0):
		upstream = _riding_past(car, people, leg_from, floor, dir)
	var arrive_free := maxi(0, free - upstream)
	var left_behind := maxi(0, upstream - free)
	var trips := 0
	var room := arrive_free
	var still_ahead := ahead
	# Each round trip: the people left upstream board first, then this floor's queue in order.
	while still_ahead >= room and trips < MAX_TRIPS:
		still_ahead -= room
		trips += 1
		var upstream_now := mini(left_behind, car.capacity)
		left_behind -= upstream_now
		room = car.capacity - upstream_now
	var wait := int(ceil(reach)) + trips * round_trip(car) + LiftCar.DOOR_TICKS
	var front := _front_waited(car, people, floor, dir, now if full_cars else -1)
	if front > round_trip(car):
		wait = maxi(wait, front)
	else:
		front = 0
	return {"wait": wait, "ahead": ahead, "free": arrive_free, "stops": stops, "away": away,
		"extra_trips": trips, "upstream": upstream, "front_waited": front}


## How long the first person queued at `floor` going `dir` has waited (0 without `now`).
static func _front_waited(car: LiftCar, people: Dictionary, floor: int, dir: int, now: int) -> int:
	if now < 0:
		return 0
	for pid: int in car.waiting.get(floor, []):
		var p: Person = people.get(pid)
		if p != null and p.lift_direction() == dir:
			return maxi(0, now - p.wait_since)
	return 0


## The most round trips the estimate counts (it stays finite on an impossible queue).
const MAX_TRIPS := 200


## People queued on the floors from `from` (inclusive when the car is standing there) up to, but
## not including, `floor`, travelling in `dir` to a floor beyond `floor`: still aboard when the car
## reaches `floor`.
static func _riding_past(car: LiftCar, people: Dictionary, from: float, floor: int, dir: int) -> int:
	var n := 0
	for wf: int in car.waiting:
		var ahead_of_here := (wf - floor) * -dir # > 0: reached before `floor` when heading `dir`
		if ahead_of_here <= 0:
			continue
		var past_start := (wf - from) * dir # >= 0: on or after where the run starts
		if past_start < -0.001:
			continue
		for pid: int in car.waiting[wf]:
			var p: Person = people.get(pid)
			if p == null or p.lift_direction() != dir:
				continue
			var to := p.current_leg().to_floor
			if signi(to - floor) == dir:
				n += 1
	return n


## People queued at `floor` to travel in `dir`.
static func queued(car: LiftCar, people: Dictionary, floor: int, dir: int) -> int:
	var n := 0
	for pid: int in car.waiting.get(floor, []):
		var p: Person = people.get(pid)
		if p != null and p.lift_direction() == dir:
			n += 1
	return n


## Distinct request floors (passenger destinations or waiting people) strictly between a and b.
static func _stops_between(car: LiftCar, a: float, b: float) -> int:
	var lo := minf(a, b)
	var hi := maxf(a, b)
	var floors := {}
	for pid: int in car.passengers:
		var to: int = car.people_dest_cache.get(pid, LiftCar.NO_FLOOR)
		if to > lo + 0.001 and to < hi - 0.001:
			floors[to] = true
	for wf: int in car.waiting:
		if not (car.waiting[wf] as Array).is_empty() and wf > lo + 0.001 and wf < hi - 0.001:
			floors[wf] = true
	return floors.size()


## Passengers who will still be aboard after the car passes `floor` going `dir`.
static func _staying_past(car: LiftCar, floor: int, dir: int) -> int:
	var n := 0
	for pid: int in car.passengers:
		var to: int = car.people_dest_cache.get(pid, floor)
		if signi(to - floor) == dir:
			n += 1
	return n


## The farthest request in the car's current direction (its current position if none).
static func _sweep_end(car: LiftCar, at: float) -> float:
	var end := at
	for pid: int in car.passengers:
		var to: int = car.people_dest_cache.get(pid, roundi(at))
		if car.dir > 0:
			end = maxf(end, to)
		else:
			end = minf(end, to)
	for wf: int in car.waiting:
		if (car.waiting[wf] as Array).is_empty():
			continue
		if car.dir > 0 and wf > at:
			end = maxf(end, wf)
		elif car.dir < 0 and wf < at:
			end = minf(end, wf)
	return end

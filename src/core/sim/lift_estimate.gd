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
## - Then the doors open.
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
static func wait_for(car: LiftCar, people: Dictionary, floor: int, dir: int, ahead: int = -1) -> int:
	return int(breakdown(car, people, floor, dir, ahead)["wait"])


## The estimate and its parts, for explaining it: wait (ticks), ahead (people in front), free
## (room the car will have on arrival), stops (on the way), away (true if it finishes a sweep
## elsewhere first) and extra_trips (round trips spent on the carfuls ahead).
static func breakdown(car: LiftCar, people: Dictionary, floor: int, dir: int, ahead: int = -1) -> Dictionary:
	if ahead < 0:
		ahead = queued(car, people, floor, dir)
	var at := car.floor_position()
	var spf := car.steps_per_floor
	var reach := 0.0
	var free := car.capacity
	var toward := signi(floor - roundi(at * 1000.0) / 1000.0) if absf(floor - at) > 0.001 else 0
	var stops := 0
	var away := false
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
		stops = _stops_between(car, at, end) + _stops_between(car, end, float(floor))
		reach = (absf(end - at) + absf(end - floor)) * spf + stops * stop_ticks()
	var trips := 0
	if ahead >= free:
		trips = 1 + (ahead - free) / car.capacity
	return {"wait": int(ceil(reach)) + trips * round_trip(car) + LiftCar.DOOR_TICKS, "ahead": ahead,
		"free": free, "stops": stops, "away": away, "extra_trips": trips}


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

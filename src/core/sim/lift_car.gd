## One lift car under collective control (see docs/SIMULATION.md). Hall calls are the people
## waiting on each floor; car calls are the passengers' destinations. Nothing else is stored,
## so the calls can never disagree with the people.
class_name LiftCar
extends RefCounted

enum Door { CLOSED, OPENING, OPEN, CLOSING }

const DOOR_TICKS := 9
## Minimum time the doors stay open, plus one tick per person getting on or off.
const DWELL_TICKS := 15
const TRANSFER_TICKS := 3
## Doors never stay open longer than this for late arrivals (they wait for the next stop).
const MAX_HOLD_TICKS := 90
## "No request anywhere", from _nearest_request. Outside every possible floor index (basements
## are negative, so -1 is B1 and must never double as a sentinel).
const NO_FLOOR := -(1 << 30)

var lift_id: int
var bottom: int
var top: int
var capacity: int
## Steps per floor (= seconds per floor); `pos` counts steps from the bottom floor.
var steps_per_floor: int
var pos: int = 0
var dir: int = 0
var door: Door = Door.CLOSED
var timer: int = 0
## Ticks the doors have been open at this stop (bounded by MAX_HOLD_TICKS).
var held: int = 0
var passengers: Array[int] = []
## floor -> waiting person ids, in arrival order.
var waiting: Dictionary[int, Array] = {}
## Destination floor of each passenger (kept in step with `passengers`).
var people_dest_cache: Dictionary[int, int] = {}


func _init(p_lift_id: int, p_bottom: int, p_top: int, p_capacity: int, p_steps: int) -> void:
	lift_id = p_lift_id
	bottom = p_bottom
	top = p_top
	capacity = p_capacity
	steps_per_floor = p_steps


func at_floor() -> bool:
	return pos % steps_per_floor == 0


## The floor the car is at, or the last floor it passed.
func floor_index() -> int:
	return bottom + pos / steps_per_floor


## Position in floors as a float, for drawing (bottom floor = its index).
func floor_position() -> float:
	return bottom + float(pos) / steps_per_floor


func serves(f: int) -> bool:
	return f >= bottom and f <= top


func waiting_count() -> int:
	var n := 0
	for f: int in waiting:
		n += waiting[f].size()
	return n


func add_waiting(person: Person) -> void:
	var q: Array = waiting.get(person.floor, [])
	q.append(person.id)
	waiting[person.floor] = q


## Rebuilds derived data after loading.
func rebuild_cache(people: Dictionary) -> void:
	people_dest_cache.clear()
	for pid: int in passengers:
		people_dest_cache[pid] = (people[pid] as Person).current_leg().to_floor


func remove_person(person_id: int) -> void:
	passengers.erase(person_id)
	people_dest_cache.erase(person_id)
	for f: int in waiting.keys():
		waiting[f].erase(person_id)
		if waiting[f].is_empty():
			waiting.erase(f)


# --- control ----------------------------------------------------------------------------------

## Advances one tick. People who get off are appended to `arrived`, people who get on to
## `boarded` (their `boarded_at` is set to `now`).
func tick(people: Dictionary, now: int, arrived: Array[Person], boarded: Array[Person] = []) -> void:
	match door:
		Door.OPENING:
			timer -= 1
			if timer <= 0:
				door = Door.OPEN
				held = 0
				timer = DWELL_TICKS + _transfer(people, now, arrived, boarded) * TRANSFER_TICKS
		Door.OPEN:
			timer -= 1
			held += 1
			if timer <= 0:
				# Late arrivals going our way board while there is room (bounded hold time).
				var more := 0
				if held < MAX_HOLD_TICKS:
					more = _transfer(people, now, arrived, boarded)
				if more > 0:
					timer = more * TRANSFER_TICKS
				else:
					door = Door.CLOSING
					timer = DOOR_TICKS
		Door.CLOSING:
			timer -= 1
			if timer <= 0:
				door = Door.CLOSED
				if passengers.is_empty() and not _requests_beyond(floor_index(), dir):
					dir = 0
		Door.CLOSED:
			if at_floor():
				_decide(people)
			else:
				pos += dir


func _decide(people: Dictionary) -> void:
	var f := floor_index()
	if dir == 0:
		var target := _nearest_request(people, f)
		if target == NO_FLOOR:
			return
		if target == f:
			dir = _first_waiting_direction(people, f)
			_open()
			return
		dir = signi(target - f)
	if _should_stop(people, f):
		_open()
		return
	if not _requests_beyond(f, dir):
		if _requests_beyond(f, -dir):
			dir = -dir
			if _should_stop(people, f):
				_open()
				return
		else:
			# Nothing anywhere except possibly here.
			if _has_waiting(f):
				dir = _first_waiting_direction(people, f)
				_open()
			else:
				dir = 0
			return
	# Move one step (bounded by the shaft).
	var next := pos + dir
	if next < 0 or next > (top - bottom) * steps_per_floor:
		dir = 0
		return
	pos = next


func _open() -> void:
	door = Door.OPENING
	timer = DOOR_TICKS


func _should_stop(people: Dictionary, f: int) -> bool:
	for pid: int in passengers:
		if (people[pid] as Person).current_leg().to_floor == f:
			return true
	if passengers.size() >= capacity:
		return false
	for pid: int in waiting.get(f, []):
		if (people[pid] as Person).lift_direction() == dir:
			return true
	return false


func _has_waiting(f: int) -> bool:
	return waiting.has(f) and not waiting[f].is_empty()


func _first_waiting_direction(people: Dictionary, f: int) -> int:
	var q: Array = waiting.get(f, [])
	return (people[q[0]] as Person).lift_direction() if not q.is_empty() else 0


## Any passenger destination or waiting person strictly beyond floor f in direction d.
func _requests_beyond(f: int, d: int) -> bool:
	if d == 0:
		return false
	for pid: int in passengers:
		var to: int = people_dest_cache.get(pid, f)
		if signi(to - f) == d:
			return true
	for wf: int in waiting:
		if signi(wf - f) == d and not waiting[wf].is_empty():
			return true
	return false


## The nearest floor with a passenger destination or a waiting person (ties go upward), or
## NO_FLOOR when there is none.
func _nearest_request(people: Dictionary, f: int) -> int:
	var best := NO_FLOOR
	var best_d := 1 << 30
	var floors: Array[int] = []
	for pid: int in passengers:
		floors.append(people_dest_cache[pid])
	for wf: int in waiting:
		if not waiting[wf].is_empty():
			floors.append(wf)
	floors.sort()
	for g: int in floors:
		var d := absi(g - f)
		# Ties go upward (deterministic).
		if d < best_d or (d == best_d and g > best):
			best = g
			best_d = d
	return best


## Doors open at floor_index(): everyone for this floor gets off, then people going our way
## get on in arrival order while there is room. Returns the number of transfers.
func _transfer(people: Dictionary, now: int, arrived: Array[Person], boarded: Array[Person]) -> int:
	var f := floor_index()
	var moved := 0
	for pid: int in passengers.duplicate():
		var p: Person = people[pid]
		if p.current_leg().to_floor == f:
			passengers.erase(pid)
			people_dest_cache.erase(pid)
			arrived.append(p)
			moved += 1
	# With nothing left ahead, take people the other way instead of leaving them behind.
	if passengers.is_empty() and not _requests_beyond(f, dir):
		var d := _first_waiting_direction(people, f)
		if d != 0:
			dir = d
	var q: Array = waiting.get(f, [])
	var kept: Array = []
	for pid: int in q:
		var p: Person = people[pid]
		if passengers.size() < capacity and (p.lift_direction() == dir or dir == 0):
			if dir == 0:
				dir = p.lift_direction()
			passengers.append(pid)
			people_dest_cache[pid] = p.current_leg().to_floor
			p.state = Person.State.RIDING
			p.boarded_at = now
			boarded.append(p)
			moved += 1
		else:
			kept.append(pid)
	if kept.is_empty():
		waiting.erase(f)
	else:
		waiting[f] = kept
	return moved

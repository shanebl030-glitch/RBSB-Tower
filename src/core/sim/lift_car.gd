## One lift car under collective control (see docs/SIMULATION.md). Hall calls are the people
## waiting on each floor; car calls are the passengers' destinations. Nothing else is stored,
## so the calls can never disagree with the people.
class_name LiftCar
extends RefCounted

enum Door { CLOSED, OPENING, OPEN, CLOSING }

const DOOR_TICKS := 9
## Doors stay open this long after the last person has crossed (P2: transfers come first).
const DWELL_TICKS := 15
## Ticks one person takes to cross the doors. People cross one at a time (P2), so two people
## leaving one after another are this many x-units apart (12.8 px at 1 unit per tick).
const TRANSFER_TICKS := 4
## Doors never stay open longer than this for late arrivals (they wait for the next stop).
const MAX_HOLD_TICKS := 90
## "No request anywhere", from _nearest_request. Outside every possible floor index (basements
## are negative, so -1 is B1 and must never double as a sentinel).
const NO_FLOOR := -(1 << 30)
## `crossing` while someone who just got off is still crossing but no longer exists (they left the
## building or their room was demolished during their transfer): the doors still wait out the
## transfer, and nobody is drawn.
const CROSSING_GONE := -1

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

# --- P2: one person through the doors at a time (all saved; see docs/P2-DESIGN.md section 7) ---
## Ticks left of the current transfer (0 = nobody crossing). Only above 0 while the doors are open.
var step: int = 0
## The person crossing the doors now (0 = nobody): a passenger of this car who just got on, or
## someone who just got off here (then walking from the doors; they keep their slot until the
## transfer ends, for drawing). CROSSING_GONE: someone who got off and no longer exists.
var crossing: int = 0
## Direction decided once when the doors finish opening; 0 whenever the doors are not open.
var stop_dir: int = 0
## Committed batch, fixed when the doors finish opening: exits (in boarding order), then
## boarders (in queue order) up to the room left. Served front first.
var batch: Array[int] = []
## One entry per place in the car: a passenger id or 0. Boarders take the lowest free slot and
## nobody moves when someone leaves (stable drawing; no effect on behaviour).
var slots: Array[int] = []


func _init(p_lift_id: int, p_bottom: int, p_top: int, p_capacity: int, p_steps: int) -> void:
	lift_id = p_lift_id
	bottom = p_bottom
	top = p_top
	capacity = p_capacity
	steps_per_floor = p_steps
	slots.resize(capacity)
	slots.fill(0)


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
	# Someone who just got off keeps "crossing" until their transfer ends, even if they re-plan
	# (the next person still waits their turn); a boarder taken out of the car stops crossing.
	var exiting := crossing == person_id and not passengers.has(person_id)
	if crossing == person_id and passengers.has(person_id):
		crossing = 0
		step = 0
	passengers.erase(person_id)
	people_dest_cache.erase(person_id)
	if not exiting:
		_free_slot(person_id) # someone still crossing out keeps their slot (their saved evidence)
	batch.erase(person_id)
	_drop_waiting(person_id)


## The person no longer exists (left the building, or their room went): as remove_person, and if
## they were still crossing after getting off, the transfer runs out without them.
func forget_person(person_id: int) -> void:
	remove_person(person_id)
	if crossing == person_id:
		_free_slot(person_id)
		crossing = CROSSING_GONE


## Ends any transfer at once (the stop was cut short by a shaft edit).
func end_transfer() -> void:
	if crossing > 0 and not passengers.has(crossing):
		_free_slot(crossing)
	crossing = 0
	step = 0


func _drop_waiting(person_id: int) -> void:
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
				timer = DWELL_TICKS
				_commit_batch(people)
				_serve(people, now, arrived, boarded)
		Door.OPEN:
			held += 1
			var was_crossing := step > 0
			if was_crossing:
				step -= 1
				if step == 0:
					end_transfer()
			# The next person starts as the previous one finishes; the dwell counts only full
			# ticks with nobody crossing.
			if step == 0 and not _serve(people, now, arrived, boarded) and not was_crossing:
				timer -= 1
				if timer <= 0:
					door = Door.CLOSING
					timer = DOOR_TICKS
					stop_dir = 0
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
	var plan := plan_step(people)
	dir = plan.y
	match plan.x:
		PLAN_OPEN:
			_open()
		PLAN_MOVE:
			pos += dir


const PLAN_IDLE := 0
const PLAN_OPEN := 1
const PLAN_MOVE := 2


## What the car does on its next tick while standing at a floor with its doors closed, without
## changing anything: Vector2i(PLAN_IDLE / PLAN_OPEN / PLAN_MOVE, direction afterwards). The
## simulation acts on it; drawing uses it to keep a car passing a floor moving smoothly.
func plan_step(people: Dictionary) -> Vector2i:
	return plan_step_from(people, pos, dir)


## plan_step for the car standing at step `p_pos` (a floor) heading `p_dir`, with everything else as it
## is now. Reads only; plan_step is this at the car's own position.
func plan_step_from(people: Dictionary, p_pos: int, p_dir: int) -> Vector2i:
	var f := bottom + p_pos / steps_per_floor
	var d := p_dir
	if d == 0:
		var target := _nearest_request(people, f)
		if target == NO_FLOOR:
			return Vector2i(PLAN_IDLE, 0)
		if target == f:
			return Vector2i(PLAN_OPEN, _first_waiting_direction(people, f))
		d = signi(target - f)
	if _should_stop(people, f, d):
		return Vector2i(PLAN_OPEN, d)
	if not _requests_beyond(f, d):
		if _requests_beyond(f, -d):
			d = -d
			if _should_stop(people, f, d):
				return Vector2i(PLAN_OPEN, d)
		else:
			# Nothing anywhere except possibly here.
			if _has_waiting(f):
				return Vector2i(PLAN_OPEN, _first_waiting_direction(people, f))
			return Vector2i(PLAN_IDLE, 0)
	# Move one step (bounded by the shaft).
	var next := p_pos + d
	if next < 0 or next > (top - bottom) * steps_per_floor:
		return Vector2i(PLAN_IDLE, 0)
	return Vector2i(PLAN_MOVE, d)


## TI2 timing (drawing only): ticks until this car's doors are open at floor `f` for people going
## `d`, following the car's own rules (tick and plan_step_from) with the calls as they are now, or -1 when
## that is not certain within `horizon` ticks (another stop first, the other direction, idle, leaving).
## Changes nothing. New calls can change what really happens; callers keep a fallback.
func ticks_until_open_for(people: Dictionary, f: int, d: int, horizon: int) -> int:
	var here := at_floor() and floor_index() == f
	match door:
		Door.OPENING:
			return timer if here else -1
		Door.OPEN:
			return 0 if here and stop_dir == d else -1
	var t := 0
	var q := pos
	var dd := dir
	if door == Door.CLOSING:
		t = timer
		if passengers.is_empty() and not _requests_beyond(floor_index(), dir):
			dd = 0
	while t <= horizon:
		if q % steps_per_floor == 0:
			var plan := plan_step_from(people, q, dd)
			if plan.x == PLAN_OPEN:
				var g := bottom + q / steps_per_floor
				if g != f:
					return -1
				var staying := 0
				for pid: int in passengers:
					if people_dest_cache.get(pid, f) != f:
						staying += 1
				var h := _heading_at_open(people, f, plan.y, staying)
				return t + 1 + DOOR_TICKS if (h if h != 0 else 1) == d else -1
			if plan.x != PLAN_MOVE:
				return -1
			dd = plan.y
		q += dd
		t += 1
	return -1


func _open() -> void:
	door = Door.OPENING
	timer = DOOR_TICKS


func _should_stop(people: Dictionary, f: int, d: int) -> bool:
	for pid: int in passengers:
		if (people[pid] as Person).current_leg().to_floor == f:
			return true
	if passengers.size() >= capacity:
		return false
	for pid: int in waiting.get(f, []):
		if (people[pid] as Person).lift_direction() == d:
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


## Fixes the stop's batch when the doors finish opening (P2-DESIGN 7.1): everyone for this
## floor (boarding order), then the stop direction (decided once), then queue members going
## that way, in queue order, up to the room left once the exits are off.
func _commit_batch(people: Dictionary) -> void:
	var f := floor_index()
	batch.clear()
	var staying := 0
	for pid: int in passengers:
		if people_dest_cache.get(pid, f) == f:
			batch.append(pid)
		else:
			staying += 1
	dir = _heading_at_open(people, f, dir, staying)
	stop_dir = dir if dir != 0 else 1
	var room := capacity - staying
	for pid: int in waiting.get(f, []):
		if room <= 0:
			break
		if (people[pid] as Person).lift_direction() == stop_dir:
			batch.append(pid)
			room -= 1


## Riders due out on this floor, in boarding order (P2-DESIGN 7.1's exits).
## The car's heading once its doors finish opening at `f` after arriving heading `heading`, with
## `staying` passengers not getting off there (reads only; _commit_batch and ticks_until_open_for).
func _heading_at_open(people: Dictionary, f: int, heading: int, staying: int) -> int:
	var h := heading
	# With nothing left ahead, take people the other way instead of leaving them behind.
	if staying == 0 and not _requests_beyond(f, h):
		var d := _first_waiting_direction(people, f)
		if d != 0:
			h = d
	if h == 0:
		h = _first_waiting_direction(people, f)
	return h


func due_exits() -> Array[int]:
	var f := floor_index()
	var out: Array[int] = []
	for pid: int in passengers:
		if people_dest_cache.get(pid, NO_FLOOR) == f:
			out.append(pid)
	return out


## Keeps the batch whole after a change under an open stop (a shortened shaft can make a rider
## due out here): every due exit first, in boarding order, then the boarders still valid.
func recommit_exits(people: Dictionary) -> void:
	if door != Door.OPEN or not at_floor():
		batch.clear()
		return
	var q: Array = waiting.get(floor_index(), [])
	var kept: Array[int] = due_exits()
	for pid: int in batch:
		if not passengers.has(pid) and q.has(pid) and people.has(pid) \
				and (people[pid] as Person).lift_direction() == stop_dir:
			kept.append(pid)
	batch = kept


## Starts the next transfer, if any: the batch front, or (batch done) one late arrival going the
## stop direction while there is room and the hold limit allows. Returns true if someone moved.
func _serve(people: Dictionary, now: int, arrived: Array[Person], boarded: Array[Person]) -> bool:
	var f := floor_index()
	var pid := 0
	if not batch.is_empty():
		pid = batch.pop_front()
	elif held < MAX_HOLD_TICKS and passengers.size() < capacity:
		for qid: int in waiting.get(f, []):
			if (people[qid] as Person).lift_direction() == stop_dir:
				pid = qid
				break
	if pid == 0:
		return false
	if passengers.has(pid):
		# They keep their slot until their transfer ends (drawn moving out of it).
		passengers.erase(pid)
		people_dest_cache.erase(pid)
		arrived.append(people[pid])
	else:
		var p: Person = people[pid]
		var q: Array = waiting.get(f, [])
		q.erase(pid)
		if q.is_empty():
			waiting.erase(f)
		passengers.append(pid)
		people_dest_cache[pid] = p.current_leg().to_floor
		slots[slots.find(0)] = pid
		p.state = Person.State.RIDING
		p.boarded_at = now
		boarded.append(p)
	crossing = pid
	step = TRANSFER_TICKS
	timer = DWELL_TICKS # the dwell runs after the last transfer
	return true


func _free_slot(pid: int) -> void:
	var i := slots.find(pid)
	if i >= 0:
		slots[i] = 0


## Fills empty slots with passengers missing from them, in passenger order (used for saves
## made before slots existed).
func assign_missing_slots() -> void:
	for pid: int in passengers:
		if not slots.has(pid):
			slots[slots.find(0)] = pid


## Checks the P2 transfer state against the rest of the car (P2-DESIGN 7.3). Returns "" when
## consistent, else a description of the first problem. Used by TowerSim.verify() and loading.
func transfer_problem(people: Dictionary) -> String:
	if slots.size() != capacity:
		return "has %d slots for a capacity of %d" % [slots.size(), capacity]
	# Someone who just got off holds their slot until their transfer ends: that slot is the saved
	# evidence that they got off THIS car (review 7983061483).
	var exiting := crossing > 0 and step > 0 and not passengers.has(crossing)
	var in_slots: Dictionary[int, bool] = {}
	for v: int in slots:
		if v != 0:
			if in_slots.has(v) or not (passengers.has(v) or (exiting and v == crossing)):
				return "has an invalid slot entry"
			in_slots[v] = true
	var riders_in_slots := in_slots.size() - (1 if exiting and in_slots.has(crossing) else 0)
	if riders_in_slots != passengers.size():
		return "has a passenger without a slot"
	if step < 0 or step > TRANSFER_TICKS:
		return "has an invalid transfer step"
	if (step > 0) != (crossing != 0) or crossing < CROSSING_GONE:
		return "has a transfer step without a person crossing"
	if step > 0 and door != Door.OPEN:
		return "has someone crossing closed doors"
	if stop_dir < -1 or stop_dir > 1 or (stop_dir != 0) != (door == Door.OPEN):
		return "has an invalid stop direction"
	if door == Door.OPEN and dir != 0 and dir != stop_dir:
		return "has a stop direction that differs from its direction"
	if crossing > 0:
		var cp: Person = people.get(crossing)
		if cp == null:
			return "has someone crossing who does not exist"
		if passengers.has(crossing):
			if cp.state != Person.State.RIDING:
				return "has someone crossing on board who is not riding"
		else:
			# Just got off here: on this floor, out of every car and not queued for this one.
			if not slots.has(crossing):
				return "has someone crossing who holds no slot in it (did not just get off)"
			if cp.state == Person.State.RIDING or cp.floor != floor_index() \
					or not cp.state in [Person.State.WALKING, Person.State.ON_STAIRS, Person.State.IN_ROOM, Person.State.AWAY]:
				return "has someone crossing who did not just get off here"
			for wf: int in waiting:
				if waiting[wf].has(crossing):
					return "has someone crossing who is queued"
	var f := floor_index()
	if door == Door.OPEN and at_floor():
		# Off before on (review 7980106966): every rider due out here is still committed.
		for pid: int in due_exits():
			if not batch.has(pid):
				return "has a rider due out who is not in its batch"
	if batch.is_empty():
		return ""
	if door != Door.OPEN or not at_floor():
		return "has a batch with the doors not open"
	var seen: Dictionary[int, bool] = {}
	var exits_done := false
	var last_exit := -1
	var boarders := 0
	var q: Array = waiting.get(f, [])
	var last_q := -1
	for pid: int in batch:
		# The one person who may be crossing and still in the batch: a boarder whose ride a
		# shortened shaft has just cut down to this floor (they get off again after crossing).
		if seen.has(pid) or (pid == crossing and not (passengers.has(pid) and people_dest_cache.get(pid, NO_FLOOR) == f)):
			return "has a duplicated batch entry"
		seen[pid] = true
		if passengers.has(pid):
			var at := passengers.find(pid)
			if exits_done or people_dest_cache.get(pid, NO_FLOOR) != f or at < last_exit:
				return "has an invalid exit in its batch"
			last_exit = at
		else:
			exits_done = true
			var qi := q.find(pid)
			var p: Person = people.get(pid)
			if qi < 0 or qi < last_q or p == null or p.lift_direction() != stop_dir:
				return "has an invalid boarder in its batch"
			last_q = qi
			boarders += 1
	var staying := passengers.size() - (seen.size() - boarders)
	if staying + boarders > capacity:
		return "has more boarders in its batch than room"
	return ""


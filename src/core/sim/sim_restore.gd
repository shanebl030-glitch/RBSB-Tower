## Rebuilds a TowerSim from the data TowerSim.snapshot() produced (as read back from a save
## file). Nothing in the data is trusted: every value is type- and range-checked, every person
## must belong to a room that exists and fits their kind, every route must be a connected chain
## of legs over landings that exist in this tower, every queue and passenger list must agree
## with the people's own states, and the result must pass TowerSim.verify(). Any problem
## rejects the whole simulation with a message; nothing is "repaired".
class_name SimRestore
extends RefCounted

## Bounds that keep hostile data from allocating absurd amounts of memory.
const MAX_PEOPLE := 200_000
const MAX_LEGS := 512
const MAX_PERSON_ID := 1_000_000_000
## Demolished cafés whose takings today wait for the close (far above any real day's demolitions).
const MAX_CLOSED := 10_000


static func restore(state: TowerState, data: Variant) -> Variant:
	if typeof(data) != TYPE_DICTIONARY:
		return "The simulation data has an invalid structure."
	var d: Dictionary = data
	var next_id := JsonInt.to_int(d.get("next_person_id", null))
	if not next_id.ok or next_id.value < 1 or next_id.value > MAX_PERSON_ID:
		return "The simulation has an invalid person counter."
	var raw_people: Variant = d.get("people", null)
	var raw_cars: Variant = d.get("cars", null)
	if typeof(raw_people) != TYPE_ARRAY or typeof(raw_cars) != TYPE_ARRAY:
		return "The simulation data has no people or lift list."
	if (raw_people as Array).size() > MAX_PEOPLE:
		return "The simulation has too many people."

	# F1: the founder's id (0 = not met yet), issued before the counter's current value.
	var fid := JsonInt.to_int(d.get("founder_id", null))
	if not fid.ok or fid.value < 0 or fid.value >= next_id.value:
		return "The simulation has an invalid founder record."

	var sim := TowerSim.new(state, true)
	sim.next_person_id = next_id.value
	sim.founder_id = fid.value
	var now := state.clock.seconds
	# L1: lunch records first (a worker at lunch stands in the café, checked with the people).
	var lunch_problem := _lunch_records(sim, d.get("lunches", null), now)
	if lunch_problem != "":
		return lunch_problem

	# People.
	var per_room: Dictionary[int, int] = {}
	for raw: Variant in raw_people:
		var made: Variant = _person(sim, raw, next_id.value, now)
		if made is String:
			return made
		var p: Person = made
		if sim.people.has(p.id):
			return "The simulation lists person %d twice." % p.id
		sim.people[p.id] = p
		if p.is_tenant():
			per_room[p.room_id] = per_room.get(p.room_id, 0) + 1
	var founder_problem := _check_founder(sim)
	if founder_problem != "":
		return founder_problem
	var lunches_problem := _check_lunches(sim)
	if lunches_problem != "":
		return lunches_problem
	var day_problem := _founder_day(sim, d, now)
	if day_problem != "":
		return day_problem
	var names_problem := _names(sim, d.get("names", null))
	if names_problem != "":
		return names_problem
	var rechosen_problem := _lift_rechosen(sim, d.get("lift_rechosen", null))
	if rechosen_problem != "":
		return rechosen_problem
	var spot_problem := _check_spots(sim)
	if spot_problem != "":
		return spot_problem
	var occupancy: Variant = _tenancy(sim, d.get("tenancy", null), now)
	if occupancy is String:
		return occupancy
	for r: RoomInstance in state.rooms():
		var t := state.rules.get_type(r.type_id)
		var expected_here := t.occupants if sim.is_let(r.id) else 0
		if per_room.get(r.id, 0) != expected_here:
			return "The simulation's occupants of room %d do not match the room." % r.id
	var booked: Variant = _book(sim, d.get("book", null))
	if booked is String:
		return booked

	# Cars: exactly one per lift shaft, in id order.
	if (raw_cars as Array).size() != sim.cars.size():
		return "The simulation's lift cars do not match the lift shafts."
	var expected: Array[int] = []
	expected.assign(sim.cars.keys())
	expected.sort()
	var seen_in_lifts: Dictionary[int, bool] = {}
	for i in expected.size():
		var problem: Variant = _car(sim, raw_cars[i], expected[i], seen_in_lifts)
		if problem is String:
			return problem
	for p: Person in sim.people.values():
		var in_lift := seen_in_lifts.has(p.id)
		if (p.state in [Person.State.WAITING, Person.State.RIDING]) != in_lift:
			return "Person %d's state does not match the lift queues." % p.id
	# P2 transfer state, checked once the queues and passengers are known to agree with people.
	for lid: int in expected:
		var car: LiftCar = sim.cars[lid]
		car.rebuild_cache(sim.people)
		var problem := car.transfer_problem(sim.people)
		if problem != "":
			return "Lift car %d %s." % [lid, problem]

	sim._rebuild_after_restore()
	var problems := sim.verify()
	if not problems.is_empty():
		return "The simulation failed validation: %s" % problems[0]
	return sim


## L1: {"day": the day "done" belongs to (-1 = none yet), "done": [worker id, ...] ascending (lunch
## over today), "active": [[person id, café id, phase, until, length, eaten, rechosen, why], ...]
## ascending}. Structure and ranges here; who they are and where they stand in _check_lunches.
static func _lunch_records(sim: TowerSim, raw: Variant, now: int) -> String:
	if typeof(raw) != TYPE_DICTIONARY or (raw as Dictionary).size() != 3:
		return "The simulation has no valid record of lunch breaks."
	var d: Dictionary = raw
	var day := JsonInt.to_int(d.get("day", null))
	if not day.ok or day.value < -1 or day.value == 0 or day.value > sim.state.clock.day():
		return "The lunch record has an invalid day."
	sim.lunch_day = day.value
	if typeof(d.get("done", null)) != TYPE_ARRAY or typeof(d.get("active", null)) != TYPE_ARRAY:
		return "The lunch record has an invalid structure."
	if (d["done"] as Array).size() > MAX_PEOPLE or (d["active"] as Array).size() > MAX_PEOPLE:
		return "The lunch record is too long."
	var last := 0
	for e: Variant in d["done"]:
		var id := JsonInt.to_int(e)
		if not id.ok or id.value <= last or id.value >= sim.next_person_id:
			return "The lunch record's finished lunches are not in order."
		last = id.value
		sim.lunched[id.value] = true
	last = 0
	var longest := Lunch.LENGTH_MIN + Lunch.LENGTH_SPREAD
	for e: Variant in d["active"]:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 8:
			return "The lunch record has an invalid lunch."
		var a: Array = e
		var pid := _int_at(a, 0, 1, sim.next_person_id - 1)
		var cafe := _int_at(a, 1, 0, MAX_PERSON_ID)
		var phase := _int_at(a, 2, 0, Lunch.Phase.size() - 1)
		var until := _int_at(a, 3, -1, now + longest)
		var length := _int_at(a, 4, Lunch.LENGTH_MIN, longest)
		var eaten := _int_at(a, 5, 0, 1)
		var rechosen := _int_at(a, 6, 0, 1)
		var why := _int_at(a, 7, 0, Lunch.Why.size() - 1)
		if not (pid.ok and cafe.ok and phase.ok and until.ok and length.ok and eaten.ok and rechosen.ok and why.ok):
			return "The lunch record has a lunch with invalid fields."
		if pid.value <= last:
			return "The lunch record's lunches are not in order."
		last = pid.value
		if sim.lunched.has(pid.value):
			return "Worker %d is at lunch and also done with it." % pid.value
		var l := Lunch.new(pid.value, cafe.value, phase.value as Lunch.Phase, length.value, why.value as Lunch.Why)
		l.until = until.value
		l.eaten = eaten.value == 1
		l.rechosen = rechosen.value == 1
		var r := sim.state.get_room(l.cafe_id) if l.cafe_id > 0 else null
		var takes := r != null and sim.rules.get_type(r.type_id).lunch_capacity > 0
		if l.at_cafe_side() != takes or (not l.at_cafe_side() and l.cafe_id != 0):
			return "Worker %d's lunch names a room that is not a café taking lunch guests." % pid.value
		if l.phase == Lunch.Phase.EATING and not l.eaten:
			return "Worker %d is eating but was never served." % pid.value
		if l.phase == Lunch.Phase.AT_DESK and l.eaten:
			return "Worker %d lunches at the desk after eating in a café." % pid.value
		if (l.why == Lunch.Why.NONE) != (l.phase in [Lunch.Phase.GOING, Lunch.Phase.EATING] or l.eaten):
			return "Worker %d's lunch has an invalid reason." % pid.value
		sim.lunches[pid.value] = l
	if sim.lunch_day != sim.state.clock.day() and not sim.lunched.is_empty():
		return "The lunch record's finished lunches belong to another day."
	return ""


## L1: each lunch is an office worker's, in the state its phase needs (travelling to or from the
## café, or in the café or at the desk until its end, woken then); finished lunches are workers';
## no café holds more lunch guests than it takes.
static func _check_lunches(sim: TowerSim) -> String:
	for pid: int in sim.lunched:
		var p: Person = sim.people.get(pid)
		if p == null or p.kind != Person.Kind.WORKER:
			return "The lunch record lists person %d, who is not an office worker." % pid
	for pid: int in sim.lunches:
		var l: Lunch = sim.lunches[pid]
		var p: Person = sim.people.get(pid)
		if p == null or p.kind != Person.Kind.WORKER:
			return "The lunch record has a lunch for person %d, who is not an office worker." % pid
		var waits := l.phase == Lunch.Phase.EATING or l.phase == Lunch.Phase.AT_DESK or l.about_to_leave()
		if waits != (p.state == Person.State.IN_ROOM) or p.state == Person.State.AWAY or p.leaving:
			return "Worker %d's lunch does not match where they are." % pid
		if waits != (l.until >= 0) or (waits and p.next_tick != l.until):
			return "Worker %d's lunch has an invalid end." % pid
		if l.about_to_leave() and (l.until - sim.now() > Lunch.DECIDE_LEAD or l.eaten or l.rechosen):
			return "Worker %d sets off for lunch at an invalid time." % pid
	var counts := sim.lunch_counts()
	for cid: int in counts:
		if counts[cid] > sim.rules.get_type(sim.state.get_room(cid).type_id).lunch_capacity:
			return "Café %d has more lunch guests than it takes." % cid
	return ""


## B3.2: [person id, ...] in strictly ascending id, each someone walking or on the stairs with a
## lift leg still ahead: the leg they re-chose at a landing and will join without re-checking.
static func _lift_rechosen(sim: TowerSim, raw: Variant) -> String:
	if typeof(raw) != TYPE_ARRAY:
		return "The simulation has no list of lift re-choices."
	var last := 0
	for e: Variant in raw:
		var id := JsonInt.to_int(e)
		if not id.ok or id.value <= last:
			return "The simulation's lift re-choices are not in order."
		last = id.value
		var p: Person = sim.people.get(id.value)
		if p == null or not (p.state in [Person.State.WALKING, Person.State.ON_STAIRS]):
			return "The simulation lists person %d as re-choosing a lift, but they are not on the way." % id.value
		var lift_ahead := false
		for i in range(p.leg_index, p.legs.size()):
			if p.legs[i].kind == TransportNetwork.LegKind.LIFT:
				lift_ahead = true
				break
		if not lift_ahead:
			return "The simulation lists person %d as re-choosing a lift, with no lift ahead." % id.value
		p.lift_rechosen = true
	return ""


## N1: [[person id, name], ...] in strictly ascending id, each a live worker or resident (never
## the founder) with a name the game itself would accept, exactly as it would store it.
static func _names(sim: TowerSim, raw: Variant) -> String:
	if typeof(raw) != TYPE_ARRAY:
		return "The simulation has no list of names."
	var last := 0
	for e: Variant in raw:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 2 or typeof(e[1]) != TYPE_STRING:
			return "The simulation has an invalid name entry."
		var id := JsonInt.to_int(e[0])
		if not id.ok or id.value <= last:
			return "The simulation's names are not in order."
		last = id.value
		var p: Person = sim.people.get(id.value)
		if not sim.can_rename(p):
			return "The simulation names person %d, who cannot have a name." % id.value
		var n: String = e[1]
		if n.is_empty() or TowerSim.normalise_name(n) != n or TowerSim.name_problem(n) != "":
			return "The simulation has an invalid name for person %d." % id.value
		sim.names[id.value] = n
	return ""


## M1: the founder's outing and his day ("outings", "founder_day"; absent in files older than
## format 13, when his day starts afresh: decided again a minute after loading). Exactly one
## outing, his, while he is in the building and none otherwise; it names his room, a legal goal
## and reason; he stands where it says, holding a café guest spot in a café and none elsewhere.
static func _founder_day(sim: TowerSim, d: Dictionary, now: int) -> String:
	var f := sim.founder()
	var has_outings := d.has("outings")
	if has_outings != d.has("founder_day"):
		return "The simulation has an incomplete record of the founder's day."
	if has_outings:
		var raw: Variant = d["outings"]
		if typeof(raw) != TYPE_ARRAY or (raw as Array).size() > 1:
			return "The simulation has an invalid list of outings."
		for e: Variant in raw:
			var made: Variant = _outing(sim, e, now)
			if made is String:
				return made
			var o: Outing = made
			sim.outings[o.person_id] = o
		if (f != null) != sim.outings.has(sim.founder_id):
			return "The founder's outing does not match whether he is in the building."
		var day_error := _founder_day_record(sim, d["founder_day"], now)
		if day_error != "":
			return day_error
	if f == null:
		return ""
	var o: Outing = sim.outings.get(f.id)
	var t := sim.rules.get_type(sim.state.get_room(f.room_id).type_id)
	if o != null and o.room_id != f.room_id:
		return "The founder is in a room his task doesn't name."
	if f.state == Person.State.IN_ROOM:
		if Vector2i(f.floor, f.x) != sim.stand_point(f):
			return "The founder is in a room but not standing where his task says."
		var cafe := RoomSpots.shares_spots(t)
		if (cafe and not RoomSpots.is_legal(t, f.spot)) or (not cafe and f.spot != -1):
			return "The founder holds an invalid spot."
		if f.room_since > now:
			return "The founder came into his room in the future."
		if o == null:
			f.next_tick = now + 60 # an older file: he decides afresh a minute after loading
		elif o.until < 0:
			return "The founder is in his task's room but his task has not started."
	elif o != null and o.until >= 0:
		return "The founder is on his way, but his task has already started."
	return ""


## [person id, task, room id, goal x, dwell end, reason, dwell, [detail]].
static func _outing(sim: TowerSim, raw: Variant, now: int) -> Variant:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).size() != 8:
		return "The simulation has an invalid outing."
	var a: Array = raw
	var pid := _int_at(a, 0, 1, MAX_PERSON_ID)
	var task := _int_at(a, 1, 0, Outing.Task.size() - 1)
	var room := _int_at(a, 2, 1, MAX_PERSON_ID)
	var gx := _int_at(a, 3, -1, sim.rules.plot_width * TransportNetwork.X_UNITS_PER_BAY)
	var until := _int_at(a, 4, -1, now + SimClock.SECONDS_PER_DAY)
	var reason := _int_at(a, 5, 0, Outing.Reason.size() - 1)
	var dwell := _int_at(a, 6, 0, 4 * 3600)
	if not (pid.ok and task.ok and room.ok and gx.ok and until.ok and reason.ok and dwell.ok):
		return "The simulation has an outing with invalid fields."
	if pid.value != sim.founder_id or sim.founder() == null:
		return "The simulation has an outing for someone other than the founder."
	var r := sim.state.get_room(room.value)
	if r == null or not FounderDay.is_founder_room(sim.rules.get_type(r.type_id)):
		return "The founder's outing names a room that doesn't exist or he never visits."
	if gx.value >= 0 and not sim.network.is_walkable(r.floor_index, gx.value):
		return "The founder's outing names a place he cannot stand."
	if until.value >= 0 and until.value < now - SimClock.SECONDS_PER_DAY:
		return "The founder's outing has an invalid end."
	if typeof(a[7]) != TYPE_ARRAY or (a[7] as Array).size() > Outing.MAX_DETAIL:
		return "The founder's outing has invalid details."
	var detail: Array[int] = []
	for i in (a[7] as Array).size():
		var v := _int_at(a[7], i, -MAX_PERSON_ID, MAX_PERSON_ID)
		if not v.ok:
			return "The founder's outing has invalid details."
		detail.append(v.value)
	var o := Outing.new(pid.value, task.value as Outing.Task, room.value, reason.value as Outing.Reason, dwell.value, detail, gx.value)
	o.until = until.value
	return o


static func _founder_day_record(sim: TowerSim, raw: Variant, now: int) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return "The simulation has no record of the founder's day."
	var d: Dictionary = raw
	var fd := sim.founder_day
	var desk := JsonInt.to_int(d.get("desk", null))
	var day := JsonInt.to_int(d.get("day", null))
	var breaks := JsonInt.to_int(d.get("breaks", null))
	var secs := JsonInt.to_int(d.get("break_secs", null))
	var last := JsonInt.to_int(d.get("last", null))
	var seen := JsonInt.to_int(d.get("seen", null))
	if not (desk.ok and day.ok and breaks.ok and secs.ok and last.ok and seen.ok):
		return "The record of the founder's day has invalid fields."
	if desk.value != 0:
		var dr := sim.state.get_room(desk.value)
		var dt := sim.rules.get_type(dr.type_id) if dr != null else null
		if not (FounderDay.is_desk_office(dt) or FounderDay.is_lobby(dt)):
			return "The founder's desk is not an office or a lobby."
	if day.value < -1 or day.value > sim.state.clock.day() or breaks.value < 0 or breaks.value > FounderDay.MAX_BREAKS \
			or secs.value < 0 or secs.value > FounderDay.BREAK_TOTAL or last.value < 0 or last.value > MAX_PERSON_ID \
			or seen.value < 0 or seen.value > MAX_PERSON_ID:
		return "The record of the founder's day is out of range."
	fd.desk = desk.value
	fd.day = day.value
	fd.breaks = breaks.value
	fd.break_secs = secs.value
	fd.last = last.value
	fd.seen = seen.value
	# M1-T (format 14; SaveCodec puts 0 into an older file's record before this).
	var stops := JsonInt.to_int(d.get("stops", null))
	if not stops.ok or stops.value < 0 or stops.value > FounderDay.MAX_STOPS - 1:
		return "The founder's circuit is invalid."
	fd.stops = stops.value
	var visits: Variant = d.get("visits", null)
	if typeof(visits) != TYPE_ARRAY or (visits as Array).size() > FounderDay.MAX_VISITS:
		return "The founder's remembered visits are invalid."
	var prev := 0
	for e: Variant in visits:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 2:
			return "The founder's remembered visits are invalid."
		var rid := _int_at(e, 0, prev + 1, MAX_PERSON_ID)
		var at := _int_at(e, 1, 0, now)
		if not (rid.ok and at.ok) or sim.state.get_room(rid.value) == null:
			return "The founder's remembered visits are invalid."
		prev = rid.value
		fd.visits[rid.value] = at.value
	var cools: Variant = d.get("cooldowns", null)
	if typeof(cools) != TYPE_ARRAY or (cools as Array).size() > FounderDay.MAX_COOLDOWNS:
		return "The founder's cooldowns are invalid."
	var last_key := Vector3i(-1, -2, -2)
	for e: Variant in cools:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 4:
			return "The founder's cooldowns are invalid."
		var k := _int_at(e, 0, 0, FounderDay.Cool.size() - 1)
		var ka := _int_at(e, 1, -1, MAX_PERSON_ID)
		var kb := _int_at(e, 2, -1, MAX_PERSON_ID)
		var until := _int_at(e, 3, now + 1, now + 2 * SimClock.SECONDS_PER_DAY)
		if not (k.ok and ka.ok and kb.ok and until.ok):
			return "The founder's cooldowns are invalid."
		var key := Vector3i(k.value, ka.value, kb.value)
		if key <= last_key:
			return "The founder's cooldowns are not in order."
		last_key = key
		fd.cooldowns[key] = until.value
	return ""


## F1: at most one founder, and only under the recorded founder id (which nobody else may use).
static func _check_founder(sim: TowerSim) -> String:
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.FOUNDER and p.id != sim.founder_id:
			return "Person %d claims to be the founder." % p.id
		if p.id == sim.founder_id and p.kind != Person.Kind.FOUNDER:
			return "Person %d has the founder's id." % p.id
	return ""


## P3.1 spots: nobody shares one; workers and residents hold their own (their rank in their unit).
static func _check_spots(sim: TowerSim) -> String:
	var members: Dictionary[int, Array] = {}
	var ids: Array[int] = []
	ids.assign(sim.people.keys())
	ids.sort()
	for pid: int in ids:
		var p := sim.people[pid]
		if p.is_tenant():
			if not members.has(p.room_id):
				members[p.room_id] = []
			members[p.room_id].append(p.id)
	var seen: Dictionary = {}
	for pid: int in ids:
		var p := sim.people[pid]
		if p.state != Person.State.IN_ROOM:
			continue
		var place := sim.place_of(p)
		var key := Vector2i(place, p.spot)
		if seen.has(key):
			return "Persons %d and %d share spot %d in room %d." % [seen[key], p.id, p.spot, place]
		seen[key] = p.id
		if p.is_tenant() and place == p.room_id and members[p.room_id].find(p.id) != p.spot:
			return "Person %d is not at their own spot." % p.id
	return ""


## Occupancy: exactly one entry per unit (room type with occupants), in room id order.
## [room_id, let 0/1, move_in_at, cut_off_since]; a let unit plans no move-in, a vacant unit is
## never cut off, and planned times lie in the future while cut-off times lie in the past.
static func _tenancy(sim: TowerSim, raw: Variant, now: int) -> Variant:
	if typeof(raw) != TYPE_ARRAY:
		return "The simulation has no occupancy list."
	var units: Array[int] = []
	for r: RoomInstance in sim.state.rooms():
		if sim.rules.get_type(r.type_id).occupants > 0:
			units.append(r.id)
	units.sort()
	if (raw as Array).size() != units.size():
		return "The simulation's occupancy does not match the tower's units."
	var latest := now + TowerSim.MOVE_IN_MIN + TowerSim.MOVE_IN_SPREAD
	for i in units.size():
		var e: Variant = raw[i]
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 4:
			return "The simulation has an invalid occupancy entry."
		var a: Array = e
		var rid := JsonInt.to_int(a[0])
		var let := _int_at(a, 1, 0, 1)
		var move_in := _int_at(a, 2, -1, latest)
		var cut := _int_at(a, 3, -1, now)
		if not (rid.ok and let.ok and move_in.ok and cut.ok) or rid.value != units[i]:
			return "The simulation's occupancy does not match the tower's units."
		if let.value == 1 and move_in.value != -1:
			return "Unit %d is let and also expecting a new tenant." % rid.value
		if let.value == 0 and cut.value != -1:
			return "Unit %d is vacant but recorded as cut off." % rid.value
		if move_in.value != -1 and move_in.value <= now:
			return "Unit %d has a move-in time in the past." % rid.value
		var tn := TowerSim.Tenancy.new()
		tn.let = let.value == 1
		tn.move_in_at = move_in.value
		tn.cut_off_since = cut.value
		sim.tenancy[rid.value] = tn
	return true


## Today's figures and the closed days' reports.
static func _book(sim: TowerSim, raw: Variant) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return "The simulation has no daily accounts."
	var d: Dictionary = raw
	if d.size() != 5 or typeof(d.get("visits")) != TYPE_ARRAY or typeof(d.get("today")) != TYPE_ARRAY \
			or typeof(d.get("history")) != TYPE_ARRAY or typeof(d.get("lunch_visits")) != TYPE_ARRAY \
			or typeof(d.get("closed")) != TYPE_ARRAY:
		return "The simulation's daily accounts have an invalid structure."
	var book := sim.book
	var limit := GameRules.MAX_MONEY
	var last_id := 0
	for e: Variant in d["visits"]:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 2:
			return "The daily accounts have an invalid visitor entry."
		var rid := JsonInt.to_int(e[0])
		var n := _int_at(e, 1, 1, MAX_PEOPLE)
		var room := sim.state.get_room(rid.value) if rid.ok else null
		if not n.ok or room == null or rid.value <= last_id or sim.rules.get_type(room.type_id).capacity <= 0:
			return "The daily accounts list visitors for a room that takes none."
		last_id = rid.value
		book.visits[rid.value] = n.value
	last_id = 0
	for e: Variant in d["lunch_visits"]:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 2:
			return "The daily accounts have an invalid lunch guest entry."
		var rid := JsonInt.to_int(e[0])
		var n := _int_at(e, 1, 1, MAX_PEOPLE)
		var room := sim.state.get_room(rid.value) if rid.ok else null
		if not n.ok or room == null or rid.value <= last_id or sim.rules.get_type(room.type_id).capacity <= 0:
			return "The daily accounts list lunch guests for a room that takes none."
		last_id = rid.value
		book.lunch_visits[rid.value] = n.value
	# Hotfix: takings today of cafés demolished since. Each names a room that existed (its id was
	# issued) and is gone, of a type that takes visitors, with something actually earned.
	last_id = 0
	if (d["closed"] as Array).size() > MAX_CLOSED:
		return "The daily accounts list too many demolished cafés."
	for e: Variant in d["closed"]:
		var bad := "The daily accounts list takings for a demolished room that is invalid."
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 4 or typeof(e[1]) != TYPE_STRING:
			return bad
		var rid := _int_at(e, 0, last_id + 1, sim.state.next_id() - 1)
		var v := _int_at(e, 2, 0, MAX_PEOPLE)
		var l := _int_at(e, 3, 0, MAX_PEOPLE)
		var t := sim.rules.get_type(String(e[1]))
		if not (rid.ok and v.ok and l.ok) or v.value + l.value <= 0 or t == null or t.capacity <= 0 \
				or sim.state.get_room(rid.value) != null:
			return bad
		last_id = rid.value
		book.closed[rid.value] = [t.id, v.value, l.value]
	var today: Array = d["today"]
	if today.size() != DayBook.TODAY_KEYS.size():
		return "The daily accounts have invalid figures for today."
	var nums: Array[int] = []
	for i in today.size():
		var v := _int_at(today, i, 0, limit)
		if not v.ok:
			return "The daily accounts have invalid figures for today."
		nums.append(v.value)
	book.trips = nums[0]
	book.wait_total = nums[1]
	book.waits = nums[2]
	book.max_wait = nums[3]
	book.move_ins = nums[4]
	book.ride_total = nums[5]
	book.rides = nums[6]
	book.max_ride = nums[7]
	book.trip_time_total = nums[8]
	book.timed_trips = nums[9]
	book.replans = nums[10]
	book.abandoned = nums[11]
	book.wait_basis = nums[12]
	if not _consistent(book.waits, book.wait_total, book.max_wait):
		return "The daily accounts have inconsistent lift waits."
	if not _consistent(book.rides, book.ride_total, book.max_ride):
		return "The daily accounts have inconsistent lift rides."
	if book.timed_trips > book.trips or (book.timed_trips == 0 and book.trip_time_total != 0):
		return "The daily accounts have inconsistent trip times."
	if book.wait_basis != DayBook.WAIT_MEASURED and book.wait_basis != DayBook.WAIT_PARTIAL:
		return "The daily accounts have an invalid basis for today's lift figures."
	var history: Array = d["history"]
	if history.size() > DayBook.HISTORY_DAYS:
		return "The daily accounts keep too many days."
	var last_day := 0
	for e: Variant in history:
		var r: Variant = _report(sim, e)
		if r is String:
			return r
		var rep: Dictionary = r
		if int(rep["day"]) <= last_day or int(rep["day"]) >= sim.state.clock.day():
			return "The daily accounts' days are out of order."
		last_day = int(rep["day"])
		book.history.append(rep)
	return true


## A count, its total and its maximum agree: nothing counted means zeros, and the largest single
## value cannot exceed the total.
static func _consistent(count: int, total: int, largest: int) -> bool:
	if count == 0:
		return total == 0 and largest == 0
	return largest <= total


static func _report(sim: TowerSim, raw: Variant) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return "The daily accounts have an invalid day report."
	var d: Dictionary = raw
	if d.size() != DayBook.REPORT_INT_KEYS.size() + DayBook.REPORT_TYPE_KEYS.size():
		return "A day report has unexpected entries."
	var out := {}
	for k: String in DayBook.REPORT_INT_KEYS:
		var v := JsonInt.to_int(d.get(k, null))
		# -1 marks a figure that was not recorded (only allowed on legacy days, checked below).
		var lowest := -1 if DayBook.LEGACY_UNKNOWN_KEYS.has(k) else 0
		if not v.ok or v.value < lowest or v.value > GameRules.MAX_MONEY:
			return "A day report has an invalid %s." % k
		out[k] = v.value
	var basis: int = out["wait_basis"]
	if basis > DayBook.WAIT_PARTIAL:
		return "A day report has an invalid basis for its lift figures."
	for k: String in DayBook.LEGACY_UNKNOWN_KEYS:
		if (out[k] == -1) != (basis == DayBook.WAIT_LEGACY):
			return "A day report's %s does not match how its lift figures were obtained." % k
	if out["max_wait"] < out["avg_wait"] or (basis != DayBook.WAIT_LEGACY and out["max_ride"] < out["avg_ride"]):
		return "A day report has inconsistent lift figures."
	for k: String in DayBook.REPORT_TYPE_KEYS:
		if typeof(d.get(k, null)) != TYPE_DICTIONARY:
			return "A day report has an invalid %s list." % k
		var by := {}
		for type_id: Variant in d[k]:
			var v := JsonInt.to_int(d[k][type_id])
			if typeof(type_id) != TYPE_STRING or not sim.rules.has_type(type_id) or not v.ok \
					or v.value < 0 or v.value > GameRules.MAX_MONEY:
				return "A day report has an invalid %s entry." % k
			by[type_id] = v.value
		out[k] = by
	if out["income_booked"] > DayBook.sum_of(out["income"]) or out["expenses_booked"] + out["unpaid"] != DayBook.sum_of(out["expenses"]):
		return "A day report does not add up."
	if out["lunch_income"] > DayBook.sum_of(out["income"]) or (out["lunch_guests"] == 0 and out["lunch_income"] != 0):
		return "A day report's lunch takings do not add up."
	return out


static func _int_at(a: Array, i: int, lo: int, hi: int) -> JsonInt:
	var v := JsonInt.to_int(a[i])
	if v.ok and (v.value < lo or v.value > hi):
		v.ok = false
	return v


static func _person(sim: TowerSim, raw: Variant, next_id: int, now: int) -> Variant:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).size() != 16:
		return "The simulation has an invalid person entry."
	var a: Array = raw
	var rules := sim.rules
	var wide := (rules.plot_width + 1) * TransportNetwork.X_UNITS_PER_BAY
	var id := _int_at(a, 0, 1, next_id - 1)
	var kind := _int_at(a, 1, 0, Person.Kind.size() - 1)
	var room_id := _int_at(a, 2, 1, MAX_PERSON_ID)
	var st := _int_at(a, 3, 0, Person.State.size() - 1)
	var fl := _int_at(a, 4, rules.lowest_floor(), rules.top_floor())
	var x := _int_at(a, 5, 0, wide)
	var leaving := _int_at(a, 6, 0, 1)
	var leg_index := _int_at(a, 7, 0, MAX_LEGS)
	var timer := _int_at(a, 8, 0, TransportNetwork.STAIR_TICKS_PER_FLOOR)
	var next_tick := _int_at(a, 9, -1, SaveCodec.MAX_CLOCK_SECONDS + SimClock.SECONDS_PER_DAY * 3)
	var wait_since := _int_at(a, 10, 0, now)
	var boarded_at := _int_at(a, 12, -1, now)
	var trip_since := _int_at(a, 13, -1, now)
	var spot := _int_at(a, 14, -1, RoomSpots.MAX_SHARED_SPOTS - 1)
	var room_since := _int_at(a, 15, -1, now)
	if not (id.ok and kind.ok and room_id.ok and st.ok and fl.ok and x.ok and leaving.ok
			and leg_index.ok and timer.ok and next_tick.ok and wait_since.ok and boarded_at.ok and trip_since.ok):
		return "The simulation has a person with invalid fields."
	if not spot.ok:
		return "The simulation has a person with an invalid spot."
	if not room_since.ok:
		return "The simulation has a person with an invalid room arrival time."
	var p := Person.new(id.value, kind.value as Person.Kind, room_id.value)
	p.state = st.value as Person.State
	p.floor = fl.value
	p.x = x.value
	p.leaving = leaving.value == 1
	p.leg_index = leg_index.value
	p.timer = timer.value
	p.next_tick = next_tick.value
	p.wait_since = wait_since.value
	p.boarded_at = boarded_at.value
	p.trip_since = trip_since.value
	p.spot = spot.value
	p.room_since = room_since.value
	# P3.1: a spot (and an arrival time) only while in a room, and then always a legal spot.
	if p.state != Person.State.IN_ROOM and (p.spot != -1 or p.room_since != -1):
		return "Person %d holds a spot outside a room." % p.id
	# Travel times: boarded only while riding, after joining the queue; a trip starts no later
	# than its lift wait. (-1 = not applicable, or unknown after upgrading an older save.)
	if p.boarded_at != -1 and (p.state != Person.State.RIDING or p.boarded_at < p.wait_since):
		return "Person %d has an invalid boarding time." % p.id
	if p.trip_since != -1 and p.state in [Person.State.WAITING, Person.State.RIDING] and p.trip_since > p.wait_since:
		return "Person %d has an invalid trip start." % p.id

	var room := sim.state.get_room(p.room_id)
	if room == null:
		return "Person %d belongs to a room that does not exist." % p.id
	var t := rules.get_type(room.type_id)
	match p.kind:
		Person.Kind.FOUNDER:
			if not FounderDay.is_founder_room(t):
				return "The founder is in a room he never spends the day in."
			if p.state == Person.State.AWAY:
				return "The founder is waiting outside, which never happens."
		Person.Kind.VISITOR:
			if t.capacity <= 0:
				return "Person %d visits a room that takes no visitors." % p.id
			if p.state == Person.State.AWAY:
				return "Visitor %d is waiting outside, which never happens." % p.id
		Person.Kind.RESIDENT:
			if t.occupants <= 0 or t.category != TowerSim.RESIDENTIAL_CATEGORY:
				return "Person %d lives in a room that houses no one." % p.id
		Person.Kind.WORKER:
			if t.occupants <= 0 or t.category == TowerSim.RESIDENTIAL_CATEGORY:
				return "Person %d works in a room that employs no one." % p.id

	# Route legs.
	if typeof(a[11]) != TYPE_ARRAY or (a[11] as Array).size() > MAX_LEGS:
		return "Person %d has an invalid route." % p.id
	for raw_leg: Variant in a[11]:
		if typeof(raw_leg) != TYPE_ARRAY or (raw_leg as Array).size() != 5:
			return "Person %d has an invalid route leg." % p.id
		var la: Array = raw_leg
		var lk := _int_at(la, 0, 0, TransportNetwork.LegKind.size() - 1)
		var lf := _int_at(la, 1, rules.lowest_floor(), rules.top_floor())
		var lt := _int_at(la, 2, rules.lowest_floor(), rules.top_floor())
		var lx := _int_at(la, 3, 0, wide)
		var ll := _int_at(la, 4, -1, MAX_PERSON_ID)
		if not (lk.ok and lf.ok and lt.ok and lx.ok and ll.ok):
			return "Person %d has a route leg with invalid fields." % p.id
		p.legs.append(TransportNetwork.Leg.new(lk.value as TransportNetwork.LegKind, lf.value, lt.value, lx.value, ll.value))

	var still := p.state in [Person.State.AWAY, Person.State.IN_ROOM]
	if still:
		if not p.legs.is_empty() or p.leg_index != 0 or p.trip_since != -1:
			return "Person %d is not travelling but has a route." % p.id
		if p.next_tick <= now:
			return "Person %d has no future plans." % p.id
		# (The founder's stand point and spot are checked once his outing is known, _founder_day.)
		if p.kind == Person.Kind.FOUNDER:
			return p
		# L1: a worker eating lunch stands in the café and holds a guest spot there.
		var place_id := p.room_id
		var lunch: Lunch = sim.lunches.get(p.id)
		if p.kind == Person.Kind.WORKER and lunch != null and lunch.phase == Lunch.Phase.EATING:
			place_id = lunch.cafe_id
		var place_type := rules.get_type(sim.state.get_room(place_id).type_id)
		if p.state == Person.State.IN_ROOM and Vector2i(p.floor, p.x) != sim._room_point(place_id):
			return "Person %d is in their room but not standing in it." % p.id
		if p.state == Person.State.IN_ROOM and not RoomSpots.is_legal(place_type, p.spot):
			return "Person %d is in their room without a valid spot." % p.id
		return p
	if p.next_tick != -1:
		return "Person %d is travelling and also scheduled to set off." % p.id
	var leg := p.current_leg()
	if leg == null:
		return "Person %d is travelling without a route." % p.id
	var need: TransportNetwork.LegKind
	match p.state:
		Person.State.WALKING:
			need = TransportNetwork.LegKind.STREET if leg.kind == TransportNetwork.LegKind.STREET else TransportNetwork.LegKind.WALK
		Person.State.ON_STAIRS:
			need = TransportNetwork.LegKind.STAIRS
			if p.timer < 1:
				return "Person %d is on the stairs with no time left." % p.id
		_:
			need = TransportNetwork.LegKind.LIFT
	if leg.kind != need:
		return "Person %d's state does not match their route." % p.id
	var chain: Variant = _check_chain(sim, p)
	if chain is String:
		return chain
	return p


## The first problem with the person's route in the tower as it stands ("" when it fits): the
## same test loading applies, so a running tower and its save always agree.
static func route_problem(sim: TowerSim, p: Person) -> String:
	var chain: Variant = _check_chain(sim, p)
	return chain if chain is String else ""


## Follows the route from the person's position: each leg must start where the last ended and
## use landings that exist. (A route may end short of the goal; the person then re-plans.)
static func _check_chain(sim: TowerSim, p: Person) -> Variant:
	var net := sim.network
	var f := p.floor
	var x := p.x
	if not net.is_walkable(f, x) and not (sim.on_street(p) and net.is_street_point(f, x)):
		return "Person %d stands on an unbuilt cell." % p.id
	for i in range(p.leg_index, p.legs.size()):
		var leg := p.legs[i]
		if leg.floor != f:
			return "Person %d's route is broken (leg %d)." % [p.id, i]
		match leg.kind:
			TransportNetwork.LegKind.WALK:
				if leg.to_floor != f or leg.link_id != -1 or net.segment_of(f, x) != net.segment_of(f, leg.x) \
						or not net.is_walkable(f, leg.x):
					return "Person %d's route walks where there is no floor (leg %d)." % [p.id, i]
			TransportNetwork.LegKind.STREET:
				# ST1: along the ground floor to a street door (lobby link_id's entrance), from a
				# door in another building, or (the leg under way) from anywhere on the street.
				var under_way := i == p.leg_index and p.state == Person.State.WALKING
				var from_door := net.door_at(x)
				if f != TransportNetwork.GROUND or leg.to_floor != f or net.door_at(leg.x) < 0 or net.door_at(leg.x) != leg.link_id \
						or not (from_door >= 0 and net.segment_of(f, x) != net.segment_of(f, leg.x)
							or under_way and net.is_street_point(f, x)):
					return "Person %d's route walks along a street that is not there (leg %d)." % [p.id, i]
			TransportNetwork.LegKind.STAIRS:
				var r := sim.state.get_room(leg.link_id)
				if r == null or not sim.rules.get_type(r.type_id).is_stairs():
					return "Person %d's route uses stairs that do not exist (leg %d)." % [p.id, i]
				var up := leg.floor == r.floor_index and leg.to_floor == r.top_floor()
				var down := leg.floor == r.top_floor() and leg.to_floor == r.floor_index
				var from_x := TransportNetwork.stairs_lower_x(r) if up else TransportNetwork.stairs_upper_x(r)
				var to_x := TransportNetwork.stairs_upper_x(r) if up else TransportNetwork.stairs_lower_x(r)
				if not (up or down) or x != from_x or leg.x != to_x:
					return "Person %d's route misuses a staircase (leg %d)." % [p.id, i]
			TransportNetwork.LegKind.LIFT:
				var car: LiftCar = sim.cars.get(leg.link_id)
				var r := sim.state.get_room(leg.link_id)
				if car == null or r == null or leg.to_floor == leg.floor or not car.serves(leg.floor) \
						or not car.serves(leg.to_floor) or x != TransportNetwork.lift_x(r) or leg.x != x:
					return "Person %d's route misuses a lift (leg %d)." % [p.id, i]
				# B3.3: only floors the shaft stops at, except where a rider already got on (their
				# floor may have been skipped since; they ride on to a floor it serves).
				var riding_now := i == p.leg_index and p.state == Person.State.RIDING
				if not r.stops_at(leg.to_floor) or (not riding_now and not r.stops_at(leg.floor)):
					return "Person %d's route uses a lift at a floor it passes (leg %d)." % [p.id, i]
		f = leg.to_floor
		x = leg.x
	return true


static func _car(sim: TowerSim, raw: Variant, lift_id: int, seen: Dictionary[int, bool]) -> Variant:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).size() != 13:
		return "The simulation has an invalid lift car entry."
	var a: Array = raw
	var car: LiftCar = sim.cars[lift_id]
	var span := (car.top - car.bottom) * car.steps_per_floor
	var lid := JsonInt.to_int(a[0])
	var pos := _int_at(a, 1, 0, span)
	var dir := _int_at(a, 2, -1, 1)
	var door := _int_at(a, 3, 0, LiftCar.Door.size() - 1)
	# The door timer counts the opening/closing or the dwell (P2: transfers are timed by `step`).
	var max_timer := maxi(LiftCar.DWELL_TICKS, LiftCar.DOOR_TICKS)
	var timer := _int_at(a, 4, 0, max_timer)
	# Longest stop (P2-DESIGN 7.1): the hold limit, a full batch plus one late arrival, the dwell.
	var held := _int_at(a, 5, 0, LiftCar.MAX_HOLD_TICKS + (2 * car.capacity + 1) * LiftCar.TRANSFER_TICKS + LiftCar.DWELL_TICKS)
	if not lid.ok or lid.value != lift_id:
		return "The simulation's lift cars do not match the lift shafts."
	if not (pos.ok and dir.ok and door.ok and timer.ok and held.ok):
		return "Lift car %d has invalid fields." % lift_id
	car.pos = pos.value
	car.dir = dir.value
	car.door = door.value as LiftCar.Door
	car.timer = timer.value
	car.held = held.value
	if car.door != LiftCar.Door.CLOSED and not car.at_floor():
		return "Lift car %d has its doors open between floors." % lift_id
	if car.door != LiftCar.Door.CLOSED and car.timer < 1:
		return "Lift car %d has an invalid door timer." % lift_id
	if not car.at_floor() and car.dir == 0:
		return "Lift car %d is stopped between floors." % lift_id

	if typeof(a[6]) != TYPE_ARRAY or (a[6] as Array).size() > car.capacity:
		return "Lift car %d has an invalid passenger list." % lift_id
	for v: Variant in a[6]:
		var pid := JsonInt.to_int(v)
		var p: Person = sim.people.get(pid.value) if pid.ok else null
		if p == null or seen.has(p.id) or p.state != Person.State.RIDING or p.current_leg().link_id != lift_id:
			return "Lift car %d carries someone who is not riding it." % lift_id
		seen[p.id] = true
		car.passengers.append(p.id)

	if typeof(a[7]) != TYPE_ARRAY:
		return "Lift car %d has an invalid queue list." % lift_id
	var last_floor := -(1 << 30)
	for entry: Variant in a[7]:
		if typeof(entry) != TYPE_ARRAY or (entry as Array).size() != 2 or typeof(entry[1]) != TYPE_ARRAY:
			return "Lift car %d has an invalid queue." % lift_id
		var wf := JsonInt.to_int(entry[0])
		if not wf.ok or not car.serves(wf.value) or wf.value <= last_floor or (entry[1] as Array).is_empty() \
				or not sim.state.get_room(lift_id).stops_at(wf.value):
			return "Lift car %d has a queue on a floor it does not serve." % lift_id
		last_floor = wf.value
		var q: Array = []
		for v: Variant in entry[1]:
			var pid := JsonInt.to_int(v)
			var p: Person = sim.people.get(pid.value) if pid.ok else null
			if p == null or seen.has(p.id) or p.state != Person.State.WAITING or p.floor != wf.value \
					or p.current_leg().link_id != lift_id:
				return "Lift car %d has someone in its queue who is not waiting for it." % lift_id
			seen[p.id] = true
			q.append(p.id)
		car.waiting[wf.value] = q

	# P2 transfer state: step, crossing, stop direction, committed batch, slots.
	var step := _int_at(a, 8, 0, LiftCar.TRANSFER_TICKS)
	var crossing := _int_at(a, 9, LiftCar.CROSSING_GONE, MAX_PERSON_ID)
	var stop_dir := _int_at(a, 10, -1, 1)
	if not (step.ok and crossing.ok and stop_dir.ok) or typeof(a[11]) != TYPE_ARRAY or typeof(a[12]) != TYPE_ARRAY \
			or (a[11] as Array).size() > 2 * car.capacity or (a[12] as Array).size() != car.capacity:
		return "Lift car %d has an invalid transfer state." % lift_id
	car.step = step.value
	car.crossing = crossing.value
	car.stop_dir = stop_dir.value
	car.batch.clear()
	for v: Variant in a[11]:
		var pid := JsonInt.to_int(v)
		if not pid.ok or pid.value < 1 or pid.value > MAX_PERSON_ID:
			return "Lift car %d has an invalid transfer state." % lift_id
		car.batch.append(pid.value)
	for i in car.capacity:
		var pid := JsonInt.to_int(a[12][i])
		if not pid.ok or pid.value < 0 or pid.value > MAX_PERSON_ID:
			return "Lift car %d has an invalid transfer state." % lift_id
		car.slots[i] = pid.value
	return true

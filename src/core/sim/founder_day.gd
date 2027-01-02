## M1 (docs/FOUNDER-MANAGER-PROPOSAL.md §3 M1 and "M1 implementation decisions", approved
## 8169883813): the founder's manager day. A deterministic choice made only at task boundaries:
## office work at his desk, inspection rounds, investigations of real problems (a lift queue, a
## cut-off or vacant unit, a crowded café, a new room), and at most two bounded café breaks; he
## returns to his desk between tasks and leaves at the end of the day. Ties are broken by per-day
## hashes (no random state); his memory of the day is plain data saved in format 13.
## TowerSim owns the people and moves them; this decides where the founder goes next.
## Created By Shane BlackbuRn
class_name FounderDay
extends RefCounted

## A landing queue this long is worth investigating.
const QUEUE_ALERT := TowerSim.FOUNDER_QUEUE_ALERT
## While working at his desk, how often (seconds) he checks for a queue worth investigating.
const DESK_CHECK := 300
const OFFICE_MIN := 1800
const OFFICE_SPREAD := 1800
## M1-T office blocks (docs/M1T-M3-PROPOSAL.md §2): the morning block on arrival, the midday
## block after lunch, and the desk check between circuits.
const MORNING_MIN := 1800
const MORNING_SPREAD := 900
const MIDDAY_MIN := 900
const MIDDAY_SPREAD := 600
const CHECK_MIN := 600
const CHECK_SPREAD := 600
## A circuit's stops, from stop to stop without going back to the desk.
const MIN_STOPS := 3
const MAX_STOPS := 5
const ROUND_MIN := 360
const ROUND_SPREAD := 240
const INVESTIGATE_MIN := 600
const INVESTIGATE_SPREAD := 300
const LUNCH_LENGTH := 1500
const AFTERNOON_BREAK_LENGTH := 1200
const BREAK_TOTAL := 2700
const MAX_BREAKS := 2
const LUNCH_FROM := 12 * 3600
const LUNCH_UNTIL := 13 * 3600 + 1800
const AFTERNOON_FROM := 15 * 3600
## From this time only office work, until he leaves.
const FINAL_FROM := 16 * 3600 + 900
## The most candidates route-checked in one decision.
const MAX_TRIES := 4
const MAX_VISITS := 256
const MAX_COOLDOWNS := 512

## Cooldown kinds (saved values).
enum Cool { FAILED, QUEUE, VACANT, CUT_OFF, CAFE, NEW_ROOM }
const COOL_FAILED := 3600
const COOL_QUEUE := 7200
const COOL_UNIT := 4 * 3600
const COOL_CAFE := 3 * 3600
## After one investigation of a kind, no other of that kind for this long (any target).
const COOL_KIND := 7200

const _SALT := 0x3A1

## The simulation this day belongs to. Held weakly: the simulation owns this object, and a strong
## reference back would keep both alive for ever (a reference cycle).
var sim: TowerSim:
	get:
		return _sim_ref.get_ref() as TowerSim
var _sim_ref: WeakRef
## His desk: an office reachable from a lobby, or a lobby when there is none; 0 = not chosen.
var desk: int = 0
## The day the counters below belong to (-1 = none yet).
var day: int = -1
var breaks: int = 0
var break_secs: int = 0
## The room of his previous decision (0 = none).
var last: int = 0
## Rooms with ids above this are new to him (set at the start of each day).
var seen: int = 0
## Room id -> the tick he last arrived there. At most MAX_VISITS (the oldest are forgotten).
var visits: Dictionary[int, int] = {}
## Vector3i(kind, a, b) -> the tick the cooldown ends. a, b = -1 for a whole kind.
var cooldowns: Dictionary[Vector3i, int] = {}
## True from his first task on: the tower is then saved as format 13 for good.
var used: bool = false
## M1-T: the stops left on the circuit under way (0: none). Saved from format 14.
var stops: int = 0


func _init(p_sim: TowerSim) -> void:
	_sim_ref = weakref(p_sim)


func to_dict() -> Dictionary:
	var v: Array = []
	var vids: Array[int] = []
	vids.assign(visits.keys())
	vids.sort()
	for rid: int in vids:
		v.append([rid, visits[rid]])
	var c: Array = []
	var keys: Array = cooldowns.keys()
	keys.sort()
	for k: Vector3i in keys:
		# One that has run out is trimmed only at his next decision; it is never written (the
		# loader refuses one that has ended, so an evening save would not read back).
		if cooldowns[k] > sim.now():
			c.append([k.x, k.y, k.z, cooldowns[k]])
	return {"desk": desk, "day": day, "breaks": breaks, "break_secs": break_secs, "last": last, "seen": seen,
		"visits": v, "cooldowns": c, "stops": stops}


# --- queries -------------------------------------------------------------------------------------

func leave_time(d: int) -> int:
	return sim.day_start(d) + TowerSim.FOUNDER_LEAVE_FROM + TowerSim.hash3(TowerSim._FOUNDER_SALT, d, 2) % TowerSim.FOUNDER_SPREAD


func _sod(t: int) -> int:
	return t - sim.day_start(sim.day())


func _h(salt: int, a: int = 0) -> int:
	return TowerSim.hash3(_SALT + salt, sim.day(), a)


func _cooling(kind: int, a: int, b: int = -1) -> bool:
	return cooldowns.get(Vector3i(kind, a, b), -1) > sim.now()


func _cool(kind: int, a: int, b: int, secs: int) -> void:
	cooldowns[Vector3i(kind, a, b)] = sim.now() + secs


func _type(room_id: int) -> RoomType:
	var r := sim.state.get_room(room_id)
	return sim.rules.get_type(r.type_id) if r != null else null


static func is_office(t: RoomType) -> bool:
	return t != null and t.occupants > 0 and t.category != TowerSim.RESIDENTIAL_CATEGORY


## M3: his own Manager's Office.
static func is_manager_office(t: RoomType) -> bool:
	return t != null and t.founder_base


static func is_lobby(t: RoomType) -> bool:
	return t != null and t.id == "lobby"


static func is_cafe(t: RoomType) -> bool:
	return t != null and RoomSpots.shares_spots(t)


## The rooms a round may visit: offices and flats (cafés are checked through the crowded-café
## signal and his breaks; lobbies, stairs and shafts are not rooms to inspect).
static func is_round_room(t: RoomType) -> bool:
	return t != null and t.occupants > 0


## The rooms he may be in or heading for: lobbies, cafés, offices and flats (never stairs or a
## lift shaft).
static func is_founder_room(t: RoomType) -> bool:
	return is_lobby(t) or is_cafe(t) or is_round_room(t) or is_manager_office(t)


## M3: where his desk chair is in his Manager's Office, in x units from the room's right end
## (RoomArt draws the desk and chair there). His desk spells there end and start at the chair.
const MANAGER_DESK_FROM_RIGHT := 11


## M3: his chair's x (x units) in Manager's Office `r`.
static func manager_desk_x(r: RoomInstance) -> int:
	return r.end_bay() * TransportNetwork.X_UNITS_PER_BAY - MANAGER_DESK_FROM_RIGHT


## A desk he works at as "his desk" (not a lobby): his own office, or an Office Suite.
static func is_desk_office(t: RoomType) -> bool:
	return is_manager_office(t) or is_office(t)


func lobbies() -> Array[int]:
	var out: Array[int] = []
	for r: RoomInstance in sim.state.rooms():
		if is_lobby(sim.rules.get_type(r.type_id)):
			out.append(r.id)
	out.sort()
	return out


## Whether he can come in at all: some lobby entrance exists.
func can_enter() -> bool:
	return not sim.network.lobby_points.is_empty() and not lobbies().is_empty()


## The desk he would use now: M3: his own Manager's Office while it stands and can be reached
## from a lobby; else (M1) the lowest-id office reachable from a lobby, else the lowest-id lobby;
## 0 when there is none. Keeps a current office desk while it stands and can be reached.
func pick_desk() -> int:
	for r: RoomInstance in sim.state.rooms():
		if is_manager_office(sim.rules.get_type(r.type_id)) and sim._reachable(r.id):
			return r.id
	if desk > 0 and sim.state.get_room(desk) != null and is_office(_type(desk)) and sim._reachable(desk):
		return desk
	var offices: Array[int] = []
	for r: RoomInstance in sim.state.rooms():
		if is_office(sim.rules.get_type(r.type_id)):
			offices.append(r.id)
	offices.sort()
	for rid: int in offices:
		if sim._reachable(rid):
			return rid
	var ls := lobbies()
	return ls[0] if not ls.is_empty() else 0


func _new_day() -> void:
	if day == sim.day():
		return
	day = sim.day()
	breaks = 0
	break_secs = 0
	var top := 0
	for r: RoomInstance in sim.state.rooms():
		top = maxi(top, r.id)
	seen = top
	for k: Vector3i in cooldowns.keys():
		if cooldowns[k] <= sim.now():
			cooldowns.erase(k)


## Where he stands for an outing: the goal point inside the room, or its arrival point.
func goal_point(o: Outing) -> Vector2i:
	var r := sim.state.get_room(o.room_id)
	if o.goal_x >= 0:
		return Vector2i(r.floor_index, o.goal_x)
	return sim._room_point(o.room_id)


# --- the day -------------------------------------------------------------------------------------

## His arrival from the street: he heads for his desk (or the lobby). False if he can't get in.
func arrive(p: Person) -> bool:
	_new_day()
	desk = pick_desk()
	if desk == 0:
		return false
	var reason := Outing.Reason.DESK if is_desk_office(_type(desk)) else Outing.Reason.LOBBY_DESK
	var o := Outing.new(p.id, Outing.Task.OFFICE, desk, reason, _dwell(MORNING_MIN, MORNING_SPREAD, 15), [] as Array[int], _desk_goal())
	return _go(p, o, sim.network.lobby_points)


## On arriving at the outing's room: start the dwell.
func arrived(p: Person) -> void:
	var o: Outing = sim.outings.get(p.id)
	if o == null:
		return
	o.until = sim.now() + o.dwell
	if o.task == Outing.Task.OFFICE:
		o.until = mini(o.until, maxi(leave_time(sim.day()), sim.now() + 60))
	visits[o.room_id] = sim.now()
	_trim_visits()
	sim._schedule(p, _next_wake(o))


func _next_wake(o: Outing) -> int:
	if o.task == Outing.Task.OFFICE:
		return mini(o.until, sim.now() + DESK_CHECK)
	return o.until


## Woken while in a room: a desk check, or the end of the dwell.
func wake(p: Person) -> void:
	var o: Outing = sim.outings.get(p.id)
	if o != null and sim.now() < o.until:
		if o.task == Outing.Task.OFFICE and _sod(sim.now()) < FINAL_FROM and _queue_target(p) != null:
			decide(p)
			return
		sim._schedule(p, _next_wake(o))
		return
	decide(p)


## The next task, from where he is now (in a room, or after his trip was cut short).
func decide(p: Person) -> void:
	_new_day()
	var now := sim.now()
	if now >= leave_time(sim.day()):
		_leave(p)
		return
	desk = pick_desk()
	var prev: Outing = sim.outings.get(p.id)
	var in_place := prev != null and p.state == Person.State.IN_ROOM
	var at_desk := in_place and prev.task == Outing.Task.OFFICE and prev.room_id == desk
	# M1-T: mid-circuit, the next stop is chosen from where he stands; the desk only when the
	# circuit is done (or nothing on it can be reached).
	var on_circuit := in_place and stops > 0 and _is_field(prev.task) and _sod(now) < FINAL_FROM
	var tries: Array[Outing] = []
	if on_circuit:
		tries.append_array(_candidates(p, true))
	elif at_desk:
		if _sod(now) < FINAL_FROM:
			tries.append_array(_candidates(p, false))
	else:
		stops = 0
	if not at_desk and desk > 0:
		tries.append(_desk_outing(p, prev))
	for o: Outing in tries:
		if o.room_id == p.room_id and p.state == Person.State.IN_ROOM and o.goal_x < 0:
			continue
		if _go(p, o, [Vector2i(p.floor, p.x)] as Array[Vector2i]):
			return
		_cool(Cool.FAILED, o.room_id, -1, COOL_FAILED)
	if at_desk:
		# Nothing else to do (or reach): carry on at the desk, and look again after a desk check.
		prev.until = mini(now + _dwell(CHECK_MIN, CHECK_SPREAD, 17), maxi(leave_time(sim.day()), now + 60))
		sim._schedule(p, _next_wake(prev))
		return
	stops = 0
	if p.state == Person.State.IN_ROOM and prev != null:
		# Can't get back to the desk from here: stay a while and try again.
		prev.until = now + TowerSim.RETRY_TICKS
		sim._schedule(p, prev.until)
		return
	_leave(p)


## His trip can't go on (the target went or was cut off): pick something else from here.
func redirect(p: Person) -> void:
	var o: Outing = sim.outings.get(p.id)
	if o != null:
		_cool(Cool.FAILED, o.room_id, -1, COOL_FAILED)
	if not sim.network.can_route_from(p.floor, p.x):
		_leave(p)
		return
	decide(p)


func _leave(p: Person) -> void:
	sim.outings.erase(p.id)
	sim._founder_leave(p)


func _commit(p: Person, o: Outing) -> void:
	used = true
	sim.outings[p.id] = o
	last = o.room_id
	if o.task == Outing.Task.BREAK:
		breaks += 1
		break_secs += o.dwell
	if not _is_field(o.task):
		stops = 0
	elif stops > 0:
		stops -= 1
	else:
		# A new circuit: this stop and MIN_STOPS-1 to MAX_STOPS-1 more.
		stops = MIN_STOPS - 1 + _h(13, sim.now() / 60) % (MAX_STOPS - MIN_STOPS + 1)
	match o.reason:
		Outing.Reason.QUEUE:
			_cool(Cool.QUEUE, o.detail[0], o.detail[1], COOL_QUEUE)
		Outing.Reason.VACANT:
			_cool(Cool.VACANT, o.room_id, -1, COOL_UNIT)
			_cool(Cool.VACANT, -1, -1, COOL_KIND)
		Outing.Reason.CUT_OFF:
			_cool(Cool.CUT_OFF, o.room_id, -1, COOL_UNIT)
			_cool(Cool.CUT_OFF, -1, -1, COOL_KIND)
		Outing.Reason.CROWDED_CAFE:
			_cool(Cool.CAFE, o.room_id, -1, COOL_CAFE)
			_cool(Cool.CAFE, -1, -1, COOL_KIND)
		Outing.Reason.NEW_ROOM:
			_cool(Cool.NEW_ROOM, o.room_id, -1, COOL_UNIT)
	_trim_cooldowns()
	sim.founder_decided.emit(int(o.task), o.room_id, int(o.reason), Array(o.detail))


## Commits to the outing and sets him off towards it from `sources`. False (nothing changed) when
## there is no route. The outing is recorded before he moves: a trip with nothing to walk ends at
## once, and its arrival reads the new outing.
func _go(p: Person, o: Outing, sources: Array[Vector2i]) -> bool:
	var r := sim.state.get_room(o.room_id)
	if r == null:
		return false
	var route := sim.plan_route(sources, [goal_point(o)] as Array[Vector2i], sim.on_street(p))
	if route == null:
		return false
	_commit(p, o)
	sim._founder_set_off(p, o.room_id, route)
	return true


# --- choosing ------------------------------------------------------------------------------------

func _office_dwell() -> int:
	return OFFICE_MIN + _h(1, sim.now() / 60) % OFFICE_SPREAD


func _dwell(lo: int, spread: int, salt: int) -> int:
	return lo + _h(salt, sim.now() / 60) % spread


static func _is_field(task: int) -> bool:
	return task == Outing.Task.ROUND or task == Outing.Task.INVESTIGATE


## Back to the desk (M1-T office blocks): the final stint from 16:15 (to the end of his day), a
## midday block after lunch, otherwise a desk check between circuits.
func _desk_outing(p: Person, prev: Outing) -> Outing:
	if _sod(sim.now()) >= FINAL_FROM:
		return Outing.new(p.id, Outing.Task.OFFICE, desk, Outing.Reason.FINAL_STINT, _office_dwell(), [] as Array[int], _desk_goal())
	var reason := Outing.Reason.DESK if is_desk_office(_type(desk)) else Outing.Reason.LOBBY_DESK
	if prev != null and prev.task == Outing.Task.BREAK and prev.reason == Outing.Reason.LUNCH:
		return Outing.new(p.id, Outing.Task.OFFICE, desk, reason, _dwell(MIDDAY_MIN, MIDDAY_SPREAD, 16), [] as Array[int], _desk_goal())
	return Outing.new(p.id, Outing.Task.OFFICE, desk, reason, _dwell(CHECK_MIN, CHECK_SPREAD, 17), [] as Array[int], _desk_goal())


## M3: in his Manager's Office he works at his chair; elsewhere where his trip ends (-1).
func _desk_goal() -> int:
	var r := sim.state.get_room(desk)
	if r != null and is_manager_office(sim.rules.get_type(r.type_id)):
		var gx := manager_desk_x(r)
		if sim.network.is_walkable(r.floor_index, gx):
			return gx
	return -1


## The longest queue waiting at his own floor's landings.
func _queue_here(p: Person) -> int:
	var worst := 0
	for car: LiftCar in sim.cars.values():
		worst = maxi(worst, (car.waiting.get(p.floor, []) as Array).size())
	return worst


## Everything he might do next, most urgent first (each is route-checked in turn, at most
## MAX_TRIES of them): from his desk, or mid-circuit from where he stands (`local`).
func _candidates(p: Person, local: bool = false) -> Array[Outing]:
	var out: Array[Outing] = []
	var sod := _sod(sim.now())
	var q := _queue_target(p)
	if q != null:
		out.append(q)
	if breaks == 0 and sod >= LUNCH_FROM and sod < LUNCH_UNTIL and break_secs + LUNCH_LENGTH <= BREAK_TOTAL:
		var c := _cafe_for(p, Outing.Task.BREAK, Outing.Reason.LUNCH, LUNCH_LENGTH, [1] as Array[int])
		if c != null:
			out.append(c)
	out.append_array(_unit_signals(p))
	if breaks == 1 and sod >= AFTERNOON_FROM and _h(11) % 2 == 0 and break_secs + AFTERNOON_BREAK_LENGTH <= BREAK_TOTAL:
		var c := _cafe_for(p, Outing.Task.BREAK, Outing.Reason.BREAK, AFTERNOON_BREAK_LENGTH, [2] as Array[int])
		if c != null:
			out.append(c)
	out.append_array(_rounds(p, local))
	if _queue_here(p) >= QUEUE_ALERT:
		# M1-T transport sense: with his own landing over the alert level, a stop on another floor
		# waits, unless that queue is the reason for it. Breaks are not field work and still go.
		out = out.filter(func(o: Outing) -> bool:
			return o.task == Outing.Task.BREAK or o.reason == Outing.Reason.QUEUE \
					or sim.state.get_room(o.room_id).floor_index == p.floor)
	return out.slice(0, MAX_TRIES)


## The longest queue of at least QUEUE_ALERT at any landing not cooling down, as an outing to the
## spot where its first person waits.
func _queue_target(p: Person) -> Outing:
	var best_n := 0
	var best: Array = []
	for lid: int in sim._car_order:
		var car: LiftCar = sim.cars[lid]
		var floors: Array = car.waiting.keys()
		floors.sort()
		for f: int in floors:
			var ws: Array = car.waiting[f]
			if ws.size() >= QUEUE_ALERT and ws.size() > best_n and not _cooling(Cool.QUEUE, lid, f):
				var w: Person = sim.people.get(ws[0])
				if w == null:
					continue
				var room := _room_at(f, w.x)
				if room > 0:
					best_n = ws.size()
					best = [lid, f, w.x, room]
	if best.is_empty():
		return null
	return Outing.new(p.id, Outing.Task.INVESTIGATE, best[3], Outing.Reason.QUEUE, _investigate_dwell(),
			[best[0], best[1], best_n] as Array[int], best[2])


## The room on floor `f` that holds the point at `x` (or the nearest one within 4 bays), 0 if none.
func _room_at(f: int, x: int) -> int:
	var bay := x / TransportNetwork.X_UNITS_PER_BAY
	for d: int in range(0, 5):
		for b: int in ([bay] if d == 0 else [bay - d, bay + d]):
			var r := sim.state.base_at(b, f)
			if r != null and r.floor_index == f and is_founder_room(sim.rules.get_type(r.type_id)):
				return r.id
	return 0


func _investigate_dwell() -> int:
	return INVESTIGATE_MIN + _h(3, sim.now() / 60) % INVESTIGATE_SPREAD


## Vacant units, crowded cafés and new rooms, in that order of urgency. (A cut-off unit is not a
## signal: it is cut off precisely because no route from a lobby reaches it, so he could not get
## there either; the room inspector reports it. Reason.CUT_OFF stays reserved in the save format.)
func _unit_signals(p: Person) -> Array[Outing]:
	var vacant: Array[int] = []
	var crowded: Array = []
	var fresh: Array[int] = []
	var holders := sim.spot_holders()
	var ids: Array[int] = []
	for r: RoomInstance in sim.state.rooms():
		ids.append(r.id)
	ids.sort()
	for rid: int in ids:
		var t := _type(rid)
		var tn: TowerSim.Tenancy = sim.tenancy.get(rid)
		if tn != null and not tn.let and tn.move_in_at >= 0 and rid <= seen:
			# (A move-in is planned only for a unit that can be reached; one built today is seen
			# as a new room instead.)
			vacant.append(rid)
		if is_cafe(t):
			var n: int = (holders.get(rid, {}) as Dictionary).size()
			if n >= RoomSpots.CAFE_SEATS:
				crowded.append([rid, n])
		if rid > seen and is_round_room(t) and not visits.has(rid):
			fresh.append(rid)
	var out: Array[Outing] = []
	if not _cooling(Cool.VACANT, -1):
		for rid: int in vacant:
			if not _cooling(Cool.VACANT, rid) and not _cooling(Cool.FAILED, rid) and rid != last:
				out.append(Outing.new(p.id, Outing.Task.INVESTIGATE, rid, Outing.Reason.VACANT, _investigate_dwell(), [rid] as Array[int]))
				break
	if not _cooling(Cool.CAFE, -1):
		for e: Array in crowded:
			if not _cooling(Cool.CAFE, e[0]) and not _cooling(Cool.FAILED, e[0]) and e[0] != last:
				out.append(Outing.new(p.id, Outing.Task.INVESTIGATE, e[0], Outing.Reason.CROWDED_CAFE, _investigate_dwell(), [e[0], e[1]] as Array[int]))
				break
	for rid: int in fresh:
		if not _cooling(Cool.NEW_ROOM, rid) and not _cooling(Cool.FAILED, rid) and rid != last:
			out.append(Outing.new(p.id, Outing.Task.INVESTIGATE, rid, Outing.Reason.NEW_ROOM, _investigate_dwell(), [rid] as Array[int]))
			break
	return out


## A café for a break: the least crowded one, nearest by id order on ties, not cooling down.
func _cafe_for(p: Person, task: Outing.Task, reason: Outing.Reason, secs: int, detail: Array[int]) -> Outing:
	var holders := sim.spot_holders()
	var best := 0
	var best_n := 1 << 30
	var ids: Array[int] = []
	for r: RoomInstance in sim.state.rooms():
		if is_cafe(sim.rules.get_type(r.type_id)):
			ids.append(r.id)
	ids.sort()
	for rid: int in ids:
		if _cooling(Cool.FAILED, rid) or rid == last:
			continue
		var n: int = (holders.get(rid, {}) as Dictionary).size()
		var key := n * 1000 + _h(5, rid) % 1000
		if key < best_n:
			best_n = key
			best = rid
	if best == 0:
		return null
	return Outing.new(p.id, task, best, reason, secs, detail)


## Rounds: rooms not yet seen today first, not his desk, not the previous target.
## - From the desk (a circuit's first stop): then the floor he has been to least today, so his
##   circuits spread over the tower.
## - Mid-circuit (`local`): then the nearest floor, so a circuit stays on a few neighbouring
##   floors; a room seen in the last two hours is skipped (never twice in one circuit).
## With a queue at or above the alert level on his own landing: only rooms on his own floor.
## Then the visit longest ago (never = oldest), then the day's hash.
func _rounds(p: Person, local: bool = false) -> Array[Outing]:
	var today := sim.day_start(sim.day())
	var busy := _queue_here(p) >= QUEUE_ALERT
	var floor_visits := {}
	for rid: int in visits:
		var vr := sim.state.get_room(rid)
		if vr != null and visits[rid] >= today and rid != desk:
			floor_visits[vr.floor_index] = int(floor_visits.get(vr.floor_index, 0)) + 1
	var cands: Array = []
	for r: RoomInstance in sim.state.rooms():
		if r.id == desk or r.id == last or not is_round_room(sim.rules.get_type(r.type_id)) or _cooling(Cool.FAILED, r.id):
			continue
		var seen_at: int = visits.get(r.id, -1)
		if local and seen_at > sim.now() - 7200:
			continue
		if busy and r.floor_index != p.floor:
			continue
		var spread := absi(r.floor_index - p.floor) if local else int(floor_visits.get(r.floor_index, 0))
		cands.append([1 if seen_at >= today else 0, spread, seen_at, _h(7, r.id), r.id])
	cands.sort()
	var out: Array[Outing] = []
	for c: Array in cands.slice(0, MAX_TRIES):
		out.append(Outing.new(p.id, Outing.Task.ROUND, c[4], Outing.Reason.ROUND, ROUND_MIN + _h(9, c[4]) % ROUND_SPREAD))
	return out


func _trim_visits() -> void:
	if visits.size() <= MAX_VISITS:
		return
	var all: Array = []
	for rid: int in visits:
		all.append([visits[rid], rid])
	all.sort()
	for i in all.size() - MAX_VISITS:
		visits.erase(all[i][1])


func _trim_cooldowns() -> void:
	for k: Vector3i in cooldowns.keys():
		if cooldowns[k] <= sim.now():
			cooldowns.erase(k)
	if cooldowns.size() > MAX_COOLDOWNS:
		var all: Array = []
		for k: Vector3i in cooldowns:
			all.append([cooldowns[k], k.x, k.y, k.z])
		all.sort()
		for i in all.size() - MAX_COOLDOWNS:
			cooldowns.erase(Vector3i(all[i][1], all[i][2], all[i][3]))


## Forgets rooms that no longer exist (after the tower changes).
func forget_missing() -> void:
	for rid: int in visits.keys():
		if sim.state.get_room(rid) == null:
			visits.erase(rid)
	if desk > 0 and sim.state.get_room(desk) == null:
		desk = 0

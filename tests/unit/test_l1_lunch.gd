## L1 (docs/OFFICE-LUNCH-PROPOSAL.md, approved 8174395992 and 8200721284): staggered office-worker
## lunch breaks. Acceptance tests 1-9 of the proposal (§5), written before the code, plus the save
## format checks. Office workers leave their desks a few at a time around midday, walk and ride the
## real stairs and lifts to a reachable café with room for lunch guests (at most 16 at once per
## café, a tunable value), eat, and return to the same desk; with no café they eat at their desks.
## Deterministic (hashed per person and day, no random state) and identical across save and reload.
## Synthetic towers only; never anyone's save. Created By Shane BlackbuRn
extends TestCase

const Rush := preload("res://tools/b3_rush.gd")

var rules: GameRules
var state: TowerState


func before_each() -> void:
	rules = GameRules.load_default()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := state.build(type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


## The ordinary lunch tower: 64 bays, lobbies along G, two lift shafts G-5 (bays 16 and 40); on
## floors 1-4 six offices (bays 0-47) and two cafés (48-59); on floor 5 four flats and a café.
## 144 office staff, 9 cafés; everyone staged in. `cap` >= 0 sets the café lunch capacity first.
## (The b3-rush layout has no café on its office floors, so it measures desk lunches instead.)
func _ordinary(cap: int = -1) -> TowerSim:
	rules = GameRules.load_default()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	if cap >= 0:
		rules.get_type("cafe").lunch_capacity = cap
	state = TowerState.new(rules)
	var next := [1]
	for sx: int in [16, 40]:
		_put(next, "lift", sx, 0, 6)
	for x in range(0, 60, 6):
		_put(next, "lobby", x, 0)
	for f in range(1, 5):
		for x in range(0, 48, 8):
			_put(next, "office", x, f)
		_put(next, "cafe", 48, f)
		_put(next, "cafe", 54, f)
	for x in range(0, 48, 12):
		_put(next, "apartment", x, 5)
	_put(next, "cafe", 48, 5)
	state.restore_counters(rules.starting_balance, 0, 0, next[0])
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


func _put(next: Array, t: String, x: int, f: int, h: int = 1) -> void:
	var r := RoomInstance.new(next[0], t, x, f, rules.get_type(t).width_bays, h)
	check(state.restore_room(r).is_ok(), "place %s at %d/%d" % [t, x, f])
	next[0] += 1


## A small tower: lobbies on G, one lift G-3, four offices on each of floors 1 and 2 (48 staff) and,
## with `cafe`, the only café on floor 3 above them (room for 16 lunch guests). Everyone staged in.
func _small(cafe: bool = true) -> TowerSim:
	for x in [0, 6, 12, 18, 24, 30, 36]:
		_b("lobby", x, 0)
	_b("lift", 18, 0, 4)
	for f in [1, 2]:
		for x in [2, 10, 21, 29]:
			_b("office", x, f)
	if cafe:
		_b("cafe", 21, 3)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


## Every lunch event: [tick, person, event, room, why].
func _log(sim: TowerSim) -> Array:
	var log: Array = []
	var ref: WeakRef = weakref(sim) # (a lambda holding the sim it is connected to would never be freed)
	sim.lunch_logged.connect(func(pid: int, event: int, room_id: int, why: int) -> void:
		log.append([(ref.get_ref() as TowerSim).now(), pid, event, room_id, why]))
	return log


func _events(log: Array, event: int) -> Array:
	return log.filter(func(e: Array) -> bool: return e[2] == event)


func _at(day_n: int, hh: int, mm: int = 0) -> int:
	return (day_n - 1) * SimClock.SECONDS_PER_DAY + hh * 3600 + mm * 60


## Runs to `hh:mm` on `day_n`; `each_minute` (optional) is called once per game minute. Checks
## consistency at the end.
func _run_to(sim: TowerSim, day_n: int, hh: int, mm: int = 0, each_minute: Callable = Callable()) -> void:
	var target := _at(day_n, hh, mm)
	while state.clock.seconds < target:
		sim.tick()
		if each_minute.is_valid() and state.clock.seconds % 60 == 0:
			each_minute.call()
	var problems := sim.verify()
	check(problems.is_empty(), "consistent at day %d %02d:%02d: %s" % [day_n, hh, mm, problems])


func _workers(sim: TowerSim) -> Array[Person]:
	var out: Array[Person] = []
	for p: Person in sim.people.values():
		if p.kind == Person.Kind.WORKER:
			out.append(p)
	out.sort_custom(func(a: Person, b: Person) -> bool: return a.id < b.id)
	return out


## Workers at their own desks right now.
func _at_desks(sim: TowerSim) -> int:
	var n := 0
	for p: Person in _workers(sim):
		if p.state == Person.State.IN_ROOM and sim.place_of(p) == p.room_id:
			n += 1
	return n


## Lunch workers heading for or eating in café `cafe_id`.
func _lunching_at(sim: TowerSim, cafe_id: int) -> int:
	var n := 0
	for l: Lunch in sim.lunches.values():
		if l.cafe_id == cafe_id and l.phase in [Lunch.Phase.GOING, Lunch.Phase.EATING]:
			n += 1
	return n


func _cafes(sim: TowerSim) -> Array[int]:
	var out: Array[int] = []
	for r: RoomInstance in state.rooms():
		if r.type_id == "cafe":
			out.append(r.id)
	out.sort()
	return out


## The busiest single minute's share of the events' ticks (the most in any one minute).
static func _busiest_minute(ticks: Array) -> int:
	var per := {}
	for t: int in ticks:
		per[t / 60] = int(per.get(t / 60, 0)) + 1
	var most := 0
	for k: int in per:
		most = maxi(most, per[k])
	return most


# --- 1. distributed lunch ----------------------------------------------------------------------

func test_every_worker_in_takes_one_lunch_spread_out_and_desks_refill() -> void:
	var sim := _ordinary()
	var log := _log(sim)
	_run_to(sim, 1, 11)
	var present := {}
	for p: Person in _workers(sim):
		if p.state == Person.State.IN_ROOM and sim.place_of(p) == p.room_id:
			present[p.id] = true
	check(present.size() > 100, "staff at their desks at 11:00 (%d)" % present.size())
	var desks: Array[int] = []
	_run_to(sim, 1, 15, 0, func() -> void: desks.append(_at_desks(sim)))
	var taken := {}
	for e: Array in log:
		if e[2] in [Lunch.Event.SET_OFF, Lunch.Event.DESK_START]:
			taken[e[1]] = int(taken.get(e[1], 0)) + 1
	var missing := 0
	var twice := 0
	for pid: int in present:
		if not taken.has(pid):
			missing += 1
		elif taken[pid] > 1:
			twice += 1
	check_eq(missing, 0, "every worker at a desk at 11:00 took a lunch")
	check_eq(twice, 0, "nobody took two lunches")
	var departures: Array = _events(log, Lunch.Event.SET_OFF).map(func(e: Array) -> int: return e[0])
	check(departures.size() > 100, "most went to a café (%d)" % departures.size())
	var early := departures.filter(func(t: int) -> bool: return t < _at(1, 11, 30) or t > _at(1, 14))
	check(early.is_empty(), "every lunch starts between 11:30 and 14:00 (%d outside)" % early.size())
	var limit := ceili(departures.size() * 0.05)
	check(_busiest_minute(departures) <= limit, "no minute holds more than 5%% of departures (%d of %d, limit %d)" % [_busiest_minute(departures), departures.size(), limit])
	var backs: Array = _events(log, Lunch.Event.BACK).map(func(e: Array) -> int: return e[0])
	check(_busiest_minute(backs) <= ceili(backs.size() * 0.05), "nor more than 5%% of returns (%d of %d)" % [_busiest_minute(backs), backs.size()])
	var low := desks.min() as int
	check(low < present.size() * 0.9, "desks emptied around midday (lowest %d of %d)" % [low, present.size()])
	var jump := 0
	for i in range(1, desks.size()):
		jump = maxi(jump, absi(desks[i] - desks[i - 1]))
	check(jump <= maxi(3, ceili(present.size() * 0.05)), "and refilled gradually (largest change in a minute %d)" % jump)
	check_eq(desks[-1], present.size(), "every desk is occupied again by 15:00")
	var served := 0
	for c: int in sim.book.lunch_visits:
		served += sim.book.lunch_visits[c]
	check_eq(served, _events(log, Lunch.Event.AT_CAFE).size(), "each lunch guest served is booked once")


## L1 tuning (approved 8209922145: "widening set-offs to 11:30–13:30"): set-offs are spread evenly
## over the whole window, not bunched around 12:30. A bell (mean of two hashes) puts about 12.5% in
## each outer half hour; an even spread about 25%. The bound sits between.
func test_lunch_set_offs_are_spread_over_the_whole_window_from_1130_to_1330() -> void:
	var sim := _ordinary()
	var starts: Array[int] = []
	for p: Person in _workers(sim):
		for d in [1, 2, 3]:
			starts.append(sim.lunch_start_time(p, d) - sim.day_start(d))
	var first := starts.filter(func(t: int) -> bool: return t < 12 * 3600)
	var last := starts.filter(func(t: int) -> bool: return t >= 13 * 3600)
	var outside := starts.filter(func(t: int) -> bool: return t < 11 * 3600 + 1800 or t > 13 * 3600 + 1800)
	check_eq(outside.size(), 0, "every slot is between 11:30 and 13:30")
	check(first.size() >= starts.size() * 0.18, "11:30-12:00 holds its share (%d of %d)" % [first.size(), starts.size()])
	check(last.size() >= starts.size() * 0.18, "13:00-13:30 holds its share (%d of %d)" % [last.size(), starts.size()])
	var per_half_hour := [0, 0, 0, 0]
	for t: int in starts:
		per_half_hour[mini(3, (t - (11 * 3600 + 1800)) / 1800)] += 1
	check(per_half_hour.max() <= starts.size() * 0.32, "no half hour takes much more than a quarter (%s)" % str(per_half_hour))
	# Still per person and per day: colleagues differ, and one person differs from day to day.
	var p0: Person = _workers(sim)[0]
	var days := {}
	for d in range(1, 11):
		days[sim.lunch_start_time(p0, d) - sim.day_start(d)] = true
	check(days.size() >= 8, "a worker's slot varies from day to day (%d distinct in 10 days)" % days.size())


# --- 2. return to work ----------------------------------------------------------------------------

func test_lunch_ends_at_the_same_desk_nobody_leaves_and_evening_departures_are_unchanged() -> void:
	var sim := _ordinary()
	var log := _log(sim)
	var out_at_lunch := [0]
	_run_to(sim, 1, 11)
	_run_to(sim, 1, 16, 30, func() -> void:
		for p: Person in _workers(sim):
			if p.leaving:
				out_at_lunch[0] += 1)
	check_eq(out_at_lunch[0], 0, "no worker heads for the street between 11:00 and 16:30")
	var wrong := 0
	var late := 0
	for e: Array in _events(log, Lunch.Event.BACK):
		var p: Person = sim.people.get(e[1])
		if p == null or e[3] != p.room_id:
			wrong += 1
		if e[0] > _at(1, 15):
			late += 1
	check(not _events(log, Lunch.Event.BACK).is_empty(), "workers came back from lunch")
	check_eq(wrong, 0, "every return is to the worker's own desk")
	check_eq(late, 0, "everyone is back by 15:00 (the stay is cut short to aim for 14:30)")
	# The 17:00 departures are exactly those of the same tower without lunches.
	var plain := _ordinary()
	plain.office_lunches = false
	var plain_state := state
	_run_to(plain, 1, 16, 30)
	var a := {}
	for p: Person in _workers(sim):
		a[p.id] = p.next_tick
	var b := {}
	for p: Person in plain.people.values():
		if p.kind == Person.Kind.WORKER:
			b[p.id] = p.next_tick
	check_eq(a, b, "every worker's evening departure is the same as without lunches")
	check(plain_state != null, "comparison tower built")


# --- 3. nobody stranded ---------------------------------------------------------------------------

func test_after_the_window_nobody_is_at_lunch_or_travelling_for_it() -> void:
	var sim := _ordinary()
	_run_to(sim, 1, 15)
	check(sim.lunches.is_empty(), "no lunch is under way at 15:00 (%d)" % sim.lunches.size())
	var moving := 0
	for p: Person in _workers(sim):
		if not p.state in [Person.State.IN_ROOM, Person.State.AWAY]:
			moving += 1
	check_eq(moving, 0, "no worker is walking, queueing or riding at 15:00")


# --- 4. no scheduler-caused rush ------------------------------------------------------------------

func test_the_lunch_queue_peak_stays_below_the_morning_arrival_peak() -> void:
	var sim := _ordinary()
	var peaks := {"morning": 0, "lunch": 0}
	_run_to(sim, 1, 15, 0, func() -> void:
		var sod := state.clock.second_of_day()
		var worst := 0
		for car: LiftCar in sim.cars.values():
			for f: int in car.waiting:
				worst = maxi(worst, (car.waiting[f] as Array).size())
		if sod >= 7 * 3600 and sod < 10 * 3600:
			peaks["morning"] = maxi(peaks["morning"], worst)
		elif sod >= 11 * 3600 + 1800 and sod < 14 * 3600 + 1800:
			peaks["lunch"] = maxi(peaks["lunch"], worst))
	check(peaks["morning"] > 0, "a morning queue to compare with (%d)" % peaks["morning"])
	check(peaks["lunch"] <= peaks["morning"], "lunch landing queue peak %d <= morning arrival peak %d" % [peaks["lunch"], peaks["morning"]])


# --- 5. café balance and capacity -----------------------------------------------------------------

func test_cafes_never_exceed_capacity_and_the_nearer_cafe_is_preferred() -> void:
	for cap: int in [16, 3]:
		var sim := _ordinary(cap)
		var log := _log(sim)
		var over := [0]
		var full_seen := [false]
		var cafes := _cafes(sim)
		_run_to(sim, 1, 15, 0, func() -> void:
			for c: int in cafes:
				var n := _lunching_at(sim, c)
				if n > cap:
					over[0] += 1
				if n == cap:
					full_seen[0] = true)
		check_eq(over[0], 0, "cap %d: no café ever holds or expects more lunch guests than its capacity" % cap)
		var same := 0
		var other := 0
		var used := {}
		for e: Array in _events(log, Lunch.Event.AT_CAFE):
			var p: Person = sim.people[e[1]]
			used[e[3]] = true
			if state.get_room(e[3]).floor_index == state.get_room(p.room_id).floor_index:
				same += 1
			else:
				other += 1
		if cap == 16:
			check(same + other > 100, "cap 16: most lunches were eaten in cafés (%d)" % (same + other))
		else:
			check(same + other >= cap * cafes.size(), "cap 3: every café's room was used (%d lunches, room for %d at once)" % [same + other, cap * cafes.size()])
			var full := _events(log, Lunch.Event.DESK_START).filter(func(e: Array) -> bool: return e[4] == Lunch.Why.ALL_FULL)
			check(not full.is_empty(), "cap 3: the rest lunched at their desks because every café was full (%d)" % full.size())
		if cap == 16:
			check(same > other, "cap 16: most eat on their own floor, the nearest cafés (%d same, %d other)" % [same, other])
		else:
			check(full_seen[0], "cap 3: cafés filled up")
			check(other > 0, "cap 3: with the nearest cafés full, workers went to cafés on other floors (%d)" % other)
			check(used.size() >= cafes.size() / 2, "cap 3: the lunch crowd spread over many cafés (%d of %d)" % [used.size(), cafes.size()])


# --- 6. fallbacks ----------------------------------------------------------------------------------

func test_with_every_cafe_full_workers_lunch_at_their_desks() -> void:
	var sim := _small()
	var log := _log(sim)
	var cafe := _cafes(sim)[0]
	var over := [0]
	_run_to(sim, 1, 15, 0, func() -> void:
		if _lunching_at(sim, cafe) > rules.get_type("cafe").lunch_capacity:
			over[0] += 1)
	check_eq(over[0], 0, "the café never takes more than its capacity")
	var full := _events(log, Lunch.Event.DESK_START).filter(func(e: Array) -> bool: return e[4] == Lunch.Why.ALL_FULL)
	check(not full.is_empty(), "with 48 staff and room for 16, some lunch at their desks because it is full (%d)" % full.size())
	check(not _events(log, Lunch.Event.AT_CAFE).is_empty(), "and others in the café")
	check(sim.lunches.is_empty(), "every lunch over by 15:00")
	var done_desk := _events(log, Lunch.Event.DESK_END).size()
	check_eq(done_desk, _events(log, Lunch.Event.DESK_START).size(), "every desk lunch ends")


func test_with_no_cafe_workers_lunch_at_their_desks_and_never_leave() -> void:
	var sim := _small(false)
	var log := _log(sim)
	var away := [0]
	_run_to(sim, 1, 11)
	_run_to(sim, 1, 15, 0, func() -> void:
		for p: Person in _workers(sim):
			if p.state != Person.State.IN_ROOM:
				away[0] += 1)
	check(_events(log, Lunch.Event.SET_OFF).is_empty(), "nobody sets off for a café that doesn't exist")
	var desk := _events(log, Lunch.Event.DESK_START)
	check(desk.size() >= 40, "they lunch at their desks (%d)" % desk.size())
	check(desk.all(func(e: Array) -> bool: return e[4] == Lunch.Why.NO_CAFE), "because no café can be reached")
	check_eq(away[0], 0, "and stay at their desks all through lunchtime")


func test_a_cafe_that_takes_no_lunch_guests_counts_as_none() -> void:
	var sim := _ordinary(0)
	var log := _log(sim)
	_run_to(sim, 1, 15)
	check(_events(log, Lunch.Event.SET_OFF).is_empty(), "capacity 0: nobody sets off")
	check(not _events(log, Lunch.Event.DESK_START).is_empty(), "everyone lunches at the desk")


func test_a_cafe_demolished_mid_lunch_sends_its_guests_back_to_their_desks() -> void:
	var sim := _small()
	var log := _log(sim)
	var cafe := _cafes(sim)[0]
	_run_to(sim, 1, 11, 30)
	var ok := false
	while not ok and sim.now() < _at(1, 14):
		sim.tick()
		var going := 0
		var eating := 0
		for l: Lunch in sim.lunches.values():
			if l.phase == Lunch.Phase.GOING and sim.people[l.person_id].state != Person.State.IN_ROOM:
				going += 1
			elif l.phase == Lunch.Phase.EATING:
				eating += 1
		ok = going > 0 and eating > 0
	check(ok, "caught guests both on the way and eating")
	if not ok:
		return
	var on_way: Array[int] = []
	var inside: Array[int] = []
	for l: Lunch in sim.lunches.values():
		if l.phase == Lunch.Phase.GOING:
			on_way.append(l.person_id)
		elif l.phase == Lunch.Phase.EATING:
			inside.append(l.person_id)
	var from := log.size()
	var staff := _workers(sim).size()
	check(state.demolish(cafe).is_ok(), "demolish the café")
	_run_to(sim, 1, 15)
	check_eq(_workers(sim).size(), staff, "nobody was removed with the café")
	var after := log.slice(from)
	for pid: int in on_way:
		var mine := after.filter(func(e: Array) -> bool: return e[1] == pid)
		check(mine.any(func(e: Array) -> bool: return e[2] == Lunch.Event.DESK_START and e[4] == Lunch.Why.CAFE_LOST),
				"worker %d on the way lunched at the desk instead" % pid)
	# Those eating stood in the café itself: with it gone (the only room on floor 3) there is no
	# floor under them, so they follow the stranded-worker rule (out, and back in as usual).
	for pid: int in inside:
		var mine := after.filter(func(e: Array) -> bool: return e[1] == pid)
		check(mine.any(func(e: Array) -> bool: return e[2] in [Lunch.Event.BACK, Lunch.Event.ABANDONED]), "worker %d eating went back or, with no floor left, left as stranded" % pid)
	for pid: int in on_way:
		check(not after.any(func(e: Array) -> bool: return e[1] == pid and e[2] == Lunch.Event.ABANDONED), "worker %d on the way was not stranded" % pid)
	check(sim.lunches.is_empty(), "every lunch over by 15:00")
	check_eq(_at_desks(sim), staff, "every worker back at their desk by 15:00")


func test_offices_cut_off_at_lunch_follow_the_stranded_worker_rule_without_looping() -> void:
	var sim := _small()
	var log := _log(sim)
	_run_to(sim, 1, 12, 30)
	check(not sim.lunches.is_empty(), "lunch under way at 12:30")
	var lift := -1
	for r: RoomInstance in state.rooms():
		if r.type_id == "lift":
			lift = r.id
	check(state.demolish(lift).is_ok(), "demolish the only lift: floors 1-3 are cut off")
	_run_to(sim, 1, 16)
	check(sim.lunches.is_empty(), "no lunch record is left over")
	var moving := 0
	for p: Person in _workers(sim):
		if not p.state in [Person.State.IN_ROOM, Person.State.AWAY]:
			moving += 1
	check_eq(moving, 0, "nobody is left walking or waiting")
	check(_events(log, Lunch.Event.ABANDONED).size() <= _workers(sim).size(), "each gives up at most once (%d)" % _events(log, Lunch.Event.ABANDONED).size())


func test_an_office_demolished_while_its_staff_are_at_lunch_removes_them_cleanly() -> void:
	var sim := _small()
	_run_to(sim, 1, 11, 30)
	var target := -1
	while target < 0 and sim.now() < _at(1, 14):
		sim.tick()
		for l: Lunch in sim.lunches.values():
			var p: Person = sim.people[l.person_id]
			var r := state.get_room(p.room_id)
			if l.phase == Lunch.Phase.EATING and r.floor_index == 2 and r.bay in [2, 10]:
				target = p.room_id
				break
	check(target > 0, "a floor-2 office (nothing above it) with staff at lunch")
	if target < 0:
		return
	check(state.demolish(target).is_ok(), "demolish it")
	sim.run(60)
	for l: Lunch in sim.lunches.values():
		check(sim.people.has(l.person_id), "no lunch record outlives its worker")
	for p: Person in sim.people.values():
		check(p.room_id != target, "its staff are gone")
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])


# --- 7. save and reload ----------------------------------------------------------------------------

func _same_after_reload(sim: TowerSim, what: String) -> void:
	# A named worker at lunch keeps their name and is found exactly once.
	var named := -1
	for l: Lunch in sim.lunches.values():
		named = l.person_id
		break
	if named > 0:
		check_eq(sim.set_person_name(named, "Lunch Tester"), "", "%s: name a worker at lunch" % what)
	var text := SaveCodec.encode(state, 1, sim)
	check_eq(int(JSON.parse_string(text)["schema_version"]), SaveCodec.LUNCH_VERSION, "%s: format %d" % [what, SaveCodec.LUNCH_VERSION])
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "%s: loads (%s)" % [what, res.error])
	if not res.ok or res.sim == null:
		return
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "%s: restores exactly" % what)
	for i in 4:
		sim.run(3600)
		res.sim.run(3600)
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "%s: identical four hours later" % what)
	if named > 0:
		check_eq(res.sim.find_people("Lunch Tester"), [named] as Array[int], "%s: Find finds the named worker once" % what)


func test_save_and_reload_before_during_and_after_lunch_carry_on_identically() -> void:
	for at: Array in [[11, 55], [12, 30], [13, 20]]:
		var sim := _ordinary()
		_run_to(sim, 1, at[0], at[1])
		check(not sim.lunches.is_empty(), "%02d:%02d: lunches under way" % at)
		var phases := {}
		for l: Lunch in sim.lunches.values():
			phases[l.phase] = true
		if at[0] == 12:
			check(phases.has(Lunch.Phase.EATING) and phases.has(Lunch.Phase.GOING), "12:30: some on their way, some eating")
		if at[0] == 13:
			check(phases.has(Lunch.Phase.RETURNING), "13:20: some returning")
		_same_after_reload(sim, "%02d:%02d" % at)


func _tampered(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	change.call(doc["state"])
	doc["checksum"] = SaveCodec.checksum(doc["state"])
	return JSON.stringify(doc)


func test_format_16_holds_lunches_and_rejects_forged_lunch_state() -> void:
	var sim := _ordinary()
	_run_to(sim, 1, 12, 30)
	var text := SaveCodec.encode(state, 1, sim)
	var doc: Dictionary = JSON.parse_string(text)
	check_eq(SaveCodec.LUNCH_VERSION, 16, "lunches arrive in format 16")
	check_eq(SaveCodec.LUNCH_VERSION, 16, "lunch breaks are format 16")
	check_eq(SaveCodec.SCHEMA_VERSION, 19, "the newest format is the hotfix's 19 (takings of cafés demolished today)")
	check_eq(int(doc["schema_version"]), 16, "written once lunches have started")
	var simd: Dictionary = doc["state"]["sim"]
	check(simd.has("lunches") and (simd["book"] as Dictionary).has("lunch_visits"), "the lunch record and lunch takings are saved")
	check(SaveCodec.decode(text, rules).ok, "the untouched file loads")
	var eating := -1
	var going := -1
	for e: Array in simd["lunches"]["active"]:
		if int(e[2]) == Lunch.Phase.EATING and eating < 0:
			eating = int(e[0])
		if int(e[2]) == Lunch.Phase.GOING and going < 0:
			going = int(e[0])
	var resident := -1
	var office := -1
	for p: Array in simd["people"]:
		if int(p[1]) == int(Person.Kind.RESIDENT) and resident < 0:
			resident = int(p[0])
		if int(p[1]) == int(Person.Kind.WORKER) and office < 0:
			office = int(p[2])
	var idx := func(st: Dictionary, pid: int) -> int:
		var a: Array = st["sim"]["lunches"]["active"]
		for i in a.size():
			if int(a[i][0]) == pid:
				return i
		return -1
	var cases := {
		"a lunch for someone who doesn't exist": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["active"][0][0] = int(st["sim"]["next_person_id"]) + 5,
		"a lunch for a resident": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["active"][0][0] = resident,
		"a phase out of range": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["active"][0][2] = 9,
		"a café that is an office": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["active"][idx.call(st, going)][1] = office,
		"an eater who is not in the café": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["active"][idx.call(st, eating)][2] = Lunch.Phase.RETURNING,
		"two lunches for one worker": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["active"].append((st["sim"]["lunches"]["active"][0] as Array).duplicate()),
		"a reason out of range": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["active"][0][7] = 99,
		"a length out of range": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["active"][0][4] = 99999,
		"a done list out of order": func(st: Dictionary) -> void:
			st["sim"]["lunches"]["done"] = [5, 3],
		"a done list naming someone at lunch": func(st: Dictionary) -> void:
			(st["sim"]["lunches"]["done"] as Array).append(eating)
			(st["sim"]["lunches"]["done"] as Array).sort(),
		"the lunch record missing": func(st: Dictionary) -> void:
			st["sim"].erase("lunches"),
		"lunch takings for a room that takes no guests": func(st: Dictionary) -> void:
			st["sim"]["book"]["lunch_visits"] = [[office, 3]],
		"lunch takings missing": func(st: Dictionary) -> void:
			st["sim"]["book"].erase("lunch_visits"),
	}
	for what: String in cases:
		check(not SaveCodec.decode(_tampered(text, cases[what]), rules).ok, "rejected: %s" % what)
	# More lunch guests than the café takes.
	var crowd := _tampered(text, func(st: Dictionary) -> void:
		var a: Array = st["sim"]["lunches"]["active"]
		var c := int(a[idx.call(st, eating)][1])
		for e: Array in a:
			if int(e[2]) == Lunch.Phase.GOING:
				e[1] = c)
	check(not SaveCodec.decode(crowd, rules).ok or _lunch_total_ok(crowd), "rejected: a café over its lunch capacity")
	var as15 := doc.duplicate(true)
	as15["schema_version"] = 15
	check(not SaveCodec.decode(JSON.stringify(as15), rules).ok, "a file claiming format 15 may not hold lunches")


## True when no café in the file holds more lunch guests than its capacity (the forged-crowd case
## only proves something when it really overfills a café).
func _lunch_total_ok(text: String) -> bool:
	var doc: Dictionary = JSON.parse_string(text)
	var per := {}
	for e: Array in doc["state"]["sim"]["lunches"]["active"]:
		if int(e[2]) in [Lunch.Phase.GOING, Lunch.Phase.EATING]:
			per[int(e[1])] = int(per.get(int(e[1]), 0)) + 1
	for c: int in per:
		if per[c] > rules.get_type("cafe").lunch_capacity:
			return false
	return true


func test_a_format_15_save_loads_and_its_workers_lunch_the_next_day() -> void:
	var sim := _ordinary()
	sim.office_lunches = false # an older build: nobody lunches
	_run_to(sim, 1, 12)
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	check(int(doc["schema_version"]) < 16, "without lunches the older format is written (%d)" % int(doc["schema_version"]))
	check(not (doc["state"]["sim"] as Dictionary).has("lunches"), "and holds no lunch record")
	var res := SaveCodec.decode(JSON.stringify(doc), rules)
	check(res.ok and res.sim != null, "loads: %s" % res.error)
	if res.sim == null:
		return
	state = res.state
	var log := _log(res.sim)
	_run_to(res.sim, 2, 15)
	check(not _events(log, Lunch.Event.SET_OFF).filter(func(e: Array) -> bool: return e[0] >= _at(2, 0)).is_empty(), "lunches happen on the next day")


func test_the_first_format_16_save_keeps_a_verified_pre_16_copy() -> void:
	var dir := ProjectSettings.globalize_path(TestCase.scratch("l1_pre16"))
	TestCase.remove_tree(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var sim := _ordinary()
	_run_to(sim, 1, 10)
	var store := SaveStore.new(rules, dir)
	check(store.save_slot(1, state, sim).ok, "first save, before lunch")
	var first := FileAccess.get_file_as_bytes(store.slot_path(1))
	check(int(JSON.parse_string(first.get_string_from_utf8())["schema_version"]) < 16, "an older format before any lunch")
	_run_to(sim, 1, 12, 30)
	check(store.save_slot(1, state, sim).ok, "second save, with lunches")
	var copies := store.pre_upgrade_copies(1, SaveStore.PRE16_TAG)
	check_eq(copies.size(), 1, "one pre-16 copy")
	if copies.size() == 1:
		check_eq(FileAccess.get_file_as_bytes(copies[0]), first, "byte-identical to the older save")
	TestCase.remove_tree(dir)


# --- 8. determinism -------------------------------------------------------------------------------

func test_two_runs_give_identical_lunches_and_different_days_differ() -> void:
	var logs: Array = []
	for run in 2:
		var sim := _ordinary()
		var log := _log(sim)
		_run_to(sim, 2, 15)
		logs.append(log)
	check_eq(JSON.stringify(logs[0]), JSON.stringify(logs[1]), "two runs: identical lunches")
	var starts := [{}, {}]
	for e: Array in logs[0]:
		if e[2] == Lunch.Event.SET_OFF or e[2] == Lunch.Event.DESK_START:
			var d: int = e[0] / SimClock.SECONDS_PER_DAY
			if d < 2:
				starts[d][e[1]] = e[0] % SimClock.SECONDS_PER_DAY
	var same := 0
	var both := 0
	for pid: int in starts[0]:
		if starts[1].has(pid):
			both += 1
			if starts[0][pid] == starts[1][pid]:
				same += 1
	check(both > 100, "the same workers lunched on both days (%d)" % both)
	check(same < both / 10, "on different days their lunch times differ (%d of %d the same)" % [same, both])


# --- 9. economy -----------------------------------------------------------------------------------

func test_each_served_lunch_guest_pays_once_and_visitors_are_unchanged() -> void:
	var sim := _ordinary()
	var log := _log(sim)
	var reports: Array = []
	sim.day_closed.connect(func(r: Dictionary) -> void: reports.append(r))
	_run_to(sim, 2, 0, 1)
	var plain := _ordinary()
	plain.office_lunches = false
	var plain_reports: Array = []
	plain.day_closed.connect(func(r: Dictionary) -> void: plain_reports.append(r))
	_run_to(plain, 2, 0, 1)
	check(reports.size() == 1 and plain_reports.size() == 1, "day 1 closed in both towers")
	if reports.size() != 1 or plain_reports.size() != 1:
		return
	var r: Dictionary = reports[0]
	var p: Dictionary = plain_reports[0]
	var served := _events(log, Lunch.Event.AT_CAFE).size()
	var price: int = rules.get_type("cafe").revenue_per_guest
	check(served > 100, "lunch guests served on day 1 (%d)" % served)
	check_eq(int(r["lunch_guests"]), served, "the report counts each served lunch guest once")
	check_eq(int(r["lunch_income"]), served * price, "at $%d each" % price)
	check_eq(int(r["visitors"]), int(p["visitors"]), "visitor figures are unchanged")
	check_eq(int(r["income"]["cafe"]), (int(r["visitors"]) + served) * price, "café takings are visitors plus lunch guests")
	check_eq(int(r["income"]["office"]), int(p["income"]["office"]), "rent is unchanged")
	check_eq(int(p["lunch_guests"]), 0, "no lunch guests without lunches")
	check_eq(int(r["staff"]), int(p["staff"]), "tenant figures are unchanged")


## A tower whose one lift is jammed all day (the b3-rush layout, ~660 people on one shaft, cafés
## on the top floor): nobody sets off when the estimate says the café is more than Lunch.MAX_TRIP
## away, nobody waits for a lunch lift on their floor past Lunch.MAX_WAIT, they eat at their desks
## and say why, and every lunch is over well before the evening (found while checking L1 against
## the M1 queue tower, where lunches had still been under way at 18:30).
func test_when_the_lifts_are_jammed_workers_lunch_at_their_desks_rather_than_queue_for_hours() -> void:
	rules = GameRules.load_default()
	state = Rush.build(rules, [32] as Array[int])
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var log := _log(sim)
	_run_to(sim, 1, 16)
	var busy := _events(log, Lunch.Event.DESK_START).filter(func(e: Array) -> bool: return e[4] == Lunch.Why.TOO_BUSY)
	check(busy.size() > 100, "most lunched at their desks because the lifts were jammed (%d)" % busy.size())
	check_eq(sim.lunches.size(), 0, "every lunch over by 16:00")
	check_eq(PersonStatus.lunch_why(Lunch.Why.TOO_BUSY), "the lift queues are too long to reach a café.", "the inspector says why")
	# Nobody waits for a lunch lift on their own floor longer than Lunch.MAX_WAIT (checked every
	# Lunch.WAIT_CHECK seconds): those still waiting then give up and head back to their desks.
	var set_off := {}
	var gave_up := 0
	for e: Array in log:
		if e[2] == Lunch.Event.SET_OFF:
			set_off[e[1]] = e[0]
		elif e[2] == Lunch.Event.RECHOSE and e[4] == Lunch.Why.TOO_BUSY:
			gave_up += 1
			check(set_off.has(e[1]) and e[0] - set_off[e[1]] <= Lunch.MAX_WAIT + Lunch.WAIT_CHECK, "worker %d gave up within %d s of setting off" % [e[1], Lunch.MAX_WAIT + Lunch.WAIT_CHECK])
	check(gave_up > 0, "some gave up waiting for the jammed lift (%d)" % gave_up)

## M1 (docs/FOUNDER-MANAGER-PROPOSAL.md, approved 8169883813): Shano's manager day. Acceptance tests
## 1-7 of the proposal, written before the code. He arrives, works at his desk, makes inspection
## rounds, investigates real problems (a lift queue, a new room, a vacant or cut-off unit, a
## crowded café), takes at most two bounded café breaks, re-plans when the tower changes under him,
## and leaves; deterministic, and identical across save and reload. Synthetic towers only.
## Created By Shane BlackbuRn
extends TestCase

const Rush := preload("res://tools/b3_rush.gd")

var rules: GameRules
var state: TowerState


func before_each() -> void:
	rules = shipped_rules()
	rules.starting_balance = GameRules.MAX_MONEY / 10
	state = TowerState.new(rules)


func _b(type_id: String, bay: int, floor_index: int, height: int = 0) -> RoomInstance:
	var r := state.build(type_id, bay, floor_index, height)
	check(r.is_ok(), "build %s at %d/%d: %s" % [type_id, bay, floor_index, r.message])
	return r.room


## The ordinary tower: 64 bays, lobbies on G, offices on floors 1-4, flats on 5, cafés filling the
## gaps, two lift shafts (the b3-rush layout at a small height), everyone staged in.
func _ordinary() -> TowerSim:
	rules = GameRules.load_default()
	state = Rush.build(rules, [16, 40] as Array[int], 5)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


func _type(room_id: int) -> String:
	var r := state.get_room(room_id)
	return r.type_id if r != null else ""


## Runs to `hh:mm` on `day_n` (1-based). `each_minute` (optional) is called once per game minute.
## Fails on a second founder at any minute; checks consistency at the end.
func _run_to(sim: TowerSim, day_n: int, hh: int, mm: int = 0, each_minute: Callable = Callable()) -> void:
	var target := (day_n - 1) * SimClock.SECONDS_PER_DAY + hh * 3600 + mm * 60
	while state.clock.seconds < target:
		sim.tick()
		if state.clock.seconds % 60 == 0:
			var n := 0
			for p: Person in sim.people.values():
				if p.kind == Person.Kind.FOUNDER:
					n += 1
			if n > 1:
				fail("%d founders at %d" % [n, state.clock.seconds])
				return
			if each_minute.is_valid():
				each_minute.call()
	var problems := sim.verify()
	check(problems.is_empty(), "consistent at day %d %02d:%02d: %s" % [day_n, hh, mm, problems])


## Every decision he makes: [tick, task, room, reason, detail].
func _record(sim: TowerSim) -> Array:
	var log: Array = []
	var ref: WeakRef = weakref(sim) # (a lambda holding the sim it is connected to would never be freed)
	sim.founder_decided.connect(func(task: int, room_id: int, reason: int, detail: Array) -> void:
		log.append([(ref.get_ref() as TowerSim).now(), task, room_id, reason, detail.duplicate()]))
	return log


func _non_office(log: Array) -> Array:
	return log.filter(func(e: Array) -> bool: return e[1] != Outing.Task.OFFICE)


# --- 1. an ordinary day ------------------------------------------------------------------------

func test_an_ordinary_day_desk_first_rounds_bounded_breaks_and_home() -> void:
	var sim := _ordinary()
	var log := _record(sim)
	var present := [0]
	var in_cafe := [0]
	var on_break := [0]
	_run_to(sim, 1, 18, 30, func() -> void:
		var f := sim.founder()
		if f == null:
			return
		present[0] += 1
		if f.state == Person.State.IN_ROOM and _type(f.room_id) == "cafe":
			in_cafe[0] += 1
			var o := sim.founder_outing()
			if o != null and o.task == Outing.Task.BREAK:
				on_break[0] += 1)
	check(present[0] > 7 * 60, "he spent the working day in the building (%d minutes)" % present[0])
	check(log.size() >= 6, "a day of decisions (%d)" % log.size())
	if log.is_empty():
		return
	var offices: Array[int] = []
	for r: RoomInstance in state.rooms():
		if r.type_id == "office":
			offices.append(r.id)
	offices.sort()
	check_eq(sim.founder_desk, offices[0], "his desk is the lowest-id reachable office")
	check_eq(log[0][1], Outing.Task.OFFICE, "his first task is office work")
	check_eq(log[0][2], sim.founder_desk, "at his desk")
	var round_floors := {}
	var breaks: Array = []
	for e: Array in log:
		if e[1] == Outing.Task.ROUND:
			round_floors[state.get_room(e[2]).floor_index] = true
		if e[1] == Outing.Task.BREAK:
			breaks.append(e)
	check(round_floors.size() >= 3, "rounds over at least three floors (%s)" % [round_floors.keys()])
	check(breaks.size() >= 1 and breaks.size() <= 2, "one or two breaks (%d)" % breaks.size())
	var lunch := breaks.filter(func(e: Array) -> bool:
		var sod: int = int(e[0]) % SimClock.SECONDS_PER_DAY
		return sod >= 12 * 3600 and sod < 13 * 3600 + 1800)
	check(lunch.size() == 1, "one break around lunch, 12:00-13:30")
	check(on_break[0] <= 45, "at most 45 minutes of breaks in all (%d)" % on_break[0])
	check(float(in_cafe[0]) / maxf(present[0], 1) <= 0.20, "at most 20%% of his day in cafés (%d of %d minutes)" % [in_cafe[0], present[0]])
	# M1-T (James 8176057676) replaced "back to the office between every task" with circuits: a run
	# away from the desk is at most one circuit (MAX_STOPS stops) and a break that ends it.
	var away := 0
	for i in range(1, log.size()):
		check(log[i][2] != log[i - 1][2], "no destination twice in a row (%s then %s)" % [log[i - 1], log[i]])
		away = 0 if log[i][1] == Outing.Task.OFFICE else away + 1
		check(away <= FounderDay.MAX_STOPS + 1, "back to the office after at most one circuit and a break (%s)" % [log[i]])
	var rounds := log.filter(func(e: Array) -> bool: return e[1] == Outing.Task.ROUND)
	for i in range(1, rounds.size()):
		check(rounds[i][2] != rounds[i - 1][2], "never the same room on two rounds in a row")
	check_eq(log[log.size() - 1][1], Outing.Task.OFFICE, "a final stint at his desk before leaving")
	check(sim.founder() == null, "gone home by 18:30")
	check(sim.founder_absence_reason() != "", "an absence reason is given")


## The allowance is the day's, whatever the time: with both breaks (and all 45 minutes) already
## used, he takes no break at lunch or in the afternoon, and still works his day.
func test_once_the_days_breaks_are_used_he_takes_no_more() -> void:
	var sim := _ordinary()
	var log := _record(sim)
	_run_to(sim, 1, 11, 55)
	check(sim.founder() != null, "in the building before lunch")
	check(log.filter(func(e: Array) -> bool: return e[1] == Outing.Task.BREAK).is_empty(), "no break yet")
	sim.founder_day.breaks = FounderDay.MAX_BREAKS
	sim.founder_day.break_secs = FounderDay.BREAK_TOTAL
	var from := log.size()
	_run_to(sim, 1, 18)
	var after := log.slice(from)
	check(after.size() >= 3, "he carried on with his day (%d decisions)" % after.size())
	check(after.filter(func(e: Array) -> bool: return e[1] == Outing.Task.BREAK).is_empty(), "and took no further break")


# --- 2. a real rush queue ----------------------------------------------------------------------

func test_a_real_lift_queue_is_investigated_soon_and_named_in_the_inspector() -> void:
	rules = GameRules.load_default()
	state = Rush.build(rules, [32] as Array[int]) # ~660 people on one shaft: real queues all day
	var sim := TowerSim.new(state)
	# M1's reaction, timed against the day as recorded before lunch breaks: on this saturated shaft
	# L1's lunch trips keep the queue long into the afternoon, so he is still queuing at 16:00 (the
	# known limitation in docs/OFFICE-LUNCH-PROPOSAL.md §8, measured there).
	sim.office_lunches = false
	sim.stage_full_occupancy()
	var log := _record(sim)
	var first_alert := [-1]
	var checked := [false]
	var text := [""]
	var verified := [true]
	var ref: WeakRef = weakref(sim)
	sim.founder_decided.connect(func(task: int, _room: int, reason: int, detail: Array) -> void:
		if task == Outing.Task.INVESTIGATE and reason == Outing.Reason.QUEUE:
			var car: LiftCar = (ref.get_ref() as TowerSim).cars.get(detail[0])
			var waiting: int = (car.waiting.get(detail[1], []) as Array).size() if car != null else 0
			if waiting < TowerSim.FOUNDER_QUEUE_ALERT:
				verified[0] = false)
	_run_to(sim, 1, 16, 0, func() -> void:
		var f := sim.founder()
		if f == null:
			return
		var o := sim.founder_outing()
		if first_alert[0] < 0 and o != null and o.task == Outing.Task.OFFICE and f.state == Person.State.IN_ROOM:
			for car: LiftCar in sim.cars.values():
				for fl: int in car.waiting:
					if (car.waiting[fl] as Array).size() >= TowerSim.FOUNDER_QUEUE_ALERT:
						first_alert[0] = sim.now()
		if not checked[0] and o != null and o.reason == Outing.Reason.QUEUE and f.state == Person.State.IN_ROOM:
			checked[0] = true
			text[0] = PersonStatus.describe(sim, state, f))
	var inv := log.filter(func(e: Array) -> bool: return e[1] == Outing.Task.INVESTIGATE and e[3] == Outing.Reason.QUEUE)
	check(first_alert[0] >= 0, "a queue of %d or more formed while he worked at his desk" % TowerSim.FOUNDER_QUEUE_ALERT)
	check(not inv.is_empty(), "he investigated a lift queue")
	if inv.is_empty() or first_alert[0] < 0:
		return
	check(int(inv[0][0]) - first_alert[0] <= 10 * 60, "within 10 minutes of it forming (%d s)" % (int(inv[0][0]) - first_alert[0]))
	check(verified[0], "every queue he went to had at least %d waiting when he chose it" % TowerSim.FOUNDER_QUEUE_ALERT)
	var shaft := state.get_room(inv[0][4][0])
	check(checked[0], "he reached the landing")
	check(text[0].contains("bays %d–%d" % [shaft.bay, shaft.end_bay() - 1]), "the inspector names the shaft: %s" % text[0])
	check(text[0].contains(PersonStatus.floor_title(inv[0][4][1])), "and the floor: %s" % text[0])
	check(text[0].contains("waiting"), "and how many wait: %s" % text[0])


# --- 3. new construction -----------------------------------------------------------------------

func test_a_room_built_during_the_day_is_his_next_visit() -> void:
	for x in [0, 6, 12, 18, 24, 30]:
		_b("lobby", x, 0)
	_b("lift", 18, 0, 4)
	for f in [1, 2]:
		_b("office", 2, f)
		_b("office", 10, f)
		_b("cafe", 21, f)
		_b("office", 27, f)
	_b("cafe", 21, 3)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var log := _record(sim)
	_run_to(sim, 1, 14, 10) # after lunch, before any afternoon break: nothing else is due
	check(sim.founder() != null, "in the building at 14:10")
	var fresh := _b("office", 27, 3)
	var from := log.size()
	_run_to(sim, 1, 16)
	var next := _non_office(log.slice(from))
	check(not next.is_empty(), "he went on with his day (%d decisions)" % next.size())
	if next.is_empty():
		return
	check_eq(next[0][2], fresh.id, "the new office is his next visit")
	check_eq(next[0][3], Outing.Reason.NEW_ROOM, "to see the room built today")


# --- 4. fallbacks ------------------------------------------------------------------------------

func test_with_no_office_he_works_from_the_lobby() -> void:
	_b("lobby", 0, 0)
	_b("cafe", 6, 0)
	var sim := TowerSim.new(state)
	var log := _record(sim)
	_run_to(sim, 1, 10)
	var f := sim.founder()
	check(f != null, "in the building")
	check(not log.is_empty() and log[0][1] == Outing.Task.OFFICE and _type(log[0][2]) == "lobby", "his desk work is in the lobby")
	check_eq(log[0][3] if not log.is_empty() else -1, Outing.Reason.LOBBY_DESK, "because there is no office yet")
	if f != null:
		check(PersonStatus.describe(sim, state, f).to_lower().contains("working from the lobby"), "the inspector says so")


func test_with_no_cafe_he_comes_in_and_takes_no_break() -> void:
	for x in [0, 6, 12]:
		_b("lobby", x, 0)
	_b("lift", 6, 0, 3)
	_b("office", 0, 1)
	_b("office", 9, 1)
	_b("office", 0, 2)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var log := _record(sim)
	_run_to(sim, 1, 10)
	check(sim.founder() != null, "no café, but he comes in")
	_run_to(sim, 1, 18)
	check(log.filter(func(e: Array) -> bool: return e[1] == Outing.Task.BREAK).is_empty(), "no café: no break, and no error")


func test_with_neither_he_still_comes_in_and_without_a_lobby_he_cannot() -> void:
	_b("lobby", 0, 0)
	var sim := TowerSim.new(state)
	_run_to(sim, 1, 10)
	var f := sim.founder()
	check(f != null and f.state == Person.State.IN_ROOM and _type(f.room_id) == "lobby", "a lobby alone: he works from it")
	state = TowerState.new(rules)
	var empty := TowerSim.new(state)
	_run_to(empty, 1, 10)
	check(empty.founder() == null, "no lobby: he can't come in")
	check(empty.founder_absence_reason().to_lower().contains("lobby"), "the reason names the lobby (%s)" % empty.founder_absence_reason())


# --- 5. disruption -----------------------------------------------------------------------------

func test_a_target_demolished_on_the_way_makes_him_replan_without_stranding() -> void:
	var sim := _ordinary()
	var log := _record(sim)
	_run_to(sim, 1, 9, 45)
	var target := [-1]
	var id := sim.founder_id
	# Wait for a round or investigation he is travelling to, then demolish its room.
	var t0 := sim.now()
	while target[0] < 0 and sim.now() < t0 + 4 * 3600:
		sim.tick()
		var o := sim.founder_outing()
		var f := sim.founder()
		if o != null and f != null and o.task != Outing.Task.OFFICE and f.state != Person.State.IN_ROOM:
			target[0] = o.room_id
	check(target[0] >= 0, "caught him on the way to a room")
	if target[0] < 0:
		return
	var before := log.size()
	check(state.demolish(target[0]).is_ok(), "demolish it")
	_run_to(sim, 1, int((sim.now() % SimClock.SECONDS_PER_DAY) / 3600) + 1, 0)
	var f := sim.founder()
	check(f != null and f.id == id, "he is still in the building, the same person")
	var after := log.slice(before)
	check(not after.is_empty() and after[0][2] != target[0], "he chose somewhere else")
	check(after.size() <= 4, "without looping (%d decisions in the hour)" % after.size())


func _until(sim: TowerSim, limit_s: int, cond: Callable) -> bool:
	var t0 := sim.now()
	while sim.now() < t0 + limit_s:
		sim.tick()
		if cond.call():
			return true
	return false


func test_his_desk_demolished_while_he_is_elsewhere_moves_him_to_another_office() -> void:
	for x in [0, 6, 12, 18, 24, 30]:
		_b("lobby", x, 0)
	_b("lift", 18, 0, 3)
	_b("office", 10, 1) # his desk (the lowest id, beside the lift): nothing stands on it
	_b("office", 27, 1)
	_b("office", 27, 2)
	_b("cafe", 21, 1)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	_run_to(sim, 1, 9, 45)
	var old := sim.founder_desk
	check(old > 0, "he has a desk")
	var away := _until(sim, 6 * 3600, func() -> bool:
		var f := sim.founder()
		return f != null and f.state == Person.State.IN_ROOM and f.room_id != old)
	check(away, "he went to another room")
	var gone := state.demolish(old)
	check(gone.is_ok(), "demolish his desk office: %s" % gone.message)
	_run_to(sim, 1, 16)
	check(sim.founder() != null, "still in the building")
	check(sim.founder_desk != old and _type(sim.founder_desk) == "office", "a new desk in another office (%d)" % sim.founder_desk)


## The recorded M1 rule: with no floor left under him he is stranded, leaves for the day (like a
## visitor) and comes back the next morning to whatever desk the tower then offers.
func test_the_room_he_stands_in_demolished_sends_him_home_until_tomorrow() -> void:
	for x in [0, 6, 12, 18, 24, 30]:
		_b("lobby", x, 0)
	_b("lift", 18, 0, 3)
	_b("office", 10, 1)
	_b("cafe", 21, 1)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	_run_to(sim, 1, 11, 50)
	var cafe := [0]
	var in_cafe := _until(sim, 3 * 3600, func() -> bool:
		var f := sim.founder()
		if f != null and f.state == Person.State.IN_ROOM and _type(f.room_id) == "cafe":
			cafe[0] = f.room_id
			return true
		return false)
	check(in_cafe, "on his lunch break in the café")
	if not in_cafe:
		return
	var id := sim.founder_id
	check(state.demolish(cafe[0]).is_ok(), "demolish the café he is in")
	_run_to(sim, 1, 15)
	check(sim.founder() == null, "stranded: gone home for the day")
	check(sim.founder_absence_reason().contains("tomorrow"), "the reason says he is back tomorrow")
	_run_to(sim, 2, 10)
	var f := sim.founder()
	check(f != null and f.id == id, "back the next morning, the same person")
	check_eq(sim.founder_desk, state.get_room(sim.founder_desk).id if sim.founder_desk > 0 else -1, "at a desk that exists")


# --- 6. save and reload ------------------------------------------------------------------------

func _same_after_reload(sim: TowerSim, what: String) -> void:
	var text := SaveCodec.encode(state, 1, sim)
	# No Manager's Office: format 14, or L1's format 16 once anyone has had a lunch break.
	var want := SaveCodec.LUNCH_VERSION if sim.has_lunches() else SaveCodec.CIRCUIT_VERSION
	check_eq(int(JSON.parse_string(text)["schema_version"]), want, "%s: format %d (no Manager's Office)" % [what, want])
	var res := SaveCodec.decode(text, rules)
	check(res.ok and res.sim != null, "%s: loads (%s)" % [what, res.error])
	if not res.ok or res.sim == null:
		return
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(sim.snapshot()), "%s: restores exactly" % what)
	var copy := sim
	for i in 4:
		copy.run(3600)
		res.sim.run(3600)
	check_eq(JSON.stringify(res.sim.snapshot()), JSON.stringify(copy.snapshot()), "%s: identical four hours later" % what)
	var found := res.sim.find_people(TowerSim.FOUNDER_NAME)
	check(found.size() <= 1, "%s: never duplicated" % what)
	if res.sim.founder() != null:
		check_eq(found, [res.sim.founder_id], "%s: Find finds him" % what)


func test_save_and_reload_mid_trip_mid_task_and_mid_break_carry_on_identically() -> void:
	for want: String in ["trip", "task", "break"]:
		var sim := _ordinary()
		var hit := false
		_run_to(sim, 1, 9, 30)
		var t0 := sim.now()
		while not hit and sim.now() < t0 + 6 * 3600:
			sim.tick()
			var f := sim.founder()
			var o := sim.founder_outing()
			if f == null or o == null:
				continue
			match want:
				"trip":
					hit = f.state in [Person.State.WALKING, Person.State.WAITING, Person.State.RIDING, Person.State.ON_STAIRS]
				"task":
					hit = f.state == Person.State.IN_ROOM and o.task in [Outing.Task.ROUND, Outing.Task.INVESTIGATE]
				"break":
					hit = f.state == Person.State.IN_ROOM and o.task == Outing.Task.BREAK
		check(hit, "reached a moment mid-%s" % want)
		if hit:
			_same_after_reload(sim, "mid-%s" % want)


func _tampered(text: String, change: Callable) -> String:
	var doc: Dictionary = JSON.parse_string(text)
	change.call(doc["state"])
	doc["checksum"] = SaveCodec.checksum(doc["state"])
	return JSON.stringify(doc)


func test_format_13_holds_his_day_and_rejects_forged_task_state() -> void:
	var sim := _ordinary()
	_run_to(sim, 1, 11)
	var text := SaveCodec.encode(state, 1, sim)
	var doc: Dictionary = JSON.parse_string(text)
	check_eq(int(doc["schema_version"]), SaveCodec.CIRCUIT_VERSION, "format 13 once he has had a task (now 14, M1-T)")
	check_eq(SaveCodec.OUTING_VERSION, 13, "his day arrived in format 13 (M1)")
	check_eq(SaveCodec.CIRCUIT_VERSION, 14, "and 14 adds his circuit (M1-T)")
	check_eq(SaveCodec.MANAGER_OFFICE_VERSION, 15, "15 is only for his office (M3)")
	check_eq(SaveCodec.LUNCH_VERSION, 16, "then 16 for lunch breaks (L1)")
	check_eq(SaveCodec.STREET_VERSION, 17, "17 for street routes (ST1)")
	check_eq(SaveCodec.INTERIOR_STAIRS_VERSION, 18, "then 18 for interior stairs (IS1)")
	check_eq(SaveCodec.CLOSED_TAKINGS_VERSION, SaveCodec.SCHEMA_VERSION, "and the newest, 19, for takings of cafés demolished today (hotfix)")
	var simd: Dictionary = doc["state"]["sim"]
	check(simd.has("outings") and simd.has("founder_day"), "the outing record and his day are saved")
	check(SaveCodec.decode(text, rules).ok, "the untouched file loads")
	var other := -1
	for p: Array in simd["people"]:
		if int(p[1]) == int(Person.Kind.WORKER):
			other = int(p[0])
			break
	var cases := {
		"an outing for someone who doesn't exist": func(st: Dictionary) -> void:
			st["sim"]["outings"][0][0] = int(st["sim"]["next_person_id"]) + 5,
		"an outing for an office worker": func(st: Dictionary) -> void:
			st["sim"]["outings"][0][0] = other,
		"a task out of range": func(st: Dictionary) -> void:
			st["sim"]["outings"][0][1] = 99,
		"a target room that doesn't exist": func(st: Dictionary) -> void:
			st["sim"]["outings"][0][2] = 999999,
		"a reason out of range": func(st: Dictionary) -> void:
			st["sim"]["outings"][0][5] = -4,
		"a goal off the plot": func(st: Dictionary) -> void:
			st["sim"]["outings"][0][3] = 1 << 20,
		"two outings for him": func(st: Dictionary) -> void:
			st["sim"]["outings"].append((st["sim"]["outings"][0] as Array).duplicate()),
		"his day missing": func(st: Dictionary) -> void:
			st["sim"].erase("founder_day"),
		"a desk that isn't an office or lobby": func(st: Dictionary) -> void:
			var cafe := -1
			for r: Dictionary in st["rooms"]:
				if r["type"] == "cafe":
					cafe = int(r["id"])
			st["sim"]["founder_day"]["desk"] = cafe,
		"more than two breaks": func(st: Dictionary) -> void:
			st["sim"]["founder_day"]["breaks"] = 3,
		"too many remembered visits": func(st: Dictionary) -> void:
			var v: Array = []
			for i in 300:
				v.append([i + 1, 0])
			st["sim"]["founder_day"]["visits"] = v,
		"a cooldown of an unknown kind": func(st: Dictionary) -> void:
			st["sim"]["founder_day"]["cooldowns"] = [[7, 1, 0, 10]],
	}
	for what: String in cases:
		check(not SaveCodec.decode(_tampered(text, cases[what]), rules).ok, "rejected: %s" % what)
	var as12 := _tampered(text, func(st: Dictionary) -> void: pass)
	var d12: Dictionary = JSON.parse_string(as12)
	d12["schema_version"] = 12
	check(not SaveCodec.decode(JSON.stringify(d12), rules).ok, "a file claiming format 12 may not hold task state")


func test_an_older_save_with_him_in_a_cafe_loads_and_he_decides_afresh() -> void:
	var sim := _ordinary()
	sim.office_lunches = false # a format 10 file predates lunch breaks (L1): nobody at lunch in it
	var hit := false
	_run_to(sim, 1, 11, 50)
	while not hit and sim.now() < 15 * 3600:
		sim.tick()
		var f := sim.founder()
		var o := sim.founder_outing()
		hit = f != null and o != null and o.task == Outing.Task.BREAK and f.state == Person.State.IN_ROOM
	check(hit, "on a café break")
	if not hit:
		return
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 1, sim))
	doc["state"]["sim"].erase("outings")
	doc["state"]["sim"].erase("founder_day")
	doc["schema_version"] = SaveCodec.IDENTITY_VERSION
	for r: Dictionary in doc["state"]["rooms"]:
		r.erase("skip")
	doc["state"]["sim"].erase("lift_rechosen")
	doc["checksum"] = SaveCodec.checksum(doc["state"])
	var res := SaveCodec.decode(JSON.stringify(doc), rules)
	check(res.ok and res.sim != null, "a format 10 file with him in a café loads: %s" % res.error)
	if res.sim == null:
		return
	check(res.sim.founder_outing() == null, "no task state in the older file")
	var decided := [false]
	res.sim.founder_decided.connect(func(_t: int, _r: int, _re: int, _d: Array) -> void: decided[0] = true)
	res.sim.run(120)
	check(decided[0] and res.sim.founder_outing() != null, "within two minutes he decides afresh")
	check(res.sim.verify().is_empty(), "consistent: %s" % [res.sim.verify()])


func test_the_first_format_13_save_keeps_a_verified_pre_13_copy() -> void:
	var dir := ProjectSettings.globalize_path(TestCase.scratch("m1_pre13"))
	TestCase.remove_tree(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var sim := _ordinary()
	_run_to(sim, 1, 8) # before his first visit: an older format
	var store := SaveStore.new(rules, dir)
	check(store.save_slot(1, state, sim).ok, "first save")
	var first := FileAccess.get_file_as_bytes(store.slot_path(1))
	check(int(JSON.parse_string(first.get_string_from_utf8())["schema_version"]) < 13, "written in an older format before he arrives")
	_run_to(sim, 1, 11)
	check(store.save_slot(1, state, sim).ok, "second save, with his day")
	var copies := store.pre_upgrade_copies(1, SaveStore.PRE13_TAG)
	check_eq(copies.size(), 1, "one pre-13 copy")
	if copies.size() == 1:
		check_eq(FileAccess.get_file_as_bytes(copies[0]), first, "byte-identical to the older save")
	TestCase.remove_tree(dir)


# --- 7. determinism ----------------------------------------------------------------------------

func test_two_runs_give_identical_days_and_different_days_differ() -> void:
	var logs: Array = []
	for run in 2:
		var sim := _ordinary()
		var log := _record(sim)
		_run_to(sim, 2, 18)
		logs.append(log)
	check(not (logs[0] as Array).is_empty(), "decisions were made")
	check_eq(JSON.stringify(logs[0]), JSON.stringify(logs[1]), "two runs: identical days")
	var day_rounds := [[], []]
	for e: Array in logs[0]:
		if e[1] == Outing.Task.ROUND:
			day_rounds[int(e[0]) / SimClock.SECONDS_PER_DAY].append(e[2])
	check(not (day_rounds[0] as Array).is_empty() and not (day_rounds[1] as Array).is_empty(), "rounds on both days")
	check(day_rounds[0] != day_rounds[1], "different days give different rounds (%s / %s)" % day_rounds)

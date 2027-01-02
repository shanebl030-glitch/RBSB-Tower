## M1-T (James 8176057676; docs/M1T-M3-PROPOSAL.md §2): a roaming manager. Measured before this
## change (tools/m1_day_audit.gd): about 70% of his day at the desk and 5-8% inspecting, because
## every outing was one stop followed by a 30-60 minute desk stint.
## The rules tested here:
## - office blocks: a morning block on arrival (30-45 min), a short midday block after lunch
##   (15-25 min), desk checks of 10-20 min between circuits, and the final stint;
## - circuits of 3-5 stops, from stop to stop without going back to the desk;
## - after the first stop, the nearest floor wins among rooms not yet seen today;
## - a busy landing (a queue at or above the alert level on his floor) keeps a circuit's routine
##   stops on his own floor;
## - no field work starts from 16:15 (the final stint);
## - the targets: desk 30-45% over the days measured (time-weighted, at least three days) with
##   every day at 25-45% (owner decision 8211901247), field 25-40%, at least 12 rooms and at least
##   3 of 5 floors a day in the modest tower; breaks, one founder and consistency unchanged.
## Counting is honest: a room counts only once he is inside it on that outing.
## Synthetic towers only. Created By Shane BlackbuRn
extends TestCase

const Rush := preload("res://tools/b3_rush.gd")

var rules: GameRules
var state: TowerState


func _modest() -> TowerSim:
	rules = GameRules.load_default()
	state = Rush.build(rules, [16, 40] as Array[int], 5)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	return sim


## M1-T desk target (owner decision 8211901247, option 1): 30-45% of his time on site, measured
## over at least three days (time-weighted), and every day at least 25% and at most 45%. Returns
## the problems, empty when met. `desk` and `present` are minutes per day.
static func desk_share_problems(desk: Array, present: Array) -> Array[String]:
	var out: Array[String] = []
	if desk.size() < 3 or desk.size() != present.size():
		out.append("at least three days are needed (%d)" % desk.size())
		return out
	var total_desk := 0
	var total_present := 0
	for i in desk.size():
		total_desk += int(desk[i])
		total_present += int(present[i])
		if int(present[i]) <= 0:
			out.append("day %d: nobody on site to measure" % (i + 1))
			continue
		var share := float(desk[i]) / float(present[i])
		if share < 0.25 or share > 0.45:
			out.append("day %d: desk %.1f%%, outside 25-45%%" % [i + 1, 100.0 * share])
	var all_share := float(total_desk) / maxf(total_present, 1)
	if all_share < 0.30 or all_share > 0.45:
		out.append("over %d days: desk %.1f%%, outside 30-45%%" % [desk.size(), 100.0 * all_share])
	return out


## Every decision: [tick, task, room, reason, detail, dwell, his floor when deciding].
func _record(sim: TowerSim) -> Array:
	var log: Array = []
	var ref: WeakRef = weakref(sim)
	sim.founder_decided.connect(func(task: int, room_id: int, reason: int, detail: Array) -> void:
		var s: TowerSim = ref.get_ref()
		var o := s.founder_outing()
		var f := s.founder()
		log.append([s.now(), task, room_id, reason, detail.duplicate(), o.dwell if o != null else -1, f.floor if f != null else -99]))
	return log


func _run_to(sim: TowerSim, day_n: int, hh: int, each_minute: Callable = Callable()) -> void:
	var target := (day_n - 1) * SimClock.SECONDS_PER_DAY + hh * 3600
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
	check(problems.is_empty(), "consistent at day %d %02d:00: %s" % [day_n, hh, problems])


static func _field(task: int) -> bool:
	return task == Outing.Task.ROUND or task == Outing.Task.INVESTIGATE


## The circuits in a log: each a run of field decisions between desk or break decisions.
static func _circuits(log: Array) -> Array:
	var out: Array = []
	var cur: Array = []
	for e: Array in log:
		if _field(e[1]):
			cur.append(e)
		else:
			if not cur.is_empty():
				out.append(cur)
			cur = []
	if not cur.is_empty():
		out.append(cur)
	return out


func test_circuits_visit_several_rooms_before_going_back_to_the_desk() -> void:
	var sim := _modest()
	var log := _record(sim)
	_run_to(sim, 1, 19)
	var circuits := _circuits(log)
	check(circuits.size() >= 2, "several circuits in the day (%d)" % circuits.size())
	var longest := 0
	for c: Array in circuits:
		longest = maxi(longest, c.size())
		check(c.size() <= FounderDay.MAX_STOPS, "a circuit has at most %d stops (%d)" % [FounderDay.MAX_STOPS, c.size()])
	check(longest >= FounderDay.MIN_STOPS, "at least one full circuit of %d+ stops (longest %d)" % [FounderDay.MIN_STOPS, longest])
	for i in range(1, log.size()):
		check(log[i][2] != log[i - 1][2], "no destination twice in a row (%s then %s)" % [log[i - 1], log[i]])
	for c: Array in circuits:
		var rooms := {}
		for e: Array in c:
			check(not rooms.has(e[2]), "no room twice in one circuit (%s)" % [c])
			rooms[e[2]] = true
	check(sim.founder() == null, "gone home by 19:00")


func test_office_blocks_morning_midday_checks_and_final_stint() -> void:
	var sim := _modest()
	var log := _record(sim)
	_run_to(sim, 1, 19)
	if log.is_empty():
		fail("no decisions")
		return
	check_eq(log[0][1], Outing.Task.OFFICE, "the day starts at the desk")
	check(log[0][5] >= FounderDay.MORNING_MIN and log[0][5] < FounderDay.MORNING_MIN + FounderDay.MORNING_SPREAD,
			"a morning block of 30-45 minutes (%d s)" % log[0][5])
	var after_lunch := false
	var checks := 0
	for i in range(1, log.size()):
		var e: Array = log[i]
		var sod := int(e[0]) % SimClock.SECONDS_PER_DAY
		if log[i - 1][1] == Outing.Task.BREAK and log[i - 1][3] == Outing.Reason.LUNCH:
			check_eq(e[1], Outing.Task.OFFICE, "back to the desk after lunch")
			check(e[5] >= FounderDay.MIDDAY_MIN and e[5] < FounderDay.MIDDAY_MIN + FounderDay.MIDDAY_SPREAD,
					"a midday block of 15-25 minutes (%d s)" % e[5])
			after_lunch = true
		elif e[1] == Outing.Task.OFFICE and e[3] == Outing.Reason.DESK and _field(log[i - 1][1]):
			check(e[5] >= FounderDay.CHECK_MIN and e[5] < FounderDay.CHECK_MIN + FounderDay.CHECK_SPREAD,
					"a desk check of 10-20 minutes between circuits (%d s)" % e[5])
			checks += 1
		if _field(e[1]):
			check(sod < FounderDay.FINAL_FROM, "no field work from 16:15 (%s)" % [e])
	check(after_lunch, "he had lunch and a midday block")
	check(checks >= 1, "desk checks between circuits (%d)" % checks)
	check_eq(log[log.size() - 1][1], Outing.Task.OFFICE, "a final stint at the desk")


## Three working days in the modest tower, sampled each minute.
func test_the_day_is_mostly_field_work_with_coverage_and_the_old_limits() -> void:
	var sim := _modest()
	var log := _record(sim)
	var desk_days: Array = []
	var present_days: Array = []
	for d in [1, 2, 3]:
		var present := [0]
		var desk := [0]
		var field := [0]
		var cafe := [0]
		var reached := {}
		var floors := {}
		var from := log.size()
		_run_to(sim, d + 1 if d < 3 else 3, 0 if d < 3 else 19, func() -> void:
			var f := sim.founder()
			if f == null or f.state == Person.State.AWAY:
				return
			present[0] += 1
			var o := sim.founder_outing()
			if o == null or f.state != Person.State.IN_ROOM or f.room_id != o.room_id:
				return
			if o.task == Outing.Task.OFFICE:
				desk[0] += 1
			elif o.task == Outing.Task.BREAK:
				cafe[0] += 1
			else:
				field[0] += 1
				reached[o.room_id] = true
				floors[state.get_room(o.room_id).floor_index] = true)
		var p := maxf(present[0], 1)
		var day_log := log.slice(from)
		var breaks := day_log.filter(func(e: Array) -> bool: return e[1] == Outing.Task.BREAK)
		check(present[0] > 7 * 60, "day %d: a working day in the building (%d min)" % [d, present[0]])
		desk_days.append(desk[0])
		present_days.append(present[0])
		print("    m1t day %d: desk %.1f%%, field %.1f%%, breaks %d min, %d rooms, %d floors" % [d, 100.0 * desk[0] / p, 100.0 * field[0] / p, cafe[0], reached.size(), floors.size()])
		check(field[0] / p >= 0.25 and field[0] / p <= 0.40, "day %d: field 25-40%% (%.1f%%)" % [d, 100.0 * field[0] / p])
		check(reached.size() >= 12, "day %d: at least 12 rooms reached (%d)" % [d, reached.size()])
		check(floors.size() >= 3, "day %d: at least 3 of 5 floors (%s)" % [d, floors.keys()])
		check(breaks.size() >= 1 and breaks.size() <= FounderDay.MAX_BREAKS, "day %d: one or two breaks (%d)" % [d, breaks.size()])
		check(cafe[0] <= 45, "day %d: at most 45 minutes of breaks (%d)" % [d, cafe[0]])
	var desk_sum := 0
	var present_sum := 0
	for i in desk_days.size():
		desk_sum += int(desk_days[i])
		present_sum += int(present_days[i])
	print("    m1t over 3 days: desk %.1f%%" % (100.0 * desk_sum / maxf(present_sum, 1)))
	var problems := desk_share_problems(desk_days, present_days)
	check(problems.is_empty(), "desk 30-45%% over three days, every day 25-45%%: %s" % [problems])


## Mid-circuit in the modest tower, a queue at the alert level is put at his own landing (and then
## taken away again): every stop he would choose is then on his floor, or that queue itself, or a
## break. Without the queue the same choice includes other floors (so the rule is what changed it).
func test_a_busy_landing_keeps_his_stops_on_his_floor() -> void:
	var sim := _modest()
	_record(sim)
	# A moment mid-circuit, in a room, when a field stop on another floor is among the first three
	# he would weigh (the queue stop, put first, then still leaves it within MAX_TRIES).
	var f: Person = null
	var found := false
	while state.clock.seconds < 3 * SimClock.SECONDS_PER_DAY and not found:
		sim.tick()
		f = sim.founder()
		if f != null and f.state == Person.State.IN_ROOM and sim.founder_day.stops > 0 and f.room_id != sim.founder_desk \
				and state.clock.seconds % 60 == 0:
			var here := f.floor
			found = sim.founder_day._candidates(f, true).slice(0, 3).any(func(o: Outing) -> bool:
				return o.task != Outing.Task.BREAK and state.get_room(o.room_id).floor_index != here)
	check(found, "a mid-circuit moment with a stop on another floor in view")
	if not found:
		return
	var car: LiftCar = sim.cars[sim._car_order[0]]
	var had: Variant = car.waiting.get(f.floor, null)
	var others: Array = []
	for pid: int in sim.people:
		if pid != f.id and others.size() < TowerSim.FOUNDER_QUEUE_ALERT:
			others.append(pid)
	car.waiting[f.floor] = others
	var busy := sim.founder_day._candidates(f, true)
	if had == null:
		car.waiting.erase(f.floor)
	else:
		car.waiting[f.floor] = had
	check(not busy.is_empty(), "something is still offered")
	for o: Outing in busy:
		var ok := o.task == Outing.Task.BREAK or o.reason == Outing.Reason.QUEUE or state.get_room(o.room_id).floor_index == f.floor
		check(ok, "busy landing: only his floor, the queue or a break (%s to floor %d)" % [Outing.Reason.keys()[o.reason], state.get_room(o.room_id).floor_index])
	check(sim.verify().is_empty(), "the tower is consistent after the probe")


## The circuit counter is saved (format 14) and a reload mid-circuit carries on identically.
func test_a_reload_mid_circuit_carries_on_identically() -> void:
	var sim := _modest()
	var log := _record(sim)
	var mid := [-1]
	_run_to(sim, 1, 16, func() -> void:
		if mid[0] < 0 and sim.founder_day.stops > 0 and sim.founder() != null and sim.founder().state == Person.State.IN_ROOM:
			mid[0] = sim.now())
	check(mid[0] > 0, "he was mid-circuit at some point")
	var sim2 := _modest()
	var log2 := _record(sim2)
	while state.clock.seconds < mid[0]:
		sim2.tick()
	var stops_before := sim2.founder_day.stops
	var text := SaveCodec.encode(state, 0, sim2)
	check_eq(int((JSON.parse_string(text) as Dictionary)["schema_version"]), 14, "written as format 14")
	var dec := SaveCodec.decode(text, rules)
	check(dec.ok, "reloads: %s" % dec.error)
	if not dec.ok:
		return
	check_eq(dec.sim.founder_day.stops, stops_before, "the stops left are restored")
	var from := log2.size()
	var log3 := _record(dec.sim)
	var end: int = mid[0] + 3 * 3600
	while state.clock.seconds < end:
		sim2.tick()
	while dec.state.clock.seconds < end:
		dec.sim.tick()
	var a := log2.slice(from).map(func(e: Array) -> Array: return e.slice(0, 4))
	var b := log3.map(func(e: Array) -> Array: return e.slice(0, 4))
	check_eq(b, a, "the same decisions after the reload as without it")
	check(log.size() > 0, "fixture ran")


func test_the_circuit_counter_is_checked_on_load() -> void:
	var sim := _modest()
	_record(sim)
	while state.clock.seconds < 11 * 3600:
		sim.tick()
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 0, sim))
	for bad: Variant in [-1, FounderDay.MAX_STOPS + 1, "2", 1.5]:
		var d2: Dictionary = doc.duplicate(true)
		d2["state"]["sim"]["founder_day"]["stops"] = bad
		d2["checksum"] = SaveCodec.checksum(d2["state"])
		check(not SaveCodec.decode(JSON.stringify(d2), rules).ok, "stops = %s is refused" % [bad])
	var d3: Dictionary = doc.duplicate(true)
	(d3["state"]["sim"]["founder_day"] as Dictionary).erase("stops")
	d3["checksum"] = SaveCodec.checksum(d3["state"])
	check(not SaveCodec.decode(JSON.stringify(d3), rules).ok, "a format 14 file without the counter is refused")
	var d4: Dictionary = doc.duplicate(true)
	d4["schema_version"] = 13
	d4["checksum"] = SaveCodec.checksum(d4["state"])
	check(not SaveCodec.decode(JSON.stringify(d4), rules).ok, "a format 13 file holding the counter is refused")
	var d5: Dictionary = doc.duplicate(true)
	d5["schema_version"] = 13
	(d5["state"]["sim"]["founder_day"] as Dictionary).erase("stops")
	d5["checksum"] = SaveCodec.checksum(d5["state"])
	var r := SaveCodec.decode(JSON.stringify(d5), rules)
	check(r.ok, "a format 13 file (M1) still loads: %s" % r.error)
	if r.ok:
		check_eq(r.sim.founder_day.stops, 0, "with no circuit under way")


## The first format 14 save over an M1 (format 13) save keeps a byte-identical copy of it, which
## the M1 build (format 13 only) can still open.
func test_the_first_format_14_save_keeps_a_verified_pre_14_copy() -> void:
	var dir := ProjectSettings.globalize_path(TestCase.scratch("m1t_pre14"))
	TestCase.remove_tree(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var sim := _modest()
	_record(sim)
	while state.clock.seconds < 11 * 3600:
		sim.tick()
	var store := SaveStore.new(rules, dir)
	# A format 13 file as the M1 build wrote it: no circuit counter.
	var doc: Dictionary = JSON.parse_string(SaveCodec.encode(state, 0, sim))
	doc["schema_version"] = 13
	(doc["state"]["sim"]["founder_day"] as Dictionary).erase("stops")
	doc["checksum"] = SaveCodec.checksum(doc["state"])
	var m1_text := JSON.stringify(doc, "\t", true)
	check(SaveCodec.decode(m1_text, rules).ok, "fixture: the M1 file loads")
	var f := FileAccess.open(store.slot_path(1), FileAccess.WRITE)
	f.store_string(m1_text)
	f.close()
	var first := FileAccess.get_file_as_bytes(store.slot_path(1))
	check(store.save_slot(1, state, sim).ok, "saved by this build")
	check_eq(int(JSON.parse_string(FileAccess.get_file_as_string(store.slot_path(1)))["schema_version"]), 14, "now format 14")
	var copies := store.pre_upgrade_copies(1, SaveStore.PRE14_TAG)
	check_eq(copies.size(), 1, "one pre-14 copy")
	if copies.size() == 1:
		check_eq(FileAccess.get_file_as_bytes(copies[0]), first, "byte-identical to the M1 save")
	check(store.save_slot(1, state, sim).ok, "saved again")
	check_eq(store.pre_upgrade_copies(1, SaveStore.PRE14_TAG).size(), 1, "still one copy: only the first upgrade keeps one")
	TestCase.remove_tree(dir)


## Found by the RL1 save test once circuits set more cooldowns (a latent M1 defect): a cooldown
## that has run out is only trimmed at his next decision, so after he went home an evening save
## held one that the loader (rightly) refuses, and SaveStore's read-back check then refused the
## save. Expired cooldowns are never written.
func test_an_expired_cooldown_never_stops_a_save_from_loading() -> void:
	var sim := _modest()
	_record(sim)
	while state.clock.seconds < 11 * 3600:
		sim.tick()
	sim.founder_day.cooldowns[Vector3i(FounderDay.Cool.FAILED, 999, -1)] = sim.now() + 1
	sim.founder_day.cooldowns[Vector3i(FounderDay.Cool.QUEUE, 1, 2)] = sim.now() + 7200
	var decided := [false]
	sim.founder_decided.connect(func(_t: int, _r: int, _re: int, _d: Array) -> void: decided[0] = true)
	sim.tick()
	sim.tick() # it runs out, and he makes no decision that would trim it
	check(not decided[0], "fixture: no decision in between")
	var r := SaveCodec.decode(SaveCodec.encode(state, 0, sim), rules)
	check(r.ok, "the save loads: %s" % r.error)
	if r.ok:
		check(not r.sim.founder_day.cooldowns.has(Vector3i(FounderDay.Cool.FAILED, 999, -1)), "the expired cooldown was not written")
		check(r.sim.founder_day.cooldowns.has(Vector3i(FounderDay.Cool.QUEUE, 1, 2)), "a running one was")


## Owner decision (Shano via James, 8211901247, M1-T option 1): the desk target of 30-45% is judged
## on the time-weighted share over the days measured (at least three), as the M1-T text measures
## it; every day must still be at least 25% at the desk (and at most 45%). These cases show the
## judgement still fails real violations, using fixed minute counts.
func test_the_desk_share_rule_still_fails_real_violations() -> void:
	# Measured after the L1 lunch spread: 28.1%, 33.3%, 33.3% (31.5% over three days): passes.
	check(desk_share_problems([135, 162, 159], [481, 487, 478]).is_empty(), "the measured days pass")
	# Over three days below 30% fails, even with every day above 25%.
	check(not desk_share_problems([130, 140, 135], [481, 487, 478]).is_empty(), "28.0% over three days fails")
	# Over three days above 45% fails.
	check(not desk_share_problems([220, 225, 215], [481, 487, 478]).is_empty(), "45.6% over three days fails")
	# One day under 25% fails although the three-day share is in range.
	var low := desk_share_problems([115, 190, 185], [481, 487, 478])
	check(low.size() == 1 and String(low[0]).contains("day 1"), "a day at 23.9%% fails: %s" % [low])
	# One day over 45% fails although the three-day share is in range.
	check(not desk_share_problems([230, 120, 130], [481, 487, 478]).is_empty(), "a day at 47.8% fails")
	# Fewer than three days cannot be judged.
	check(not desk_share_problems([160, 160], [480, 480]).is_empty(), "two days are not enough")
	# A day with nobody on site is not divided by zero: it is a failure, not a pass.
	check(not desk_share_problems([150, 0, 150], [480, 0, 480]).is_empty(), "an empty day fails")

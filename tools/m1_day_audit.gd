## M1 follow-up (James 8176057676): where the founder's working day actually goes. Runs a synthetic
## tower for several days and samples Shano every game second, splitting his time into desk,
## rounds (inspection), investigation, café, travel (walking, waiting, riding, stairs) and idle
## (in a room with no outing). Counts the distinct rooms and floors he really reached (an arrival,
## not passing by), his returns to the desk, and logs every decision.
## Test tooling only (tools/ is not exported); synthetic towers, never anyone's save. Deterministic.
##
##   godot --headless --path . --script res://tools/m1_day_audit.gd -- --top=5 --days=3 --out=DIR
##       --top=N    the b3-rush tower (tools/b3_rush.gd) with floors G..N: 5 is the modest tower
##                  (offices on 1-4), 20 the ~660-person stress tower
##       --shafts=16,40
## Writes DIR/m1-audit-top<N>.json and prints a summary per day.
## Created By Shane BlackbuRn
extends SceneTree

const Rush := preload("res://tools/b3_rush.gd")
const TASKS := ["desk", "round", "investigate", "cafe"]


func _arg(name: String, def: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.get_slice("=", 1)
	return def


func _init() -> void:
	var top := _arg("top", "5").to_int()
	var days := _arg("days", "3").to_int()
	var out_dir := _arg("out", "user://m1-audit")
	var shafts: Array[int] = []
	for s: String in _arg("shafts", "16,40").split(","):
		shafts.append(s.to_int())
	var rules := GameRules.load_default()
	var state := Rush.build(rules, shafts, top)
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var log: Array = []
	var ref: WeakRef = weakref(sim)
	sim.founder_decided.connect(func(task: int, room_id: int, reason: int, detail: Array) -> void:
		var s: TowerSim = ref.get_ref()
		var r := s.state.get_room(room_id)
		log.append({"t": s.now(), "task": TASKS[task], "room": room_id, "type": r.type_id if r != null else "",
				"floor": r.floor_index if r != null else -99, "reason": Outing.Reason.keys()[reason], "detail": detail.duplicate()}))
	var report := {"top": top, "shafts": shafts, "people": sim.people.size(), "rooms": state.rooms().size(), "days": []}
	var round_rooms := 0
	var round_floors := {}
	for r: RoomInstance in state.rooms():
		if FounderDay.is_round_room(rules.get_type(r.type_id)):
			round_rooms += 1
			round_floors[r.floor_index] = true
	report["round_rooms_in_tower"] = round_rooms
	report["round_floors_in_tower"] = round_floors.size()
	var t0 := Time.get_ticks_usec()
	var ticks := 0
	var founders_max := 0
	for d in range(1, days + 1):
		var secs := {"desk": 0, "round": 0, "investigate": 0, "cafe": 0, "travel": 0, "idle": 0}
		var on_site := 0
		var reached := {}
		var reached_floors := {}
		var desk_returns := 0
		var first_in := -1
		var last_out := -1
		var start_log := log.size()
		var end := d * SimClock.SECONDS_PER_DAY
		while state.clock.seconds < end:
			sim.tick()
			ticks += 1
			var n := 0
			for p: Person in sim.people.values():
				if p.kind == Person.Kind.FOUNDER:
					n += 1
			founders_max = maxi(founders_max, n)
			var f := sim.founder()
			if f == null or f.state == Person.State.AWAY:
				continue
			on_site += 1
			if first_in < 0:
				first_in = state.clock.seconds
			last_out = state.clock.seconds
			var o: Outing = sim.founder_outing()
			if f.state == Person.State.IN_ROOM:
				if o == null or f.room_id != o.room_id:
					secs["idle"] += 1
					continue
				secs[TASKS[o.task]] += 1
				if o.task == Outing.Task.ROUND or o.task == Outing.Task.INVESTIGATE:
					reached[o.room_id] = true # arrived and inside: not merely passing by
					var rr := state.get_room(o.room_id)
					if rr != null:
						reached_floors[rr.floor_index] = true
			else:
				secs["travel"] += 1
		var field_rooms := {}
		var by_reason := {}
		for i in range(start_log, log.size()):
			var e: Dictionary = log[i]
			by_reason[e.reason] = int(by_reason.get(e.reason, 0)) + 1
			if e.task == "desk":
				desk_returns += 1
			if e.task == "round" or e.task == "investigate":
				field_rooms[e.room] = true
		var mins := {}
		var pct := {}
		for k: String in secs:
			mins[k] = snappedf(secs[k] / 60.0, 0.1)
			pct[k] = snappedf(100.0 * secs[k] / maxf(on_site, 1), 0.1)
		var day_rep := {"day": d, "on_site_min": snappedf(on_site / 60.0, 0.1),
				"arrive": _hm(first_in), "leave": _hm(last_out), "minutes": mins, "percent": pct,
				"decisions": log.size() - start_log, "by_reason": by_reason,
				"field_rooms_chosen": field_rooms.size(), "field_rooms_reached": reached.size(), "field_floors_reached": reached_floors.size(),
				"desk_stints": desk_returns, "verify": sim.verify()}
		report["days"].append(day_rep)
		print("top=%d day %d: on site %s-%s %.0f min | desk %.1f%% round %.1f%% investigate %.1f%% cafe %.1f%% travel %.1f%% idle %.1f%% | field rooms %d (reached %d), floors %d of %d | desk stints %d | verify %s" % [
				top, d, day_rep.arrive, day_rep.leave, on_site / 60.0, pct.desk, pct.round, pct.investigate, pct.cafe,
				pct.travel, pct.idle, field_rooms.size(), reached.size(), reached_floors.size(), round_floors.size(), desk_returns,
				"OK" if day_rep.verify.is_empty() else str(day_rep.verify)])
	report["us_per_tick"] = snappedf(float(Time.get_ticks_usec() - t0) / maxf(ticks, 1), 0.1)
	report["max_founders_seen"] = founders_max
	report["log"] = log
	DirAccess.make_dir_recursive_absolute(out_dir)
	var fa := FileAccess.open(out_dir.path_join("m1-audit-top%d.json" % top), FileAccess.WRITE)
	fa.store_string(JSON.stringify(report, "  "))
	fa.close()
	print("top=%d: %d people, %d round rooms on %d floors, %.1f us/tick, max founders at once %d" % [
			top, report.people, round_rooms, round_floors.size(), report.us_per_tick, founders_max])
	quit(0)


func _hm(t: int) -> String:
	if t < 0:
		return "--:--"
	var s := t % SimClock.SECONDS_PER_DAY
	return "%02d:%02d" % [s / 3600, (s % 3600) / 60]

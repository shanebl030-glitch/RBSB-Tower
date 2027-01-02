## B3.1 "b3-rush" benchmark (docs/B3-TRANSPORT-PROPOSAL.md): a synthetic ~660-person tower, run
## for one simulated day, measuring the lift waits the player sees (TransportStats) and cross-checked
## against the independent U4c harness. Test tooling only (tools/ is not exported); never uses
## anyone's save. Deterministic (the simulation has no seed): the same arguments give the same
## figures on every run, so B3.2 and B3.3 can be compared with this baseline exactly.
##
##   godot --headless --path . --script res://tools/b3_rush.gd -- --shafts=16,40 --out=DIR \
##       [--dispatch=load-aware|classic]   (classic: the fixed 60 s estimate, as before B3.2)
##       [--top=20]      (B3.3: the top floor; 29 gives the ~1,000-person tower)
##       [--zoned=yes]   (B3.3: split the shafts into a low and a high zone, see zone())
##       [--split=N]     (with --zoned: the low zone's top floor; default the shaft's middle floor)
##
## The tower: 64 bays, lobby row on G, offices on floors 1–14, flats on 15–20, cafés filling the
## gaps so every floor is one walkable run; one lift shaft G–20 at each bay in --shafts (default
## 16 and 40). Everyone is staged in at 07:00 on day 1 and day 1 is measured to midnight.
## Writes DIR/b3-rush-<shafts>.json and prints a one-line summary.
## Created By Shane BlackbuRn
extends SceneTree

const Measure := preload("res://tools/transport_measure.gd")

const TOP_FLOOR := 20
const OFFICE_TOP := 14
const DEFAULT_SHAFTS: Array[int] = [16, 40]


## The b3-rush tower with a shaft at each bay in `shafts`. `top` (B3.3): the top floor; offices
## fill the lower 70% of the floors (14 of 20 by default) and flats the rest.
static func build(rules: GameRules, shafts: Array[int], top: int = TOP_FLOOR) -> TowerState:
	rules.starting_balance = GameRules.MAX_MONEY / 10
	var state := TowerState.new(rules)
	var next := [1]
	var office_top := OFFICE_TOP if top == TOP_FLOOR else roundi(top * 0.7)
	for sx: int in shafts:
		_place(state, next, "lift", sx, 0, top + 1)
	_row(state, next, "lobby", 0)
	for f in range(1, top + 1):
		_row(state, next, "office" if f <= office_top else "apartment", f)
		_row(state, next, "cafe", f) # fill the gaps so every floor is walkable end to end
	state.restore_counters(rules.starting_balance, 0, 0, next[0])
	return state


static func _place(state: TowerState, next: Array, t: String, x: int, f: int, h: int = 1) -> bool:
	var r := RoomInstance.new(next[0], t, x, f, state.rules.get_type(t).width_bays, h)
	if state.restore_room(r).is_ok():
		next[0] += 1
		return true
	return false


## B3.3: the first half of the shafts (left to right) serve the low zone (G to the middle floor)
## and the rest the high zone (G, then the floors above the middle); each still stops at its own
## top floor, as every shaft must. Applied through the same rules as the player's toggles.
## `split` is the low zone's top floor (-1: the shaft's middle floor). The first half of the shafts
## serve G..split and the top; the rest serve G, the bottom and split+1..top.
static func zone(state: TowerState, split: int = -1) -> void:
	var shafts: Array[RoomInstance] = []
	for r: RoomInstance in state.rooms():
		if state.rules.get_type(r.type_id).is_lift():
			shafts.append(r)
	shafts.sort_custom(func(a: RoomInstance, b: RoomInstance) -> bool: return a.bay < b.bay)
	var half := shafts.size() / 2
	for i in shafts.size():
		var r := shafts[i]
		var mid := (r.floor_index + r.top_floor()) / 2 if split < 0 else split
		var skip := range(mid + 1, r.top_floor()) if i < half else range(1, mid + 1)
		for f: int in skip:
			var res := state.set_floor_service(r.id, f, false)
			assert(res.is_ok(), res.message)


## Fills floor `f` left to right with rooms of type `t` wherever one fits.
static func _row(state: TowerState, next: Array, t: String, f: int) -> void:
	var x := 0
	var w: int = state.rules.get_type(t).width_bays
	while x + w <= state.rules.plot_width:
		x += w if _place(state, next, t, x, f) else 1


## Runs `ticks` from 07:00 on day 1 and returns the report (also used by the tests).
## `load_aware` (B3.2): false runs the classic fixed-estimate dispatch, for before/after.
static func measure(shafts: Array[int], ticks: int, load_aware: bool = true, top: int = TOP_FLOOR,
		zoned: bool = false, split: int = -1) -> Dictionary:
	var rules := GameRules.load_default()
	var state := build(rules, shafts, top)
	if zoned:
		zone(state, split)
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.load_aware_lifts = load_aware
	sim.stage_full_occupancy()
	var stats := TransportStats.new(sim)
	var first_day := sim.day()
	var m = Measure.new(sim, sim.now())
	var extra := Extra.new(sim)
	var t0 := Time.get_ticks_usec()
	m.run(ticks)
	var usec := Time.get_ticks_usec() - t0
	var s := stats.summary() if stats.day == first_day else stats.yesterday() # the run may end at midnight
	var hours := {}
	for h: int in (s["by_hour"] as Dictionary):
		hours["%02d" % h] = s["by_hour"][h]
	var peaks := {}
	for lid: int in (s["peaks"] as Dictionary):
		var r := state.get_room(lid)
		var p: Vector2i = s["peaks"][lid]
		peaks["bays %d-%d" % [r.bay, r.end_bay() - 1]] = {"queue": p.x, "at": RoomStatus.when_label(sim, p.y)}
	var h: Dictionary = m.report()
	return {
		"fixture": "b3-rush", "dispatch": "load-aware" if load_aware else "classic", "shafts": shafts,
		"top_floor": top, "zoned": zoned, "split": split, "skipped": _skips(state),
		"landing_switches": sim.lift_switches, "people": sim.people.size(), "ticks": ticks,
		"integrity_problems": state.verify_integrity(), "sim_problems": sim.verify(),
		"boardings": s["n"], "wait_s": {"mean": s["mean"], "p50": s["p50"], "p95": s["p95"], "max": s["max"]},
		"share_over_2_min": snappedf(float(s["long_share"]), 0.001), "busiest_hour": s["busiest_hour"],
		"by_hour": hours, "peak_queue_per_shaft": peaks,
		"harness": {"boardings": h["boardings"], "completed": h["completed"], "abandoned": h["abandoned"],
			"replans": h["replans"], "pending_end": h["pending_end"], "full_car_passbys": h["full_car_passbys"]},
		"estimate": extra.estimate_report(), "lunch": extra.lunch_report(), "starvation": extra.starvation_report(),
		"save_sha256": SaveCodec.encode(state, 1, sim).sha256_text(),
		"tick_usec_mean": snappedf(float(usec) / maxi(ticks, 1), 0.1),
	}


## B3.4 measurements (approved 8209922145), taken from the simulation's own signals; read-only.
## - estimate: for each lift queue join, LiftEstimate at that moment (with the people then ahead)
##   against the wait actually spent until boarding.
## - lunch: L1 outcomes (set off, café, desk lunches by reason).
## - starvation: the longest single wait, waits over an hour, people waiting at 16:00 and at the end.
class Extra:
	var sim: TowerSim
	var joined: Dictionary = {} # pid -> [join tick, estimate]
	var pairs: Array = [] # [estimate, actual]
	var lunch: Dictionary = {}
	var desk_why: Dictionary = {}
	var set_off: Dictionary = {}
	var gave_up := 0
	var waiting_at_16 := -1
	var longest := 0

	func _init(p_sim: TowerSim) -> void:
		sim = p_sim
		sim.ticked.connect(_on_tick)
		sim.transferred.connect(_on_transfer)
		sim.lunch_logged.connect(_on_lunch)

	func _on_tick(tick: int) -> void:
		for car: LiftCar in sim.cars.values():
			for f: int in car.waiting:
				var q: Array = car.waiting[f]
				for i in q.size():
					var pid: int = q[i]
					var p: Person = sim.people.get(pid)
					if p == null:
						continue
					var j: Array = joined.get(pid, [])
					if j.is_empty() or int(j[2]) != p.wait_since:
						var ahead := 0
						for k in i:
							var o: Person = sim.people.get(q[k])
							if o != null and o.lift_direction() == p.lift_direction():
								ahead += 1
						var bd := LiftEstimate.breakdown(car, sim.people, f, p.lift_direction(), ahead, tick)
						joined[pid] = [tick, int(bd["wait"]), p.wait_since, f, p.lift_direction(), ahead, int(bd.get("upstream", -1)), car.lift_id, 0]
		# Full cars passing a floor where someone is waiting to go their way (counted per waiter).
		for car: LiftCar in sim.cars.values():
			if car.dir == 0 or car.passengers.size() < car.capacity or car.at_floor() == false:
				continue
			var fl := car.floor_index()
			for pid: int in car.waiting.get(fl, []):
				var p: Person = sim.people.get(pid)
				if p != null and p.lift_direction() == car.dir and joined.has(pid) and car.door == LiftCar.Door.CLOSED:
					joined[pid][8] = int(joined[pid][8]) + 1
		if (tick - sim.day_start(sim.day())) == 16 * 3600:
			waiting_at_16 = 0
			for p: Person in sim.people.values():
				if p.state == Person.State.WAITING:
					waiting_at_16 += 1

	func _on_transfer(pid: int, _car: int, _floor: int, boarded: bool, tick: int) -> void:
		if not boarded or not joined.has(pid):
			return
		var j: Array = joined[pid]
		joined.erase(pid)
		var actual := tick - int(j[0])
		longest = maxi(longest, actual)
		pairs.append([int(j[1]), actual, int(j[3]), int(j[4]), int(j[5]), int(j[6]), int(j[0]) - sim.day_start(sim.day()), int(j[8])])

	func _on_lunch(pid: int, ev: int, _room: int, why: int) -> void:
		var k: String = Lunch.Event.keys()[ev]
		if ev == Lunch.Event.SET_OFF:
			set_off[pid] = true
		elif ev == Lunch.Event.DESK_START and set_off.has(pid):
			gave_up += 1
		lunch[k] = int(lunch.get(k, 0)) + 1
		if ev == Lunch.Event.DESK_START:
			var w: String = Lunch.Why.keys()[why]
			desk_why[w] = int(desk_why.get(w, 0)) + 1

	func estimate_report() -> Dictionary:
		if pairs.is_empty():
			return {"n": 0}
		var errs: Array[float] = []
		var under2 := 0
		var over2 := 0
		var signed := 0.0
		for pr: Array in pairs:
			var e := float(pr[0])
			var a := float(pr[1])
			errs.append(absf(a - e))
			signed += a - e
			if a > 2.0 * maxf(e, 30.0):
				under2 += 1
			if e > 2.0 * maxf(a, 30.0):
				over2 += 1
		errs.sort()
		var big := pairs.filter(func(pr: Array) -> bool: return int(pr[1]) >= 600)
		var big_ratio: Array[float] = []
		for pr: Array in big:
			big_ratio.append(float(pr[0]) / float(pr[1]))
		big_ratio.sort()
		return {"n": pairs.size(), "abs_error_p50_s": int(errs[errs.size() / 2]), "abs_error_p95_s": int(errs[errs.size() * 95 / 100]),
			"mean_actual_minus_estimate_s": int(signed / pairs.size()),
			"share_actual_over_twice_estimate": snappedf(float(under2) / pairs.size(), 0.001),
			"share_estimate_over_twice_actual": snappedf(float(over2) / pairs.size(), 0.001),
			"waits_10min_plus": big.size(),
			"estimate_to_actual_p50_for_waits_10min_plus": snappedf(big_ratio[big_ratio.size() / 2], 0.01) if not big_ratio.is_empty() else 0.0,
			"detail_columns": ["estimate", "actual", "floor", "dir", "ahead", "upstream", "joined_sod", "full_passbys"],
			"detail": pairs if OS.get_environment("B3_RUSH_DETAIL") == "1" else []}

	func lunch_report() -> Dictionary:
		return {"events": lunch, "desk_lunches_by_reason": desk_why, "set_off_then_desk": gave_up}

	func starvation_report() -> Dictionary:
		var still := 0
		var oldest := 0
		for p: Person in sim.people.values():
			if p.state == Person.State.WAITING:
				still += 1
				oldest = maxi(oldest, sim.now() - p.wait_since)
		var over_hour := pairs.filter(func(pr: Array) -> bool: return int(pr[1]) >= 3600).size()
		return {"longest_boarded_wait_s": longest, "waits_1h_plus": over_hour, "waiting_at_16": waiting_at_16,
			"waiting_at_end": still, "oldest_wait_at_end_s": oldest}


static func _skips(state: TowerState) -> Dictionary:
	var out := {}
	for r: RoomInstance in state.rooms():
		if not r.skip.is_empty():
			out["bays %d-%d" % [r.bay, r.end_bay() - 1]] = Array(r.skip)
	return out


func _init() -> void:
	var args := {"shafts": "", "out": "test-output/b3-rush", "dispatch": "load-aware", "top": str(TOP_FLOOR), "zoned": "no", "split": "-1"}
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			args[a.substr(2, a.find("=") - 2)] = a.substr(a.find("=") + 1)
	var shafts: Array[int] = DEFAULT_SHAFTS.duplicate()
	if String(args["shafts"]) != "":
		shafts.clear()
		for v: String in String(args["shafts"]).split(","):
			shafts.append(v.to_int())
	var top := String(args["top"]).to_int()
	var zoned := String(args["zoned"]) == "yes"
	var split := String(args["split"]).to_int()
	var rep := measure(shafts, SimClock.SECONDS_PER_DAY - 7 * 3600, String(args["dispatch"]) != "classic", top, zoned, split)
	DirAccess.make_dir_recursive_absolute(args["out"])
	var tag := "" if top == TOP_FLOOR and not zoned else "-top%d%s" % [top, ("-zoned" + ("-split%d" % split if split >= 0 else "")) if zoned else ""]
	var path := String(args["out"]).path_join("b3-rush-%s-%s%s.json" % [",".join(PackedStringArray(shafts.map(str))), rep["dispatch"], tag])
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(rep, "\t"))
	f.close()
	print("b3-rush %s %s top %d%s: %d switches, %d people, %d boardings, p50 %ds, p95 %ds, max %ds, %.1f%% over 2 min, %.1f us/tick -> %s" % [
		shafts, rep["dispatch"], top, " zoned" if zoned else "", rep["landing_switches"], rep["people"], rep["boardings"], rep["wait_s"]["p50"], rep["wait_s"]["p95"], rep["wait_s"]["max"],
		100.0 * float(rep["share_over_2_min"]), rep["tick_usec_mean"], path])
	quit(0 if (rep["integrity_problems"] as Array).is_empty() and (rep["sim_problems"] as Array).is_empty() else 1)

## B3.1 "b3-rush" benchmark (docs/B3-TRANSPORT-PROPOSAL.md): a synthetic ~660-person tower, run
## for one simulated day, measuring the lift waits the player sees (TransportStats) and cross-checked
## against the independent U4c harness. Test tooling only (tools/ is not exported); never uses
## anyone's save. Deterministic (the simulation has no seed): the same arguments give the same
## figures on every run, so B3.2 and B3.3 can be compared with this baseline exactly.
##
##   godot --headless --path . --script res://tools/b3_rush.gd -- --shafts=16,40 --out=DIR \
##       [--dispatch=load-aware|classic]   (classic: the fixed 60 s estimate, as before B3.2)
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


## The b3-rush tower with a shaft at each bay in `shafts`.
static func build(rules: GameRules, shafts: Array[int]) -> TowerState:
	rules.starting_balance = GameRules.MAX_MONEY / 10
	var state := TowerState.new(rules)
	var next := [1]
	for sx: int in shafts:
		_place(state, next, "lift", sx, 0, TOP_FLOOR + 1)
	_row(state, next, "lobby", 0)
	for f in range(1, TOP_FLOOR + 1):
		_row(state, next, "office" if f <= OFFICE_TOP else "apartment", f)
		_row(state, next, "cafe", f) # fill the gaps so every floor is walkable end to end
	state.restore_counters(rules.starting_balance, 0, 0, next[0])
	return state


static func _place(state: TowerState, next: Array, t: String, x: int, f: int, h: int = 1) -> bool:
	var r := RoomInstance.new(next[0], t, x, f, state.rules.get_type(t).width_bays, h)
	if state.restore_room(r).is_ok():
		next[0] += 1
		return true
	return false


## Fills floor `f` left to right with rooms of type `t` wherever one fits.
static func _row(state: TowerState, next: Array, t: String, f: int) -> void:
	var x := 0
	var w: int = state.rules.get_type(t).width_bays
	while x + w <= state.rules.plot_width:
		x += w if _place(state, next, t, x, f) else 1


## Runs `ticks` from 07:00 on day 1 and returns the report (also used by the tests).
## `load_aware` (B3.2): false runs the classic fixed-estimate dispatch, for before/after.
static func measure(shafts: Array[int], ticks: int, load_aware: bool = true) -> Dictionary:
	var rules := GameRules.load_default()
	var state := build(rules, shafts)
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.load_aware_lifts = load_aware
	sim.stage_full_occupancy()
	var stats := TransportStats.new(sim)
	var first_day := sim.day()
	var m = Measure.new(sim, sim.now())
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
		"landing_switches": sim.lift_switches, "people": sim.people.size(), "ticks": ticks,
		"integrity_problems": state.verify_integrity(), "sim_problems": sim.verify(),
		"boardings": s["n"], "wait_s": {"mean": s["mean"], "p50": s["p50"], "p95": s["p95"], "max": s["max"]},
		"share_over_2_min": snappedf(float(s["long_share"]), 0.001), "busiest_hour": s["busiest_hour"],
		"by_hour": hours, "peak_queue_per_shaft": peaks,
		"harness": {"boardings": h["boardings"], "completed": h["completed"], "abandoned": h["abandoned"],
			"replans": h["replans"], "pending_end": h["pending_end"], "full_car_passbys": h["full_car_passbys"]},
		"save_sha256": SaveCodec.encode(state, 1, sim).sha256_text(),
		"tick_usec_mean": snappedf(float(usec) / maxi(ticks, 1), 0.1),
	}


func _init() -> void:
	var args := {"shafts": "", "out": "test-output/b3-rush", "dispatch": "load-aware"}
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			args[a.substr(2, a.find("=") - 2)] = a.substr(a.find("=") + 1)
	var shafts: Array[int] = DEFAULT_SHAFTS.duplicate()
	if String(args["shafts"]) != "":
		shafts.clear()
		for v: String in String(args["shafts"]).split(","):
			shafts.append(v.to_int())
	var rep := measure(shafts, SimClock.SECONDS_PER_DAY - 7 * 3600, String(args["dispatch"]) != "classic")
	DirAccess.make_dir_recursive_absolute(args["out"])
	var path := String(args["out"]).path_join("b3-rush-%s-%s.json" % [",".join(PackedStringArray(shafts.map(str))), rep["dispatch"]])
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(rep, "\t"))
	f.close()
	print("b3-rush %s %s: %d switches, %d people, %d boardings, p50 %ds, p95 %ds, max %ds, %.1f%% over 2 min, %.1f us/tick -> %s" % [
		shafts, rep["dispatch"], rep["landing_switches"], rep["people"], rep["boardings"], rep["wait_s"]["p50"], rep["wait_s"]["p95"], rep["wait_s"]["max"],
		100.0 * float(rep["share_over_2_min"]), rep["tick_usec_mean"], path])
	quit(0 if (rep["integrity_problems"] as Array).is_empty() and (rep["sim_problems"] as Array).is_empty() else 1)

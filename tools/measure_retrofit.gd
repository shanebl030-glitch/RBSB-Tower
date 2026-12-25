## U4c before/after measurement on fixed workloads (docs/RETROFIT-PROPOSAL.md §9 Acceptance, §10).
## Test tooling only (not exported). Synthetic fixtures; never anyone's save.
##
##   godot --headless --path . --script res://tools/measure_retrofit.gd -- \
##       --variant=dense|dense-stairs --plan=none|2|4 --when=start|live --days=4 --out=DIR
##
## Protocol: the fixture is staged fully occupied at the start of day 1 (07:00); day 1 is the
## warm-up and is discarded; days 2..N are measured with tools/transport_measure.gd. With a plan,
## the interior shafts are built through the real construction path (ConstructionHistory, costs
## paid): before the first tick ("start") or live at 08:15 on day 1, in the morning rush ("live").
## Demand is identical in every run (the simulation is hash-deterministic; there is no seed).
## Also checked after every built shaft and at the end of each day: every original room still
## exists unchanged, no tenancy changed, the ledger balances and verify_integrity() is clean.
## Writes DIR/<variant>-<plan>-<when>.json and prints a one-line summary.
## Created By Shane BlackbuRn
extends SceneTree

const Measure := preload("res://tools/transport_measure.gd")
const Fixtures := preload("res://tools/transport_fixtures.gd")


func _init() -> void:
	var args := {"variant": "dense", "plan": "none", "when": "start", "days": "4", "out": "test-output/measure"}
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			args[a.substr(2, a.find("=") - 2)] = a.substr(a.find("=") + 1)
	var rules := GameRules.load_default()
	var state: TowerState = Fixtures.build(rules, args["variant"])
	var plan: Array[Vector3i] = []
	match String(args["plan"]):
		"2": plan = Fixtures.RETROFIT_2
		"4": plan = Fixtures.RETROFIT_4
	var history := ConstructionHistory.new()
	var failures: PackedStringArray = []
	var original := {}
	for r: RoomInstance in state.rooms():
		original[r.id] = [r.type_id, r.bay, r.floor_index, r.width, r.height]
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	var tenancy_before := _tenancy(sim)
	var build_plan := func(label: String) -> void:
		for spec: Vector3i in plan:
			var bal := state.balance
			var cost := rules.get_type("lift").cost + rules.get_type("lift").cost_per_floor * spec.z
			var res := history.build(state, "lift", spec.x, spec.y, spec.z)
			if not res.is_ok():
				failures.append("%s shaft at bay %d refused: %s" % [label, spec.x, res.message])
			elif bal - state.balance != cost:
				failures.append("shaft at bay %d cost %d, expected %d" % [spec.x, bal - state.balance, cost])
			_check(state, sim, original, tenancy_before, failures, "after the shaft at bay %d" % spec.x)
	if args["when"] == "start":
		build_plan.call("start")
	var warmup_end := sim.day_start(2)
	var m = Measure.new(sim, warmup_end)
	var t0 := Time.get_ticks_usec()
	if args["when"] == "live" and not plan.is_empty():
		m.run(sim.day_start(1) + 8 * 3600 + 900 - sim.now())
		build_plan.call("live")
	var days := int(args["days"])
	var daily: Array = []
	while sim.now() < sim.day_start(days + 1):
		var next_day := mini(sim.day_start(sim.day() + 1), sim.day_start(days + 1))
		m.run(next_day - sim.now())
		var h: Dictionary = sim.book.history[-1] if not sim.book.history.is_empty() else {}
		daily.append({"day": h.get("day", -1), "income": h.get("income_booked", 0), "expenses": h.get("expenses_booked", 0),
			"staff": h.get("staff", 0), "residents": h.get("residents", 0), "visitors": h.get("visitors", 0),
			"trips": h.get("trips", 0), "avg_wait": h.get("avg_wait", 0), "max_wait": h.get("max_wait", 0),
			"replans": h.get("replans", 0), "abandoned": h.get("abandoned", 0)})
		_check(state, sim, original, tenancy_before, failures, "end of day %d" % h.get("day", -1))
	var sim_ms := (Time.get_ticks_usec() - t0) / 1000
	var rep: Dictionary = m.report()
	var out := {"args": args, "engine": Engine.get_version_info()["string"], "population": sim.population(),
		"shafts": state.count_by_type().get("lift", 0), "sim_ms": sim_ms, "daily": daily, "measure": rep,
		"failures": Array(failures), "final_state_sha256": SaveCodec.encode(state, 1, sim).sha256_text()}
	DirAccess.make_dir_recursive_absolute(args["out"])
	var name := "%s-%s-%s" % [args["variant"], args["plan"], args["when"]]
	var f := FileAccess.open(String(args["out"]).path_join(name + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	var w: Dictionary = rep["wait"]
	var a: Dictionary = rep["waiting_age"]
	print("%s shafts=%d pop=%d | boardings %d wait p50 %d p90 %d p99 %d max %d s | still-waiting age p50 %d p90 %d max %d s | completed %d pending %d abandoned %d replans %d | full-car pass-bys %d | income/day %s | %d ms | failures %d" % [
		name, out["shafts"], out["population"], rep["boardings"], w["p50"], w["p90"], w["p99"], w["max"],
		a["p50"], a["p90"], a["max"], rep["completed"], rep["pending_end"], rep["abandoned"], rep["replans"],
		rep["full_car_passbys"], daily.map(func(d: Dictionary) -> int: return int(d["income"])), sim_ms, failures.size()])
	for x: String in failures:
		print("  FAIL ", x)
	quit(0 if failures.is_empty() else 1)


func _tenancy(sim: TowerSim) -> Dictionary:
	var t := {}
	for rid: int in sim.tenancy:
		t[rid] = sim.is_let(rid)
	return t


func _check(state: TowerState, sim: TowerSim, original: Dictionary, tenancy_before: Dictionary, failures: PackedStringArray, when: String) -> void:
	for rid: int in original:
		var r := state.get_room(rid)
		if r == null or [r.type_id, r.bay, r.floor_index, r.width, r.height] != original[rid]:
			failures.append("%s: room %d lost or changed" % [when, rid])
	var now := _tenancy(sim)
	for rid: int in tenancy_before:
		if tenancy_before[rid] and not bool(now.get(rid, false)):
			failures.append("%s: room %d lost its tenants" % [when, rid])
	if not state.ledger_balanced():
		failures.append("%s: ledger does not balance" % when)
	var bad := state.verify_integrity()
	if not bad.is_empty():
		failures.append("%s: integrity %s" % [when, bad])

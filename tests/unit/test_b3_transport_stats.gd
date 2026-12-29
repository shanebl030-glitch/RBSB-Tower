## B3.1 (docs/B3-TRANSPORT-PROPOSAL.md): the player-facing transport statistics. They only observe
## the simulation (its `transferred` and `ticked` signals), are never saved, and must agree with
## the independent U4c measurement harness and with the game's own wait count.
## Created By Shane BlackbuRn
extends TestCase

const Measure := preload("res://tools/transport_measure.gd")

var rules: GameRules


func before_each() -> void:
	rules = shipped_rules()


## A small busy tower (as test_u4_measure): lobbies G 0–23, one lift G–9 at bays 9–11, 27 offices
## on floors 1–9 (162 staff), everyone staged in, the clock at `hour`:30 on day 1.
func _tower(hour: int = 16, cafe := false) -> TowerSim:
	var state := TowerState.new(rules)
	state.restore_counters(GameRules.MAX_MONEY / 10, 0, 0, 1)
	for b in [0, 6, 12, 18]:
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("lift", 9, 0, 10).is_ok(), "lift G-9 at bays 9-11")
	for f in range(1, 10):
		for b in [0, 8, 16]:
			if cafe and f == 9 and b == 16:
				continue
			check(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	if cafe: # the founder visits cafés (F1): one on floor 9 in place of an office, so he rides the lift
		var r := state.build("cafe", 16, 9)
		check(r.is_ok(), "café on floor 9: %s" % r.message)
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	sim.run(sim.day_start(1) + hour * 3600 + 1800 - sim.now())
	return sim


func test_waits_are_exactly_those_of_the_independent_harness_and_the_games_own_count() -> void:
	var sim := _tower()
	var counted_before := sim.waits_counted
	var stats := TransportStats.new(sim)
	var m = Measure.new(sim, sim.now())
	m.run(3 * 3600)
	var mine: PackedInt32Array = stats.today_waits()
	var theirs: PackedInt32Array = m._waits.duplicate()
	mine.sort()
	theirs.sort()
	check(mine.size() > 20, "the evening rush boards people: %d" % mine.size())
	check_eq(mine, theirs, "the same waits, boarding for boarding, as the U4c harness")
	check_eq(mine.size(), sim.waits_counted - counted_before, "one wait per boarding the game counts")
	var s := stats.summary()
	check(int(s["p50"]) <= int(s["p95"]) and int(s["p95"]) <= int(s["max"]), "ordered: %s" % [s])
	check_eq(int(s["max"]), mine[mine.size() - 1], "the longest wait")


func test_observing_never_changes_the_simulation() -> void:
	var a := _tower()
	var b := _tower()
	var stats := TransportStats.new(a)
	a.run(3 * 3600)
	b.run(3 * 3600)
	check(stats.summary()["n"] > 0, "something was observed")
	check_eq(SaveCodec.encode(a.state, 1, a).sha256_text(), SaveCodec.encode(b.state, 1, b).sha256_text(),
			"identical save with and without the statistics attached")


func test_hourly_breakdown_adds_up_and_names_the_busiest_hour() -> void:
	var sim := _tower()
	var stats := TransportStats.new(sim)
	sim.run(3 * 3600)
	var s := stats.summary()
	var hours: Dictionary = s["by_hour"]
	var n := 0
	var worst := -1
	var worst_p95 := -1
	for h: int in hours:
		check(h >= 16 and h <= 19, "only hours that were observed: %d" % h)
		var hs: Dictionary = hours[h]
		n += int(hs["n"])
		if int(hs["p95"]) > worst_p95:
			worst_p95 = int(hs["p95"])
			worst = h
	check_eq(n, int(s["n"]), "the hours add up to the day")
	check_eq(int(s["busiest_hour"]), worst, "the busiest hour has the longest 95th-percentile wait")


func test_the_longest_queue_per_shaft_and_when_it_happened() -> void:
	var sim := _tower()
	var stats := TransportStats.new(sim)
	var lid: int = sim.cars.keys()[0]
	var most := 0
	var at := -1
	for i in 3 * 3600:
		sim.tick()
		var q := (sim.cars[lid] as LiftCar).waiting_count()
		if q > most:
			most = q
			at = sim.now()
	var peaks: Dictionary = stats.summary()["peaks"]
	check(most > 0, "people queued")
	check_eq(peaks.get(lid), Vector2i(most, at), "the longest queue and the first moment it was reached")


func test_a_new_day_starts_afresh_and_keeps_yesterday() -> void:
	var sim := _tower(16)
	var stats := TransportStats.new(sim)
	check(stats.summary()["partial"], "started at 16:30: today is only counted since then")
	sim.run(sim.day_start(2) + 9 * 3600 - sim.now()) # to 09:00 on day 2
	var today := stats.summary()
	var yesterday := stats.yesterday()
	check(int(yesterday.get("n", 0)) > 0, "yesterday's evening waits kept: %s" % [yesterday])
	check(bool(yesterday.get("partial", false)), "and still marked as counted from 16:30")
	check_eq(int(today["day"]), 2, "today is day 2")
	check(not bool(today["partial"]), "day 2 was watched from midnight")
	var n_hours := 0
	for h: int in (today["by_hour"] as Dictionary):
		check(h <= 9, "only day-2 hours today: %d" % h)
		n_hours += int((today["by_hour"][h] as Dictionary)["n"])
	check_eq(int(today["n"]), n_hours, "today's waits are only today's")
	check_eq(stats.today_waits().size(), n_hours, "and the list of them too")


func test_the_founder_is_not_counted() -> void:
	var sim := _tower(6, true)
	sim.founder_visits = true
	var before := sim.waits_counted
	var stats := TransportStats.new(sim)
	var rides := [0]
	var boardings := [0]
	# The counter holds the simulation only weakly (he gets his id when he arrives): a lambda that
	# captured `sim` and was connected to its own signal would keep it, its tower and its rules
	# alive for good (the leak counted at the end of every suite run).
	var weak_sim: WeakRef = weakref(sim)
	var count := func(pid: int, _c: int, _f: int, boarded: bool, _t: int) -> void:
		if boarded:
			boardings[0] += 1
			if pid == (weak_sim.get_ref() as TowerSim).founder_id:
				rides[0] += 1
	sim.transferred.connect(count)
	sim.run(sim.day_start(2) - sim.now()) # the rest of day 1: he visits, and rides the lift
	check(rides[0] > 0, "the founder rode the lift (%d boardings)" % rides[0])
	var y := stats.yesterday()
	check_eq(int(y["n"]), sim.waits_counted - before, "the same boardings the game counts")
	check_eq(int(y["n"]), boardings[0] - rides[0], "every boarding but his")
	sim.transferred.disconnect(count)

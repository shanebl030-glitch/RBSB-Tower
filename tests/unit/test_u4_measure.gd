## U4c (docs/RETROFIT-PROPOSAL.md §10): the transport measurement harness. It only observes the
## simulation (the `transferred` signal and a read of each car after every tick), so a measured
## run must end in exactly the state an unmeasured run does. It reports completed and still
## pending trips, the ages of people still waiting (sampled every minute), wait percentiles
## overall and by floor and direction, re-plans and abandonments, full-car pass-bys and
## boardings per lift per hour, after a discarded warm-up.
## Created By Shane BlackbuRn
extends TestCase

const Measure := preload("res://tools/transport_measure.gd")
const Fixtures := preload("res://tools/transport_fixtures.gd")

var rules: GameRules


func before_each() -> void:
	rules = shipped_rules()


## A small busy tower: lobbies G 0–23, one lift G–9 inside the lobby (and through the offices
## at bays 8–15), 27 offices on floors 1–9 (162 staff). Everyone staged in; the clock at 16:30 on
## day 1, just before the evening rush down.
func _tower() -> TowerSim:
	var state := TowerState.new(rules)
	state.restore_counters(GameRules.MAX_MONEY / 10, 0, 0, 1)
	for b in [0, 6, 12, 18]:
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("lift", 9, 0, 10).is_ok(), "lift G-9 at bays 9-11")
	for f in range(1, 10):
		for b in [0, 8, 16]:
			var r := state.build("office", b, f)
			check(r.is_ok(), "office %d/%d: %s" % [b, f, r.message])
	var sim := TowerSim.new(state)
	sim.stage_full_occupancy()
	sim.run(sim.day_start(1) + 16 * 3600 + 1800 - sim.now())
	return sim


func test_boardings_match_the_games_own_wait_count_and_percentiles_are_ordered() -> void:
	var sim := _tower()
	var waits_before := sim.waits_counted
	var max_before := sim.max_wait
	var m = Measure.new(sim, sim.now())
	m.run(3 * 3600)
	var r: Dictionary = m.report()
	check(int(r["boardings"]) > 20, "the rush boards people: %d" % r["boardings"])
	check_eq(int(r["boardings"]), sim.waits_counted - waits_before, "every boarding counted once")
	var w: Dictionary = r["wait"]
	check(int(w["p50"]) <= int(w["p90"]) and int(w["p90"]) <= int(w["p99"]) and int(w["p99"]) <= int(w["max"]), "percentiles ordered: %s" % [w])
	if sim.max_wait > max_before:
		check_eq(int(w["max"]), sim.max_wait, "the longest wait is the game's own")
	var by: Dictionary = r["wait_by_floor_dir"]
	var n := 0
	for k: String in by:
		n += int((by[k] as Dictionary)["n"])
	check_eq(n, int(r["boardings"]), "by floor and direction adds up")


func test_pending_trips_and_the_departures_identity() -> void:
	var sim := _tower()
	var m = Measure.new(sim, sim.now())
	m.run(2 * 3600)
	var r: Dictionary = m.report()
	var pending := 0
	for p: Person in sim.people.values():
		if p.trip_since >= 0:
			pending += 1
	check_eq(int(r["pending_end"]), pending, "pending trips at the horizon")
	check_eq(int(r["departures"]), int(r["completed"]) + int(r["abandoned"]) + int(r["pending_end"]) - int(r["pending_start"]),
			"departures = completed + abandoned + still pending - pending at the start")
	check(int(r["waiting_age_samples"]) > 0, "people still waiting were sampled")
	var a: Dictionary = r["waiting_age"]
	check(int(a["p50"]) <= int(a["max"]) and int(a["max"]) >= 0, "waiting ages ordered: %s" % [a])


func test_boardings_per_lift_per_hour_add_up_and_full_cars_passing_are_counted() -> void:
	var sim := _tower()
	var m = Measure.new(sim, sim.now())
	m.run(3 * 3600)
	var r: Dictionary = m.report()
	var total := 0
	for lid: String in r["per_lift_hour"]:
		for n: int in (r["per_lift_hour"][lid] as Array):
			total += n
	check_eq(total, int(r["boardings"]), "hourly boardings add up")
	# One 16-place car for 162 staff going home: it fills high up and passes people below.
	check(int(r["full_car_passbys"]) > 0, "full-car pass-bys are counted: %d" % r["full_car_passbys"])


func test_the_warm_up_is_discarded() -> void:
	var sim := _tower()
	var m = Measure.new(sim, sim.now() + 3600)
	m.run(3600)
	var r: Dictionary = m.report()
	check_eq(int(r["boardings"]), 0, "nothing counted during the warm-up")
	check_eq(int(r["waiting_age_samples"]), 0, "nor sampled")
	m.run(3600)
	check(int(m.report()["boardings"]) > 0, "counted after it")


func test_measuring_changes_nothing_and_is_deterministic() -> void:
	var a := _tower()
	var b := _tower()
	var c := _tower()
	var ma = Measure.new(a, a.now())
	ma.run(2 * 3600)
	var mb = Measure.new(b, b.now())
	mb.run(2 * 3600)
	c.run(2 * 3600)
	check_eq(SaveCodec.encode(a.state, 1, a), SaveCodec.encode(c.state, 1, c), "a measured run ends exactly where an unmeasured one does")
	check_eq(JSON.stringify(ma.report()), JSON.stringify(mb.report()), "the same run gives the same report")


func test_the_dense_fixtures_have_the_documented_shape() -> void:
	for variant: String in ["dense", "dense-stairs"]:
		var s: TowerState = Fixtures.build(rules, variant)
		check(s.verify_integrity().is_empty(), "%s is consistent: %s" % [variant, s.verify_integrity()])
		var counts := s.count_by_type()
		check_eq(int(counts.get("lift", 0)), 2, "%s: two edge lifts" % variant)
		check_eq(int(counts.get("office", 0)), 54, "%s: 54 offices" % variant)
		check_eq(int(counts.get("apartment", 0)), 80, "%s: 80 flats" % variant)
		check_eq(int(counts.get("cafe", 0)), 27 if variant == "dense" else 24, "%s: basement cafés" % variant)
		check_eq(s.highest_floor(), 29, "%s: up to floor 29" % variant)
		check_eq(s.lowest_floor(), -3, "%s: down to B3" % variant)
		if variant == "dense-stairs":
			check_eq(int(counts.get("stairs", 0)), 32, "a staggered flight from every storey, B3 to 28")
	# Each retrofit plan builds legally through the real construction path on both variants.
	for variant: String in ["dense", "dense-stairs"]:
		for plan: Array in [Fixtures.RETROFIT_2, Fixtures.RETROFIT_4]:
			var s2: TowerState = Fixtures.build(rules, variant)
			var history := ConstructionHistory.new()
			for spec: Vector3i in plan:
				var r := history.build(s2, "lift", spec.x, spec.y, spec.z)
				check(r.is_ok(), "%s: retrofit shaft at bay %d: %s" % [variant, spec.x, r.message])
			check(s2.has_room_crossing(), "the retrofit passes through occupied rooms")
			check(s2.verify_integrity().is_empty(), "and stays consistent: %s" % [s2.verify_integrity()])

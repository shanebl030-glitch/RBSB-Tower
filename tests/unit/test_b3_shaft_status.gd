## B3.1 (docs/B3-TRANSPORT-PROPOSAL.md): the shaft inspector explains a busy lift in one plain
## line: the estimated wait for a newcomer at the longest queue (labelled an estimate) and, when
## it is long, why. (Today's longest queue per shaft is in Finances.) Read-only.
## Created By Shane BlackbuRn
extends TestCase

var rules: GameRules


func before_each() -> void:
	rules = shipped_rules()


func _tower() -> TowerSim:
	var state := TowerState.new(rules)
	state.restore_counters(GameRules.MAX_MONEY / 10, 0, 0, 1)
	for b in [0, 6, 12, 18]:
		check(state.build("lobby", b, 0).is_ok(), "lobby %d" % b)
	check(state.build("lift", 9, 0, 10).is_ok(), "lift G-9 at bays 9-11")
	for f in range(1, 10):
		for b in [0, 8, 16]:
			check(state.build("office", b, f).is_ok(), "office %d/%d" % [b, f])
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	return sim


func _lift(sim: TowerSim) -> RoomInstance:
	for r: RoomInstance in sim.state.rooms():
		if r.type_id == "lift":
			return r
	return null


func test_a_quiet_lift_says_nobody_is_waiting() -> void:
	var sim := _tower()
	sim.run(sim.day_start(1) + 3 * 3600 - sim.now()) # 03:00, everyone is away or at home
	var text := RoomStatus.describe(sim, _lift(sim))
	check(text.contains("Nobody is waiting."), text)
	check(not text.contains("est"), "no estimate without a queue: %s" % text)


func test_the_morning_rush_names_the_longest_queue_its_estimate_and_why() -> void:
	var sim := _tower()
	sim.run(sim.day_start(1) + 8 * 3600 + 15 * 60 - sim.now()) # 08:15
	var lift := _lift(sim)
	var car: LiftCar = sim.cars[lift.id]
	var worst := -999
	var most := 0
	for f: int in car.waiting:
		var n := LiftEstimate.queued(car, sim.people, f, 1)
		if n > most:
			most = n
			worst = f
	check(most > car.capacity, "the rush queues more than a carful: %d" % most)
	# B3.4: the inspector's reading counts full cars, the front-of-queue wait included (needs now).
	var est := LiftEstimate.wait_for(car, sim.people, worst, 1, -1, sim.now())
	var text := RoomStatus.describe(sim, lift)
	check(text.contains("Full cars at %s: est. %s" % [Floors.label(worst), RoomStatus.about(est)]),
			"the longest queue's estimate, labelled, with the reason in plain words: %s" % text)


func test_every_line_fits_the_reserved_slots() -> void:
	var sim := _tower()
	var t := rules.get_type("lift")
	var slots := RoomStatus.live_line_choices(t)
	for minute in range(0, 24 * 60, 20):
		sim.run(sim.day_start(1) + minute * 60 - sim.now())
		var lines := RoomStatus.describe(sim, _lift(sim)).split("\n")
		check(lines.size() <= slots.size(), "%d lines, %d slots" % [lines.size(), slots.size()])
		for line: String in lines:
			var widest := 0
			for choices: PackedStringArray in slots:
				for c: String in choices:
					widest = maxi(widest, c.length())
			check(line.length() <= widest, "a line longer than any reserved: %s" % line)


func test_about_rounds_to_plain_durations() -> void:
	check_eq(RoomStatus.about(25), "under a minute")
	check_eq(RoomStatus.about(60), "1 min")
	check_eq(RoomStatus.about(150), "3 min")
	check_eq(RoomStatus.about(3600), "60 min")
	check_eq(RoomStatus.about(3 * 3600 + 1200), "3 h 20 min")

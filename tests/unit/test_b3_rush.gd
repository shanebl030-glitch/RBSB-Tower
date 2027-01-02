## B3.1: the "b3-rush" benchmark (tools/b3_rush.gd) is a valid tower, deterministic, and its
## player-facing figures agree with the independent U4c harness. A short window keeps the suite
## quick; the full day is run with the tool itself.
## Created By Shane BlackbuRn
extends TestCase

const Rush := preload("res://tools/b3_rush.gd")


func test_the_rush_tower_is_valid_and_about_six_hundred_and_sixty_people() -> void:
	var rules := shipped_rules()
	var state: TowerState = Rush.build(rules, Rush.DEFAULT_SHAFTS)
	check(state.verify_integrity().is_empty(), "integrity: %s" % [state.verify_integrity()])
	var sim := TowerSim.new(state)
	sim.founder_visits = false
	sim.stage_full_occupancy()
	check(sim.people.size() >= 600 and sim.people.size() <= 720, "about 660 people: %d" % sim.people.size())
	check_eq(sim.cars.size(), 2, "two shafts")
	check(sim.unreachable_rooms.is_empty(), "every room reachable")


func test_the_morning_rush_is_deterministic_and_agrees_with_the_harness() -> void:
	var a: Dictionary = Rush.measure(Rush.DEFAULT_SHAFTS, 2 * 3600) # 07:00–09:00
	var b: Dictionary = Rush.measure(Rush.DEFAULT_SHAFTS, 2 * 3600)
	check(int(a["boardings"]) > 100, "the rush boards people: %d" % a["boardings"])
	check_eq(int(a["boardings"]), int(a["harness"]["boardings"]), "the same boardings as the U4c harness")
	check_eq(a["save_sha256"], b["save_sha256"], "the same end state on every run")
	check_eq(JSON.stringify(a["wait_s"]), JSON.stringify(b["wait_s"]), "the same waits on every run")
	check_eq(JSON.stringify(a["peak_queue_per_shaft"]), JSON.stringify(b["peak_queue_per_shaft"]), "the same queues")
	check((a["integrity_problems"] as Array).is_empty() and (a["sim_problems"] as Array).is_empty(), "consistent")

## Review 7980106966, finding 3, in the real game scene with natural occupancy (no staging):
## frame to frame, nobody drawn jumps: queues move up smoothly when someone boards, each direction
## keeps its side, a boarder starts from where they stood, someone getting off steps out of their
## slot, and a new waiter walks to their place. Six hours from 07:30, through the morning rush and
## lunch. Also: one entry per person, pause freezes the
## picture, and a save made mid-transfer reloads to the same picture. Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_queue_saves")
var SETTINGS := TestCase.scratch("it_queue_settings.cfg")
var game: GameController

## Samples per tick (alpha 0, 0.25, 0.5, 0.75).
const SUBSTEPS := 4
## Largest move allowed between samples, in world pixels. The fastest real movement is a
## crossing (about 65 px in 16 samples) or a moving car (3 px a sample); a queue jump was 68-123.
const MAX_STEP_PX := 6.0
## A car's own step (12 px) is the one larger move allowed, for riders only: drawing a car between
## ticks has to guess whether it moves on from a floor, and very rarely someone calls it on that
## very tick, so it stops a fraction of a step short of where it was drawn (counted and reported).
const CAR_STEP_PX := float(WorldGrid.FLOOR_H) / 8.0 # 8 steps a floor (TowerSim)


func before_each() -> void:
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)
	game.rules.starting_balance = 10_000_000 # to afford the fixture; nothing else is changed
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	# A mixed-use tower like the reviewer's: two shafts (B1-6), a café, a flat and three offices
	# on every upper floor.
	for b in [0, 9, 15, 21, 27, 33, 42, 48, 54]:
		check(game.build_at("lobby", b, 0).is_ok(), "lobby at %d" % b)
	for b in [6, 39]:
		var r := game.build_at("lift", b, -1, 8)
		check(r.is_ok(), "lift at %d (B1-6): %s" % [b, r.message])
	for f in range(1, 7):
		# Cafés on floors 3 and 6 only, so lunch sends people up and down past each other.
		for spec: Array in [["cafe", 0], ["apartment", 9], ["office", 21], ["office", 42], ["office", 50]]:
			check(game.build_at(spec[0], spec[1], f).is_ok(), "%s at %d floor %d" % [spec[0], spec[1], f])
	# Basement cafés: their visitors go down from the lobby while workers go up, so the lobby
	# queues hold both directions (every trip in this game starts or ends at ground level).
	for b in [0, 33, 48]:
		var r := game.build_at("cafe", b, -1)
		check(r.is_ok(), "basement café at %d: %s" % [b, r.message])
	game.close_all_modals()


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.settings_path_override = ""
	var d := DirAccess.open(SAVE_DIR)
	if d != null:
		for f: String in d.get_files():
			d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


func _layout(alpha: float) -> Dictionary:
	game.view.sim_layer.alpha = alpha
	return game.view.sim_layer.people_layout()


func test_nobody_drawn_jumps_through_a_natural_morning() -> void:
	var sim := game.sim
	game.run_ticks(sim.day_start(2) + 7 * 3600 + 1800 - game.state.clock.seconds)
	var worst := 0.0
	var worst_at := ""
	var jumps: Array[String] = []
	var samples := 0
	var both_ways := false
	var shuffles := 0
	var exits := 0
	var prev := _layout(0.0)
	var car_corrections := 0
	var in_doorway: Array[String] = []
	for t in 6 * 3600:
		for k in range(1, SUBSTEPS + 1):
			if k == SUBSTEPS:
				# Count what this tick will show: a boarder with people behind them, an exit.
				for car: LiftCar in sim.cars.values():
					if car.step == LiftCar.TRANSFER_TICKS and car.crossing > 0:
						if car.passengers.has(car.crossing):
							if car.waiting.get(car.floor_index(), []).size() >= 2:
								shuffles += 1
						else:
							exits += 1
				game.run_ticks(1)
			var now := _layout(0.0 if k == SUBSTEPS else float(k) / SUBSTEPS)
			samples += 1
			_check_doorway(now, in_doorway)
			for pid: int in now:
				if not prev.has(pid):
					continue
				var dist: float = (now[pid] as Vector2).distance_to(prev[pid])
				if dist > worst:
					worst = dist
					worst_at = "person %d at %s, tick %d, sample %d" % [pid, str(game.state.clock.seconds), t, k]
				var p: Person = sim.people.get(pid)
				if dist > MAX_STEP_PX and p != null and p.state == Person.State.RIDING and dist <= CAR_STEP_PX + 0.01:
					car_corrections += 1
					continue
				if dist > MAX_STEP_PX and jumps.size() < 6:
					jumps.append("person %d moved %.0f px (state %s) at tick %d" % [pid, dist, Person.State.keys()[p.state] if p != null else "?", game.state.clock.seconds])
			prev = now
		if not both_ways:
			for car: LiftCar in sim.cars.values():
				for f: int in car.waiting:
					var up := false
					var down := false
					for pid: int in car.waiting[f]:
						up = up or sim.people[pid].lift_direction() > 0
						down = down or sim.people[pid].lift_direction() < 0
					both_ways = both_ways or (up and down)
	check(jumps.is_empty(), "nobody drawn moves more than %.0f px between samples: %s" % [MAX_STEP_PX, jumps])
	check(in_doorway.is_empty(), "nobody waiting or walking up to a lift is drawn in its doorway: %s" % [in_doorway])
	check(shuffles >= 5, "queues moved up behind boarders (%d boardings with 2+ behind)" % shuffles)
	check(exits >= 5, "people stepped out of cars (%d)" % exits)
	check(both_ways, "a queue held people going both ways at once")
	check(car_corrections <= samples / 1000, "car corrections are rare (%d rider samples)" % car_corrections)
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])
	print("    continuity: %d rider samples corrected within one car step" % car_corrections)
	print("    continuity: %d samples, largest step %.1f px (%s)" % [samples, worst, worst_at])


## One entry per person in the picture (the layout is a dictionary, so this checks the painters'
## own record), pause freezes it, and a save made mid-transfer reloads to the same picture.
func test_pause_and_mid_transfer_reload_keep_the_picture() -> void:
	var sim := game.sim
	game.run_ticks(sim.day_start(2) + 7 * 3600 + 1800 - game.state.clock.seconds)
	var found := false
	for i in 3 * 3600:
		game.run_ticks(1)
		for car: LiftCar in sim.cars.values():
			if car.step == 2 and car.crossing > 0 and car.passengers.has(car.crossing) and car.waiting.get(car.floor_index(), []).size() >= 2:
				found = true
		if found:
			break
	if not check(found, "a boarding with a queue behind it"):
		return
	game.view.sim_layer.alpha = 0.5
	await wait_frames(3)
	var drawn := game.view.sim_layer.drawn_ids.duplicate()
	var unique: Dictionary = {}
	for pid: int in drawn:
		unique[pid] = true
	check_eq(unique.size(), drawn.size(), "nobody drawn twice in a frame")
	var a := _layout(0.5)
	await wait_frames(10) # paused: nothing moves
	check_eq(_layout(0.5), a, "paused, the picture stands still")
	check(game.save_to_slot(3), "saved mid-transfer")
	check(game.load_from_slot(3), "loaded")
	var b := _layout(0.5)
	check_eq(b.size(), a.size(), "the same people drawn after reloading")
	var moved := 0
	for pid: int in a:
		if not b.has(pid) or (a[pid] as Vector2).distance_to(b[pid]) > 0.001:
			moved += 1
	check_eq(moved, 0, "everyone drawn in the same place after reloading")


## Someone waiting, or walking up to a lift from their own queue side, stays outside the doorway
## (the simulation ends their walk at the lift centre; the drawing brings them to the door edge on
## their side). Someone arriving from the other side walks past in front of the doors.
func _check_doorway(layout: Dictionary, out: Array[String]) -> void:
	for pid: int in layout:
		var p: Person = game.sim.people[pid]
		var lift_id := -1
		if p.state == Person.State.WAITING:
			lift_id = p.current_leg().link_id
		elif p.state == Person.State.WALKING and p.leg_index + 1 < p.legs.size() \
				and p.legs[p.leg_index + 1].kind == TransportNetwork.LegKind.LIFT:
			var nl := p.legs[p.leg_index + 1]
			var from_side := signf(p.x - p.current_leg().x)
			if from_side == SimLayer.queue_side(signi(nl.to_floor - nl.floor)):
				lift_id = nl.link_id
		if lift_id < 0:
			continue
		var r := game.state.get_room(lift_id)
		var lift_wx := game.view.sim_layer.x_to_world(TransportNetwork.lift_x(r))
		var gap := absf((layout[pid] as Vector2).x - lift_wx)
		if gap < SimLayer.QUEUE_START - 0.01 and out.size() < 5:
			out.append("person %d (%s) %.1f px from the lift centre" % [pid, Person.State.keys()[p.state], gap])

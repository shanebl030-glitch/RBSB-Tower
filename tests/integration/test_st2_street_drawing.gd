## ST2 (approved 8211901247): people walking between separate buildings are drawn on the pavement,
## in the real game scene. Out of the lobby entrance they step down onto the pavement in front of
## the building, walk along it (never in the air over the open plot), and step back up into the
## other lobby at its entrance; out there they take the sky's light. Frame to frame nobody drawn
## jumps through a two-building day, including when the player builds or demolishes an entrance
## while people are on the pavement. The pavement is drawn across the plot only when the tower has
## a street. Find centres on the street walker. Synthetic two-building tower (test_st1_street_routes).
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_st2_saves")
var SETTINGS := TestCase.scratch("it_st2_settings.cfg")
var game: GameController

const SUBSTEPS := 4
## As test_lift_queue_continuity: the largest move allowed between samples, in world pixels.
const MAX_STEP_PX := 6.0
const PLAN := [["lobby", 0, 0], ["stairs", 6, -1], ["cafe", 8, 0], ["lobby", 14, 0], ["stairs", 20, 0],
		["cafe", 8, -1], ["office", 12, 1], ["manager_office", 6, 1],
		["lobby", 34, 0], ["stairs", 40, 0], ["lobby", 42, 0], ["lobby", 48, 0], ["office", 42, 1]]
## The left building alone (the first eight).
const LEFT_COUNT := 8
## Unrelated building work during the day (basement cafés under the right building).
const WORKS := [["cafe", 42, -1], ["cafe", 48, -1], ["cafe", 42, -2], ["cafe", 48, -2]]


func before_each() -> void:
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)
	game.rules.starting_balance = 10_000_000
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)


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


func _build(from: int = 0, to: int = PLAN.size()) -> void:
	for i in range(from, to):
		var e: Array = PLAN[i]
		check(game.build_at(e[0], e[1], e[2]).is_ok(), "%s at %d/%d" % [e[0], e[1], e[2]])
	game.close_all_modals()


func _layout(alpha: float) -> Dictionary:
	game.view.sim_layer.alpha = alpha
	return game.view.sim_layer.people_layout()


func _open_ground(p: Person) -> bool:
	return game.sim.on_street(p) and not game.sim.network.is_walkable(p.floor, p.x)


func test_the_pavement_is_drawn_across_the_plot_only_with_a_street() -> void:
	_build(0, LEFT_COUNT)
	await wait_frames(2)
	check(not game.view.ground.street, "one building: the plot is drawn as before")
	_build(LEFT_COUNT)
	await wait_frames(2)
	check(game.view.ground.street, "a second building with an entrance: a pavement across the plot")


func test_street_walkers_stand_on_the_pavement_and_step_in_at_the_doors() -> void:
	_build()
	var sim := game.sim
	game.run_ticks(sim.day_start(1) + 11 * 3600 + 30 * 60 - game.state.clock.seconds)
	var on_open := 0
	var at_door := 0
	var bad: Array[String] = []
	for t in 3 * 3600:
		game.run_ticks(1)
		var layout := _layout(0.0)
		for pid: int in layout:
			var p: Person = sim.people[pid]
			if not sim.on_street(p):
				continue
			var feet: Vector2 = layout[pid]
			if _open_ground(p):
				on_open += 1
				if absf(feet.y - SimLayer.PAVEMENT_Y) > 0.01 and bad.size() < 5:
					bad.append("person %d over open ground drawn at y %.1f" % [pid, feet.y])
			elif p.x == p.legs[p.leg_index - 1].x if p.leg_index > 0 else false:
				at_door += 1 # just setting out from the entrance: still on the lobby floor
				if absf(feet.y - SimLayer.floor_surface_y(0)) > 0.01 and bad.size() < 5:
					bad.append("person %d at the entrance drawn at y %.1f" % [pid, feet.y])
	check(on_open > 100, "people crossed the open plot (%d samples)" % on_open)
	check(at_door > 0, "and were seen at the entrance as they set out (%d)" % at_door)
	check(bad.is_empty(), "on the pavement over open ground, on the lobby floor at the entrance: %s" % [bad])


func test_nobody_drawn_jumps_through_a_two_building_day_with_building_work() -> void:
	_build()
	var sim := game.sim
	game.run_ticks(sim.day_start(1) + 11 * 3600 + 30 * 60 - game.state.clock.seconds)
	var prev := _layout(0.0)
	var worst := 0.0
	var jumps: Array[String] = []
	var replanned_on_street := 0
	var demolished := false
	var extra := 0
	for t in 3 * 3600:
		# Building work while people are out: something unrelated every 10 minutes (every tower
		# change re-plans everyone on the move), and lobby D demolished once someone walks to it.
		if t % 600 == 300 and extra < WORKS.size():
			var on := 0
			for p: Person in sim.people.values():
				on += 1 if sim.on_street(p) else 0
			if on > 0:
				var w: Array = WORKS[extra]
				check(game.build_at(w[0], w[1], w[2]).is_ok(), "building work: %s at %d/%d" % w)
				replanned_on_street += on
				extra += 1
		if not demolished:
			var door_d := game.state.entrance_point(game.state.room_at(36, 0))
			for p: Person in sim.people.values():
				if _open_ground(p) and p.current_leg().x == door_d:
					var res := game.state.demolish(game.state.room_at(36, 0).id)
					check(res.is_ok(), "demolish lobby D with someone walking to it: %s" % res.message)
					demolished = true
					replanned_on_street += 1
					break
		for k in range(1, SUBSTEPS + 1):
			if k == SUBSTEPS:
				game.run_ticks(1)
			var now := _layout(0.0 if k == SUBSTEPS else float(k) / SUBSTEPS)
			for pid: int in now:
				if not prev.has(pid):
					continue
				var dist: float = (now[pid] as Vector2).distance_to(prev[pid])
				var p: Person = sim.people.get(pid)
				if dist > worst:
					worst = dist
				if dist > MAX_STEP_PX and p != null and p.state != Person.State.RIDING and jumps.size() < 6:
					jumps.append("person %d moved %.0f px (%s, street %s) at %d" % [pid, dist, Person.State.keys()[p.state], sim.on_street(p), game.state.clock.seconds])
			prev = now
	check(demolished, "lobby D was demolished with someone walking towards it")
	check(replanned_on_street > 0, "building work happened while people were on the street (%d)" % replanned_on_street)
	check(jumps.is_empty(), "nobody drawn moves more than %.0f px between samples: %s" % [MAX_STEP_PX, jumps])
	check(sim.verify().is_empty(), "consistent: %s" % [sim.verify()])
	print("    st2 continuity: largest step %.1f px" % worst)


func test_out_on_the_street_people_take_the_sky_light() -> void:
	check(SimLayer.street_shade(0.0) < 0.8, "at night they are dimmer (%.2f)" % SimLayer.street_shade(0.0))
	check_eq(SimLayer.street_shade(1.0), 1.0, "in daylight, as bright as anyone")
	check(SimLayer.street_shade(0.5) > SimLayer.street_shade(0.0) and SimLayer.street_shade(0.5) < 1.0, "and in between at dusk")
	_build()
	var sim := game.sim
	game.run_ticks(sim.day_start(1) + 11 * 3600 + 30 * 60 - game.state.clock.seconds)
	var walker: Person = null
	for i in 3 * 3600:
		game.run_ticks(1)
		for p: Person in sim.people.values():
			if _open_ground(p) and sim.network.door_at(p.x) < 0:
				walker = p
		if walker != null:
			break
	if not check(walker != null, "someone on the open pavement"):
		return
	await wait_frames(2)
	var sl := game.view.sim_layer
	check_eq(sl.sky_daylight, RoomLighting.daylight(sim.now()), "the view gives the layer the sky's light")
	# This tower has nobody crossing after dark (the offices close first), so the night is set
	# here the way the view sets it: what matters is that the walker is drawn by it.
	for d: float in [1.0, 0.5, 0.0]:
		sl.sky_daylight = d
		var shade := -1.0
		for e: Array in sl._layout_entries():
			if e[0] == walker.id:
				shade = e[4]
		check_eq(shade, SimLayer.street_shade(d), "on the pavement, drawn with the sky's light (daylight %.1f)" % d)


func test_find_centres_on_someone_on_the_pavement() -> void:
	_build()
	var sim := game.sim
	game.run_ticks(sim.day_start(1) + 11 * 3600 + 30 * 60 - game.state.clock.seconds)
	var walker: Person = null
	for i in 3 * 3600:
		game.run_ticks(1)
		for p: Person in sim.people.values():
			if _open_ground(p):
				walker = p
		if walker != null:
			break
	if not check(walker != null, "someone on the open pavement"):
		return
	game.focus_person(walker.id)
	await wait_frames(30)
	var feet: Vector2 = _layout(game.view.sim_layer.alpha)[walker.id]
	var centre := game.camera.screen_to_world(game.hud.world_rect().get_center())
	check(feet.distance_to(centre) < WorldGrid.FLOOR_H, "the view is centred on them (%.0f px away)" % feet.distance_to(centre))
	check(absf(feet.y - SimLayer.PAVEMENT_Y) < 0.01, "and they are drawn on the pavement")

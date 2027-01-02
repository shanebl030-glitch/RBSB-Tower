## P2-DESIGN 4.9-4.12 and 7.2 in the real game scene: every rider is drawn in the car (no cap),
## each person by exactly one painter, nobody who is not travelling, an exact "×N" badge at far
## zoom, and viewing (pan, zoom, overlay) never changes the simulation. Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_draw_saves")
var SETTINGS := TestCase.scratch("it_draw_settings.cfg")
var game: GameController


func before_each() -> void:
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.sim.stage_full_occupancy() # a lived-in tower, so the rush fills the car


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.settings_path_override = ""
	for path: String in [SAVE_DIR]:
		var d := DirAccess.open(path)
		if d != null:
			for f: String in d.get_files():
				d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


func _frame(zoom: float) -> void:
	game.camera.set_zoom_level(zoom)
	game.camera.zoom = Vector2(zoom, zoom)
	game.camera.position = Vector2(29 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.5)
	await wait_frames(3)


func _layer() -> SimLayer:
	return game.view.sim_layer


## Through a morning rush at close zoom, frame after frame: no id drawn twice; nobody drawn who
## is not travelling; every rider of the car drawn (by the car painter, or the crossing painter
## while boarding); the car once held more than 8 (the old drawing cap).
func test_each_traveller_drawn_exactly_once_through_the_rush() -> void:
	# Staged at 07:00 everyone is already in; the evening rush (offices emptying) is the busy time.
	game.run_ticks(game.sim.day_start(game.sim.day()) + 16 * 3600 + 45 * 60 - game.state.clock.seconds)
	# Drawing check, not evidence: send everyone in the upper floors home at once, so the car
	# fills to capacity and the frames cover full-car drawing (evidence captures are natural).
	for p: Person in game.sim.people.values():
		if p.state == Person.State.IN_ROOM and p.floor >= 1:
			game.sim._depart(p, true)
	await _frame(1.0)
	var layer := _layer()
	check(layer.screen_scale() >= SimLayer.DETAIL_ZOOM, "close zoom (%.2f)" % layer.screen_scale())
	var dupes: Array[String] = []
	var ghosts: Array[String] = []
	var missing: Array[String] = []
	var most := 0
	var frames := 0
	for i in 360:
		game.run_ticks(5)
		await wait_frames(1)
		frames += 1
		var aboard := 0
		for car: LiftCar in game.sim.cars.values():
			aboard += car.passengers.size() - (1 if car.step > 0 and car.passengers.has(car.crossing) else 0)
		if layer.drawn_riders != aboard and missing.size() < 3:
			missing.append("t=%d car artwork drew %d of %d riders" % [game.state.clock.seconds, layer.drawn_riders, aboard])
		var seen: Dictionary[int, bool] = {}
		for pid: int in layer.drawn_ids:
			if seen.has(pid) and dupes.size() < 3:
				dupes.append("t=%d person %d" % [game.state.clock.seconds, pid])
			seen[pid] = true
			var p: Person = game.sim.people.get(pid)
			# P3.1: people in their rooms are drawn there (at their spot); nobody else off a trip is.
			if (p == null or p.state == Person.State.AWAY or (p.state == Person.State.IN_ROOM and p.spot < 0)) and ghosts.size() < 3:
				ghosts.append("t=%d person %d" % [game.state.clock.seconds, pid])
		for car: LiftCar in game.sim.cars.values():
			most = maxi(most, car.passengers.size())
			for pid: int in car.passengers:
				if not seen.has(pid) and missing.size() < 3:
					missing.append("t=%d rider %d of %d" % [game.state.clock.seconds, pid, car.passengers.size()])
	check(dupes.is_empty(), "no person drawn twice in a frame: %s" % [dupes])
	check(ghosts.is_empty(), "nobody drawn who is neither travelling nor in their room: %s" % [ghosts])
	check(missing.is_empty(), "every rider drawn: %s" % [missing])
	check(most == 16, "the car was full (most %d aboard), every rider drawn" % most)
	check(frames == 360, "frames drawn")


## Zoomed out as far as the camera allows (riders become simple shapes): each car with riders
## shows an exact count, none when empty; the riders are still drawn as shapes.
func test_zoomed_out_badge_shows_the_exact_count() -> void:
	await _frame(1.0)
	var car: LiftCar = game.sim.cars.values()[0]
	var ok := false
	for i in 4 * 3600:
		game.run_ticks(1)
		if car.passengers.size() >= 3 and car.step == 0:
			ok = true
			break
	check(ok, "a car with 3+ riders")
	game.camera.set_zoom_level(0.01) # clamped to the camera's minimum, as with the mouse wheel
	game.camera.position = Vector2(29 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.5)
	await wait_frames(30)
	var layer := _layer()
	check(layer.screen_scale() < SimLayer.DETAIL_ZOOM, "zoomed out to simple shapes (%.2f)" % layer.screen_scale())
	check_eq(layer.badge_total, car.passengers.size(), "the badge shows exactly the riders aboard")
	check_eq(layer.drawn_riders, car.passengers.size(), "the riders are still drawn, as shapes")
	await _frame(1.0)
	check_eq(layer.badge_total, 0, "no badge at close zoom, where every rider is visible")
	await _frame(0.3)
	for pid: int in car.passengers.duplicate():
		game.sim._replan(game.sim.people[pid])
	await wait_frames(2)
	check_eq(layer.badge_total, 0, "no badge on an empty car")


## Pan, zoom and the diagnostic overlay change nothing: a copy of the game run headless for the
## same ticks ends in exactly the same simulation snapshot.
func test_viewing_never_changes_the_simulation() -> void:
	game.run_ticks(3600) # into the rush
	var copy := SaveCodec.decode(SaveCodec.encode(game.state, 1, game.sim), game.rules)
	check(copy.ok, "copy made")
	if not copy.ok:
		return
	var zooms := [1.0, 0.6, 0.3, 0.12, 2.0]
	for i in 30:
		_layer().diagnostics = i % 2 == 0
		await _frame(zooms[i % zooms.size()])
		game.camera.position += Vector2(37.0 * (i % 3 - 1), 23.0 * (i % 2))
		game.run_ticks(20)
		await wait_frames(1)
	copy.sim.run(600)
	check_eq(JSON.stringify(game.sim.snapshot()), JSON.stringify(copy.sim.snapshot()), "identical after 600 ticks of viewing")
	_layer().diagnostics = false

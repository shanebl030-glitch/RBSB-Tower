## TI2 (approved "stop then pivot", 31 December 2026): in the real drawing only the person at the
## head of a lift queue, once standing there for the settle's time, turns on the spot to face the
## doors (back to the camera) and holds it; when their car's doors open they turn back, so they are
## nearly round by the time they step in. Nothing else is drawn differently, and the simulation and
## saves are identical with or without the pivot. Synthetic atlases (the real ones are private).
## Created By Shane BlackbuRn
extends TestCase

const PIVOT := {"walk_m": [0.0, 0.4, 0.8, 1.2, 1.6, 2.0]}
const SETTLE := {"from": 3, "walk_m": [0.0, 0.3]}

var SAVE_DIR := TestCase.scratch("it_ti2_saves")
var SETTINGS := TestCase.scratch("it_ti2_settings.cfg")

var game: GameController


func before_each() -> void:
	_clean()
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.people_atlas_dir_override = ""
	GameController.settings_path_override = ""
	_clean()


func _clean() -> void:
	var d := DirAccess.open(SAVE_DIR)
	if d != null:
		for f: String in d.get_files():
			d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


func _atlas(pivot: bool) -> String:
	return B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", SETTLE, PIVOT if pivot else null)


func _open(atlas_dir: String) -> void:
	if is_instance_valid(game):
		game.queue_free()
		await wait_frames(2)
	GameController.people_atlas_dir_override = atlas_dir
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)
	game.settings.people_style = SettingsStore.PEOPLE_MAKEHUMAN
	game._apply_settings()
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.sim.stage_full_occupancy()
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	await wait_frames(2)


## Lays everyone out every 2 ticks from 08:00 to 09:00. Returns [samples, save hash]; a sample is
## [tick, cells (id -> Vector2i), queue places (id -> float), boarders crossing (id -> progress)].
func _hour() -> Array:
	game.run_ticks(8 * 3600 - game.state.clock.seconds)
	var layer := game.view.sim_layer
	var samples: Array = []
	while game.state.clock.seconds < 9 * 3600:
		game.run_ticks(2)
		var cells: Dictionary = layer.transition_cells()
		var crossing := {}
		for lid: int in game.sim.cars:
			var car: LiftCar = game.sim.cars[lid]
			if car.step > 0 and car.passengers.has(car.crossing):
				crossing[car.crossing] = layer.crossing_progress(car)
		samples.append([game.sim.now(), cells, (layer._last_places as Dictionary).duplicate(), crossing])
	return [samples, SaveCodec.encode(game.state, 1, game.sim).sha256_text()]


func test_only_queue_heads_pivot_and_nothing_else_changes() -> void:
	await _open(_atlas(false))
	check(not game.view.sim_layer.sprites.has_pivot(), "set without a pivot")
	var plain: Array = await _hour()
	await _open(_atlas(true))
	var sp: SpritePeople = game.view.sim_layer.sprites
	check(sp.has_pivot(), "set with a pivot (%s)" % sp.pivot_reason)
	var piv: Array = await _hour()
	check_eq(piv[1], plain[1], "the simulation and the save are identical with and without the pivot")
	var a: Array = plain[0]
	var b: Array = piv[0]
	check_eq(a.size(), b.size(), "same samples")
	var pivots := 0
	var away := 0
	var others_changed := 0
	var not_head := 0
	for i in mini(a.size(), b.size()):
		var ca: Dictionary = a[i][1]
		var cb: Dictionary = b[i][1]
		var places: Dictionary = b[i][2]
		var crossing: Dictionary = b[i][3]
		for pid: int in cb:
			var c: Vector2i = cb[pid]
			if c.y == SpritePeople.MODE_PIVOT:
				pivots += 1
				if c.x == sp.pivot_away_cell():
					away += 1
				var head := float(places.get(pid, -1.0)) >= 0.0 and float(places.get(pid, -1.0)) < 0.001
				if not head and not crossing.has(pid):
					not_head += 1
				check(c.x >= sp.pivot_first and c.x <= sp.pivot_away_cell(), "a pivot cell")
			elif ca.get(pid) != c:
				others_changed += 1
	check(pivots > 0, "queue heads pivot (%d samples)" % pivots)
	check(away > 0, "and hold facing the doors (%d samples)" % away)
	check_eq(not_head, 0, "nobody but a queue head (or that person boarding) pivots")
	check_eq(others_changed, 0, "everyone else is drawn exactly as without the pivot")


func test_the_head_turns_only_after_the_settle_and_is_nearly_round_when_stepping_in() -> void:
	await _open(_atlas(true))
	var sp: SpritePeople = game.view.sim_layer.sprites
	var data: Array = await _hour()
	var still_since := {} # id -> first tick seen standing at the head
	var early := 0
	var heads_turned := 0
	var crossing_cells := {} # id -> last pivot cell while crossing
	var crossing_late := 0
	var turned_back_up := 0
	var still_turned_at_end := 0
	var end_samples := 0
	var third := sp.pivot_first + int(floor(float(sp.pivot_walk.size() - 1) * 0.35))
	for s: Array in data[0]:
		var t: int = s[0]
		var cells: Dictionary = s[1]
		var places: Dictionary = s[2]
		var crossing: Dictionary = s[3]
		for pid: int in cells:
			var c: Vector2i = cells[pid]
			var place := float(places.get(pid, -1.0))
			if place >= 0.0 and place < 0.001 and c.y != SpritePeople.MODE_LOOP and c.y != SpritePeople.MODE_ADJUSTED:
				if not still_since.has(pid):
					still_since[pid] = t
			elif not crossing.has(pid):
				still_since.erase(pid)
			if crossing.has(pid) and float(crossing[pid]) >= 0.75:
				end_samples += 1
				if c.y == SpritePeople.MODE_PIVOT:
					still_turned_at_end += 1
			if c.y != SpritePeople.MODE_PIVOT:
				continue
			if crossing.has(pid):
				if c.x > third:
					crossing_late += 1
				if crossing_cells.has(pid) and c.x > int(crossing_cells[pid]):
					turned_back_up += 1
				crossing_cells[pid] = c.x
			elif still_since.has(pid):
				heads_turned += 1
				# (2 ticks per sample; a 44-47 px figure: the settle is 0.3 m of walking ≈ 2.4 ticks)
				if t - int(still_since[pid]) < 2:
					early += 1
	check(heads_turned > 0, "heads turn (%d samples)" % heads_turned)
	check_eq(early, 0, "never before the settle's time at the head")
	check_eq(crossing_late, 0, "boarders are at least two-thirds of the way round as they step in")
	check_eq(turned_back_up, 0, "and only turn further back while stepping in")
	check(end_samples > 0, "boarders seen in the last quarter of stepping in (%d)" % end_samples)
	check_eq(still_turned_at_end, 0, "fully round for the last quarter of the step in (no snap as they become riders)")

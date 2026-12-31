## TI1-F: the founder's own set gains the same approved start and stop takes and the time-played
## settle. Drawn only from HIS set, only when it carries valid takes; with an old set (no takes) he is
## drawn exactly as before. The simulation, saves and travel times never change. Synthetic atlases (his
## real set is private, G5). Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_ti1f_saves")
var SETTINGS := TestCase.scratch("it_ti1f_settings.cfg")
const SETTLE := {"from": 3, "walk_m": [0.0, 0.3]}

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
	GameController.founder_atlas_dir_override = ""
	GameController.settings_path_override = ""
	_clean()


func _clean() -> void:
	var d := DirAccess.open(SAVE_DIR)
	if d != null:
		for f: String in d.get_files():
			d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


func _open(founder_dir: String) -> void:
	GameController.people_atlas_dir_override = B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", SETTLE)
	GameController.founder_atlas_dir_override = founder_dir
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


func _founder_takes_dir() -> String:
	return B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "founder", SETTLE)


## Steps one tick at a time over his working day and records his drawn cell each step.
func _day() -> Array[Vector2i]:
	return _day_states()[0]


## [cells, states, walks]: his drawn cell, simulation state (-1 when absent) and, while walking,
## [first-leg length px, legs on the trip, drawn height px] at each step (else []).
func _day_states() -> Array:
	game.run_ticks(7 * 3600 - game.state.clock.seconds)
	var layer := game.view.sim_layer
	var seen: Array[Vector2i] = []
	var states: Array[int] = []
	var walks: Array = []
	var stand_x := NAN
	while game.state.clock.seconds < 18 * 3600:
		game.run_ticks(1)
		layer.people_layout()
		seen.append(layer.founder_cell())
		var f := game.sim.founder()
		states.append(int(f.state) if f != null else -1)
		var wk: Array = []
		if f != null and f.state == Person.State.WALKING and not f.legs.is_empty():
			wk = [absf(SimLayer.x_to_world(f.legs[0].x) - stand_x), f.legs.size(), layer.look(f).height]
		walks.append(wk)
		if f != null and f.state == Person.State.IN_ROOM:
			stand_x = SimLayer.x_to_world(f.x)
	return [seen, states, walks]


## Every time he sets off on foot from standing in a room, his first moving frame comes from his
## takes: the start take whenever the walk is long enough for it (with room for the stop when the
## walk ends standing), else the stop-fitted step (TI1: start + stop, then stop alone). Never the
## plain loop on a walk long enough for the start.
func test_setting_off_from_standing_he_plays_the_start() -> void:
	await _open(_founder_takes_dir())
	var r := _day_states()
	var seen: Array[Vector2i] = r[0]
	var states: Array[int] = r[1]
	var walks: Array = r[2]
	var set_offs := 0
	var with_start := 0
	var bad: Array[String] = []
	for i in range(1, seen.size()):
		if states[i - 1] == Person.State.IN_ROOM and states[i] == Person.State.WALKING and seen[i - 1].y in [-1, SpritePeople.MODE_SETTLE] \
				and seen[i].y != -3:
			set_offs += 1
			var wk: Array = walks[i]
			var h: float = wk[2]
			var ls := 2.0 * h / 1.75 # the fixture's start take: 2.0 m of a 1.75 m figure
			var le := 1.5 * h / 1.75 # its stop take: 1.5 m
			# plus the longest walk the step may need to meet a take in step: half a stride of phase at
			# the largest stride change (SpritePeople.WARP_CAP); the fixture's stride is 1.5 m.
			var need := ls + (le if int(wk[1]) == 1 else 0.0) + 0.5 * (1.5 * h / 1.75) / SpritePeople.WARP_CAP
			if seen[i].y == SpritePeople.MODE_START:
				with_start += 1
			elif float(wk[0]) >= need:
				bad.append("step %d: %.0f px walk began in mode %d" % [i, wk[0], seen[i].y])
			elif float(wk[0]) >= ls and seen[i].y == SpritePeople.MODE_LOOP:
				bad.append("step %d: %.0f px walk began on the plain loop" % [i, wk[0]])
	check(set_offs > 0, "he sets off from standing during the day (%d)" % set_offs)
	check(with_start * 2 > set_offs, "most set-offs begin with his start take (%d of %d)" % [with_start, set_offs])
	check(bad.is_empty(), "set-offs long enough for it play his start: %s" % ", ".join(bad.slice(0, 5)))


func test_with_his_own_takes_he_starts_stops_and_settles_from_his_own_set() -> void:
	await _open(_founder_takes_dir())
	var layer := game.view.sim_layer
	var fs := layer.founder_sprites
	check(fs != null and fs.has_transitions() and fs.has_settle(), "his own set, with takes and a settle")
	var seen := _day()
	var modes := {}
	var bad: Array[String] = []
	var prev := Vector2i(-1, -9)
	for c: Vector2i in seen:
		modes[c.y] = int(modes.get(c.y, 0)) + 1
		if c.y == SpritePeople.MODE_START:
			check(c.x >= fs.start_first and c.x < fs.stop_first, "a start cell of his set (%d)" % c.x)
		if c.y == SpritePeople.MODE_STOP:
			check(c.x >= fs.stop_first and c.x < fs.stop_first + fs.stop_remain.size(), "a stop cell of his set (%d)" % c.x)
		if c.y == SpritePeople.MODE_SETTLE:
			check(c.x >= fs.stop_first + fs.settle_from and c.x < fs.stop_first + fs.stop_remain.size(), "a settle cell of his set (%d)" % c.x)
			if prev.y == SpritePeople.MODE_SETTLE and c.x < prev.x:
				bad.append("settle stepped back %d -> %d" % [prev.x, c.x])
			elif prev.y != SpritePeople.MODE_SETTLE and prev.y != SpritePeople.MODE_STOP:
				bad.append("settle began after mode %d" % prev.y)
		prev = c
	check(int(modes.get(SpritePeople.MODE_START, 0)) > 0, "he plays the start take (%s)" % str(modes))
	check(int(modes.get(SpritePeople.MODE_STOP, 0)) > 0, "he plays the stop take (%s)" % str(modes))
	check(int(modes.get(SpritePeople.MODE_SETTLE, 0)) > 0, "he settles into standing (%s)" % str(modes))
	check(bad.is_empty(), "his settle only follows his stop and plays forwards: %s" % ", ".join(bad.slice(0, 5)))


func test_with_an_old_set_he_is_drawn_exactly_as_before() -> void:
	await _open(B1Fixtures.write_atlas(8, 3, [48, 96, 192], "founder"))
	var layer := game.view.sim_layer
	check(layer.founder_sprites != null and not layer.founder_sprites.has_transitions(), "his own set, without takes")
	var seen := _day()
	var drawn := 0
	for c: Vector2i in seen:
		check(c.y in [SpritePeople.MODE_LOOP, -1, -3], "only his walk loop or standing (mode %d)" % c.y)
		if c.y != -3:
			drawn += 1
	check(drawn > 0, "he was drawn with his own set (%d steps)" % drawn)


func test_his_takes_change_nothing_in_the_simulation() -> void:
	await _open(_founder_takes_dir())
	_day()
	var with_takes := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	game.queue_free()
	await wait_frames(2)
	await _open(B1Fixtures.write_atlas(8, 3, [48, 96, 192], "founder"))
	_day()
	var without := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	check_eq(with_takes, without, "identical save with and without his takes")

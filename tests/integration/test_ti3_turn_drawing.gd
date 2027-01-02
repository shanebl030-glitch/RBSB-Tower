## TI3 (look approved by Shano, 1 January 2027; docs/B4-TI3-SOURCE-REVIEW.md §6): in the real drawing, a
## standing person in a room whose next walk starts the other way (setting off for the door, or moving to their
## next place) turns round on the spot with the set's authored 180-degree turn just before they set off, and
## someone who walked in and must face the other way at their place turns once settled. Drawing only: the
## simulation, saves and travel times are identical with or without the turn; feet stay put during it; it plays
## forwards at its real pace; it starts from standing facing one way and hands over to facing the other way.
## Synthetic atlases (the real ones are private). Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_ti3_saves")
var SETTINGS := TestCase.scratch("it_ti3_settings.cfg")
const SETTLE := {"from": 3, "walk_m": [0.0, 0.3]}
const TURN := {"times_s": [0.0, 0.5, 1.0, 1.5, 2.0], "turn_deg": 180}

var game: GameController


func before_each() -> void:
	_clean()
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS


func _open(atlas_dir: String) -> void:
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


func _turning_atlas() -> String:
	return B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", SETTLE, null, TURN)


## Every generic sprite person laid out now: id -> [Vector2i(cell, mode), feet, facing, moving].
func _views() -> Dictionary:
	var layer := game.view.sim_layer
	var out: Dictionary = {}
	for e: Array in layer._layout_entries():
		var p: Person = game.sim.people[e[0]]
		if p.kind == Person.Kind.FOUNDER:
			continue
		var sit: float = e[5] if e.size() > 5 else 0.0
		if sit > 0.0 or (e.size() > 7 and e[7] != null):
			continue
		out[p.id] = [layer._sprite_cell(p, e[1], e[2], e[3], layer.sprites), e[1], e[2], e[3]]
	return out


## Runs `ticks` one tick at a time from `from_s`, watching every turn episode. Returns [turn cells seen,
## episodes completed, problems].
func _watch(from_s: int, ticks: int) -> Array:
	game.run_ticks(from_s - game.state.clock.seconds)
	var sp := game.view.sim_layer.sprites
	var last: Dictionary = {}
	var ep: Dictionary = {} # id -> [facing before, feet, last cell]
	var seen := 0
	var done := 0
	var bad: Array[String] = []
	for i in ticks:
		game.run_ticks(1)
		var now := _views()
		for pid: int in now:
			var v: Array = now[pid]
			var c: Vector2i = v[0]
			var prev: Variant = last.get(pid)
			if c.y == SpritePeople.MODE_TURN:
				seen += 1
				if c.x < sp.turn_first or c.x >= sp.turn_first + sp.turn_times.size():
					bad.append("person %d: cell %d is not a turn cell" % [pid, c.x])
				if bool(v[3]):
					bad.append("person %d turns while moving" % pid)
				if not ep.has(pid):
					var pv: Array = prev if prev != null else []
					if pv.is_empty() or bool(pv[3]) or not ((pv[0] as Vector2i).y in [-1, SpritePeople.MODE_SETTLE]):
						bad.append("person %d: turn did not start from standing (%s)" % [pid, str(pv)])
					elif float(pv[2]) != float(v[2]):
						bad.append("person %d: turn drawn facing %s after standing facing %s" % [pid, v[2], pv[2]])
					ep[pid] = [float(v[2]), v[1], c.x]
				else:
					var e: Array = ep[pid]
					if c.x < int(e[2]):
						bad.append("person %d: turn stepped back %d -> %d" % [pid, e[2], c.x])
					if (v[1] as Vector2).distance_to(e[1]) > 0.01 or float(v[2]) != float(e[0]):
						bad.append("person %d: feet or facing changed during the turn" % pid)
					e[2] = c.x
			elif ep.has(pid):
				var e: Array = ep[pid]
				ep.erase(pid)
				done += 1
				if float(v[2]) != -float(e[0]):
					bad.append("person %d: after the turn faces %s (was %s)" % [pid, v[2], e[0]])
				if (v[1] as Vector2).distance_to(e[1]) > 1.5 * game.view.sim_layer.WALK_PX_PER_TICK + 0.01:
					bad.append("person %d: jumped after the turn" % pid)
				if int(e[2]) < sp.turn_first + sp.turn_times.size() - 2:
					bad.append("person %d: turn cut short at cell %d" % [pid, e[2]])
			last[pid] = v
	return [seen, done, bad]


func test_standing_reversals_in_rooms_play_the_turn() -> void:
	await _open(_turning_atlas())
	check(game.view.sim_layer.sprites.has_turn(), "turn installed (%s)" % game.view.sim_layer.sprites.turn_reason)
	var r: Array = await _watch(11 * 3600 + 30 * 60, 1800)
	check(int(r[0]) > 0, "people turn round on the spot (%d cells)" % r[0])
	check(int(r[1]) > 0, "and complete their turns (%d)" % r[1])
	var bad: Array = r[2]
	check(bad.is_empty(), "turns start from standing, keep feet and facing, play forwards and end facing the other way: %s" % ", ".join(bad.slice(0, 6)))


## James 8278100604 follow-up: at 30 fps the real game showed turns after walking in cut short. The room drawing
## stopped looking up where a walk began a fixed time after it began (long enough for sitting and lying down, but
## not for the settle plus a turn). No turn may be cut short or begin part-way, all afternoon.
func test_turns_after_walking_in_are_never_cut_short_in_the_afternoon() -> void:
	await _open(_turning_atlas())
	var r: Array = await _watch(13 * 3600 + 15 * 60, 5400)
	check(int(r[1]) > 0, "turns completed in the afternoon (%d)" % r[1])
	var bad: Array = r[2]
	check(bad.is_empty(), "every afternoon turn runs whole: %s" % ", ".join(bad.slice(0, 6)))


func test_the_simulation_is_identical_with_or_without_the_turn() -> void:
	var hashes: Array[String] = []
	for dir: String in [_turning_atlas(), B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", SETTLE)]:
		await _open(dir)
		game.run_ticks(11 * 3600 + 30 * 60 - game.state.clock.seconds)
		for i in 240:
			game.run_ticks(5)
			game.view.sim_layer.people_layout()
		hashes.append(SaveCodec.encode(game.state, 1, game.sim).sha256_text())
		game.queue_free()
		await wait_frames(2)
	check_eq(hashes[0], hashes[1], "identical simulation and save with or without the turn")


func test_a_set_without_a_turn_never_draws_one() -> void:
	await _open(B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", SETTLE))
	var r: Array = await _watch(11 * 3600 + 30 * 60, 600)
	check_eq(int(r[0]), 0, "no turn cells without a turn in the set")


## The founder keeps his own set: with one without a turn he never turns with the generic set's cells.
func test_the_founder_never_gets_a_turn_from_the_generic_set() -> void:
	GameController.founder_atlas_dir_override = B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "founder", SETTLE)
	await _open(_turning_atlas())
	var layer := game.view.sim_layer
	check(layer.founder_sprites != null and not layer.founder_sprites.has_turn(), "his own set, without a turn")
	game.run_ticks(8 * 3600 + 50 * 60 - game.state.clock.seconds)
	var turned := 0
	while game.state.clock.seconds < 10 * 3600:
		game.run_ticks(3)
		layer.people_layout()
		var f := game.sim.founder()
		check(f == null or not layer._turn.has(f.id), "no turn for the founder at %d" % game.state.clock.seconds)
		turned += layer._turn.size()
	await wait_frames(1)
	check(turned > 0, "others did turn meanwhile (%d)" % turned)


## James 8278100604 (pause/reload): a turn is drawn from the simulation alone, so pausing mid-turn holds the
## frame, and saving mid-turn then loading draws the same cell for the same person, and the turn carries on.
func test_pause_and_reload_mid_turn_draw_the_same_turn_frame() -> void:
	await _open(_turning_atlas())
	game.run_ticks(41400 - game.state.clock.seconds)
	var pid := -1
	var cell := Vector2i(-1, -1)
	for i in 3600:
		game.run_ticks(1)
		for id: int in _views():
			var v: Array = _views()[id]
			if (v[0] as Vector2i).y == SpritePeople.MODE_TURN and (v[0] as Vector2i).x > game.view.sim_layer.sprites.turn_first:
				pid = id
				cell = v[0]
				break
		if pid >= 0:
			break
	check(pid >= 0, "someone is part-way through a turn")
	if pid < 0:
		return
	for f in 5:
		await wait_frames(1)
		check_eq(_views()[pid][0], cell, "a paused game holds the turn frame")
	check(game.save_to_slot(1), "saved mid-turn")
	check(game.load_from_slot(1), "loaded")
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	var after: Dictionary = _views()
	check(after.has(pid), "the person is drawn after loading")
	if after.has(pid):
		check_eq(after[pid][0], cell, "the same turn frame after loading")
	game.run_ticks(1)
	var nxt: Vector2i = _views().get(pid, [Vector2i(-1, -1)])[0]
	check(nxt.y == SpritePeople.MODE_TURN and nxt.x >= cell.x, "the turn carries on after loading (%s)" % str(nxt))

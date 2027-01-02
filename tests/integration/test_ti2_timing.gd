## TI2 timing (Shano's beta 9 playtest via James 8273331650): at 1x the turn played in 0.57 s (to the
## doors) and 0.33 s (back), because it was timed by walking distance and the doors' opening. With the
## set's real duration (`times_s`), the turn to the doors plays at the motion's real pace at 1x
## (30 ticks a second), and the turn back starts as the car arrives (predicted from the car itself), so
## it is not squeezed into the doors' opening. Drawing only: the simulation and saves are identical.
## Synthetic atlases (the real ones are private). Created By Shane BlackbuRn
extends TestCase

const SETTLE := {"from": 3, "walk_m": [0.0, 0.3]}
## 6 cells over 1.6 s: 48 ticks at 1x
const PIVOT_T := {"walk_m": [0.0, 0.4, 0.8, 1.2, 1.6, 2.0], "times_s": [0.0, 0.32, 0.64, 0.96, 1.28, 1.6]}
const PIVOT_W := {"walk_m": [0.0, 0.4, 0.8, 1.2, 1.6, 2.0]}

var SAVE_DIR := TestCase.scratch("it_ti2t_saves")
var SETTINGS := TestCase.scratch("it_ti2t_settings.cfg")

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


func _open(pivot: Dictionary) -> void:
	if is_instance_valid(game):
		game.queue_free()
		await wait_frames(2)
	GameController.people_atlas_dir_override = B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "", SETTLE, pivot)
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


## Steps 08:00-08:40 one tick at a time. Returns [episodes, save hash]. An episode is one person's
## pivot: {"cells": [[tick, rel cell]...], "open": tick their car's doors were first seen OPEN at their
## floor while they pivoted (-1 if never), "moving": whether that car was moving 20 ticks before}.
func _run() -> Array:
	game.run_ticks(8 * 3600 - game.state.clock.seconds)
	var layer := game.view.sim_layer
	var sp: SpritePeople = layer.sprites
	var ep := {}
	var done: Array = []
	var car_pos := {} # lift id -> [pos history]
	while game.state.clock.seconds < 8 * 3600 + 40 * 60:
		game.run_ticks(1)
		layer.people_layout()
		var t := game.sim.now()
		for lid: int in game.sim.cars:
			var hist: Array = car_pos.get(lid, [])
			hist.append((game.sim.cars[lid] as LiftCar).pos)
			if hist.size() > 25:
				hist.pop_front()
			car_pos[lid] = hist
		var piv: Dictionary = layer._pivot
		# (an episode runs from a person's first pivot cell until they leave both the turn and the
		# queue, so a person already round when the doors open is still seen; -1 = not turned)
		var watch: Dictionary = {}
		for pid: int in piv:
			watch[pid] = true
		for pid: int in ep:
			if layer._queue_of.has(pid):
				watch[pid] = true
		for pid: int in watch:
			if not ep.has(pid):
				ep[pid] = {"cells": [], "open": -1, "moving": false}
			var e: Dictionary = ep[pid]
			(e.cells as Array).append([t, int(piv[pid]) - sp.pivot_first if piv.has(pid) else -1])
			if int(e.open) < 0 and layer._queue_of.has(pid):
				var key: Vector3i = layer._queue_of[pid]
				var car: LiftCar = game.sim.cars.get(key.x)
				if car != null and car.door == LiftCar.Door.OPEN and car.at_floor() and car.floor_index() == key.y:
					e.open = t
					var hist: Array = car_pos[key.x]
					e.moving = int(hist[0]) != int(hist[-1]) or hist.size() < 25
		for pid: int in ep.keys():
			if not watch.has(pid):
				done.append(ep[pid])
				ep.erase(pid)
	return [done, SaveCodec.encode(game.state, 1, game.sim).sha256_text()]


func _away_tick(e: Dictionary, last: int) -> int:
	for c: Array in e.cells:
		if int(c[1]) == last:
			return int(c[0])
	return -1


func test_the_turn_to_the_doors_plays_at_the_motions_real_pace() -> void:
	await _open(PIVOT_T)
	var r: Array = await _run()
	var last := PIVOT_T.walk_m.size() - 1
	var full := 0
	var short := 0
	for e: Dictionary in r[0]:
		var cells: Array = e.cells
		if int(cells[0][1]) != 0:
			continue
		var away := _away_tick(e, last)
		if away < 0:
			continue
		full += 1
		# 1.6 s at 1x = 48 ticks; the away cell is reached at the last time step (1.28 s = 38.4 ticks)
		if away - int(cells[0][0]) < 36:
			short += 1
	check(full > 0, "heads complete the turn (%d)" % full)
	check_eq(short, 0, "no turn to the doors is faster than the motion's real pace at 1x")


func test_the_turn_back_starts_as_the_car_arrives_not_when_the_doors_open() -> void:
	await _open(PIVOT_T)
	var r: Array = await _run()
	var last := PIVOT_T.walk_m.size() - 1
	var spans: Array[int] = []
	var late := 0
	for e: Dictionary in r[0]:
		if int(e.open) < 0 or not bool(e.moving):
			continue
		var away := _away_tick(e, last)
		if away < 0:
			continue
		# the first tick after facing the doors that the turn goes back, and the tick it is round
		var back := -1
		var round := -1
		for c: Array in e.cells:
			if int(c[0]) > away and back < 0 and int(c[1]) < last:
				back = int(c[0])
			if back >= 0 and int(c[1]) <= 0 and round < 0:
				round = int(c[0])
		if back < 0:
			continue
		spans.append(int(e.open) - back)
		if round < 0 or round > int(e.open) + 1:
			late += 1
	check(spans.size() > 0, "boarders whose car arrived seen turning back (%d)" % spans.size())
	spans.sort()
	var med := spans[spans.size() / 2] if spans.size() > 0 else 0
	check(med >= 30, "the turn back typically begins at least 1 s (30 ticks) before the doors are open (median %d)" % med)
	check(late <= spans.size() / 5, "and most are round by the time the doors are open (%d of %d late)" % [late, spans.size()])


func test_real_pace_timing_changes_neither_the_simulation_nor_the_save() -> void:
	await _open(PIVOT_T)
	var a: String = (await _run())[1]
	await _open(PIVOT_W)
	var b: String = (await _run())[1]
	check_eq(a, b, "identical save with and without the real-pace timing")

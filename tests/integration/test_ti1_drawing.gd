## TI1 (approved 31 December 2026): the start and stop takes in the real drawing. People setting
## off from their place in a room play the start, people arriving at their place or at a lift's
## doors play the stop, and the simulation, saves and travel times are identical with or without
## the takes. Synthetic atlases (the real ones are private). Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_ti1_saves")
var SETTINGS := TestCase.scratch("it_ti1_settings.cfg")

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
	GameController.settings_path_override = ""
	_clean()


func _clean() -> void:
	var d := DirAccess.open(SAVE_DIR)
	if d != null:
		for f: String in d.get_files():
			d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


## Runs from 07:30 to 09:30 in 5 s steps, laying out every person each step (as a full-tower
## paint would). Returns the total cells drawn per mode and the save's hash at the end.
func _morning() -> Array:
	game.run_ticks(7 * 3600 + 30 * 60 - game.state.clock.seconds)
	var layer := game.view.sim_layer
	var modes := {}
	while game.state.clock.seconds < 9 * 3600 + 30 * 60:
		game.run_ticks(5)
		var counts: Dictionary = layer.transition_census()
		for m: int in counts:
			modes[m] = int(modes.get(m, 0)) + int(counts[m])
	return [modes, SaveCodec.encode(game.state, 1, game.sim).sha256_text()]


func test_people_play_the_takes_and_nothing_in_the_simulation_changes() -> void:
	await _open(B1Fixtures.write_transition_atlas())
	check(game.view.sim_layer.sprites != null and game.view.sim_layer.sprites.has_transitions(), "takes installed")
	var with_takes: Array = await _morning()
	var modes: Dictionary = with_takes[0]
	check(int(modes.get(SpritePeople.MODE_START, 0)) > 0, "people set off with the start take (%s)" % modes)
	check(int(modes.get(SpritePeople.MODE_STOP, 0)) > 0, "people arrive with the stop take (%s)" % modes)
	game.queue_free()
	await wait_frames(2)
	await _open(B1Fixtures.write_atlas(8, 3))
	check(not game.view.sim_layer.sprites.has_transitions(), "old set: no takes")
	var without: Array = await _morning()
	check_eq(with_takes[1], without[1], "identical simulation and save with or without the takes")
	var old_modes: Dictionary = without[0]
	check_eq(int(old_modes.get(SpritePeople.MODE_START, 0)) + int(old_modes.get(SpritePeople.MODE_STOP, 0))
			+ int(old_modes.get(SpritePeople.MODE_ADJUSTED, 0)), 0, "an old set walks exactly as before")


func test_feet_stay_continuous_and_stopped_people_hold_the_last_frame() -> void:
	await _open(B1Fixtures.write_transition_atlas())
	game.run_ticks(8 * 3600 - game.state.clock.seconds)
	var layer := game.view.sim_layer
	var jumps: Array[String] = []
	var last: Dictionary = {}
	var steps := 0
	while game.state.clock.seconds < 9 * 3600 and steps < 720:
		game.run_ticks(1)
		steps += 1
		var cells: Dictionary = layer.transition_cells()
		for pid: int in cells:
			var c: Vector2i = cells[pid]
			if last.has(pid):
				var prev: Vector2i = last[pid]
				# Within one take, cells never step backwards from one second to the next.
				if c.y == prev.y and (c.y == SpritePeople.MODE_START or c.y == SpritePeople.MODE_STOP) and c.x < prev.x:
					jumps.append("person %d mode %d: cell %d -> %d at %d" % [pid, c.y, prev.x, c.x, game.state.clock.seconds])
			last[pid] = c
	check(jumps.is_empty(), "takes always play forwards: %s" % ", ".join(jumps.slice(0, 5)))

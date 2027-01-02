## U4c, James 8055239643: zoom-dependent drawing (detail levels at near, mid and far zoom) must
## never change the simulation or occupancy. The same saved tower, with shafts through occupied
## rooms, carried on for the same ticks while drawn at the camera's minimum, a middle and its
## maximum zoom, ends byte-identical to the same ticks run headless with nothing drawn.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_zoom_saves")
var SETTINGS := TestCase.scratch("it_zoom_settings.cfg")
var game: GameController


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
	for b in range(0, 54, 6):
		check(game.build_at("lobby", b, 0).is_ok(), "lobby at %d" % b)
	check(game.build_at("lift", 3, 0, 7).is_ok(), "edge lift")
	for f in range(1, 7):
		for spec: Array in [["cafe", 0], ["office", 6], ["apartment", 14], ["office", 26], ["office", 34], ["cafe", 42]]:
			check(game.build_at(spec[0], spec[1], f).is_ok(), "%s at %d floor %d" % [spec[0], spec[1], f])
	check(game.build_at("lift", 17, 0, 7).is_ok(), "a shaft through the flats")
	check(game.build_at("lift", 36, 0, 7).is_ok(), "a shaft through the offices")
	check(game.state.has_room_crossing(), "shafts pass through occupied rooms")
	game.close_all_modals()
	game.sim.stage_full_occupancy()
	game.run_ticks(game.sim.day_start(1) + 7 * 3600 + 1800 - game.state.clock.seconds)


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


## Loads `text` into the running game and carries on `chunks` × `ticks` ticks at `zoom`, drawing a
## frame after every chunk. Returns the save text at the end.
func _drawn_run(text: String, zoom: float, chunks: int, ticks: int) -> String:
	var res := SaveCodec.decode(text, game.rules)
	check(res.ok, "loads: %s" % res.error)
	game._begin_play(res.state, res.sim)
	game.set_speed(SimClock.Speed.PAUSED)
	game.camera.set_zoom_level(zoom)
	game.camera.zoom = Vector2.ONE * zoom
	game.camera.centre_on(Vector2(24 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.0))
	await wait_frames(2)
	for i in chunks:
		game.run_ticks(ticks)
		await wait_frames(1)
	return SaveCodec.encode(game.state, 1, game.sim)


func test_drawing_at_any_zoom_never_changes_the_simulation() -> void:
	var text := SaveCodec.encode(game.state, 1, game.sim)
	var chunks := 40
	var ticks := 90 # an hour of the morning rush, a frame drawn every 90 ticks
	var ref := SaveCodec.decode(text, game.rules)
	ref.sim.run(chunks * ticks)
	var expected := SaveCodec.encode(ref.state, 1, ref.sim)
	for zoom: float in [CameraController.MIN_ZOOM, 1.0, CameraController.MAX_ZOOM]:
		var got: String = await _drawn_run(text, zoom, chunks, ticks)
		check(got == expected, "drawn at zoom %.2f: identical to the headless run" % zoom)
		check(game.view.sim_layer.drawn_cars > 0, "and the lifts were drawn at zoom %.2f" % zoom)

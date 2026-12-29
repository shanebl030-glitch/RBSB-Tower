## FS1 (PR #3 decision 8135797501): Shano's own sprite set. It is used for the one founder only,
## never for an ordinary person; without it he falls back to his Classic figure (never a generic
## sprite), and the atlases change nothing in the simulation or saves. The real atlases are
## private files; these tests use synthetic ones. Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_founder_sprite_saves")
var SETTINGS := TestCase.scratch("it_founder_sprite_settings.cfg")

var game: GameController


func before_each() -> void:
	_clean()
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	GameController.people_atlas_dir_override = B1Fixtures.write_atlas(8, 3)


func _open(founder_dir: String, makehuman: bool) -> void:
	GameController.founder_atlas_dir_override = founder_dir
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)
	game.settings.people_style = SettingsStore.PEOPLE_MAKEHUMAN if makehuman else SettingsStore.PEOPLE_CLASSIC
	game._apply_settings()
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.sim.stage_full_occupancy()
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.position = Vector2(18 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.5)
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


## Steps the morning he arrives (08:55-09:45) in 15 s ticks, drawing a frame each time.
## Returns [frames with him drawn as his sprite, frames with him drawn Classic, frames where the
## founder sprite count was wrong, frames he was drawn on his way in (not seated), of those the
## frames he was drawn Classic, of those the frames he was drawn with his own sprite, frames he was
## drawn riding in a lift car].
func _watch_arrival() -> Array:
	game.run_ticks(8 * 3600 + 55 * 60 - game.state.clock.seconds)
	var as_sprite := 0
	var as_classic := 0
	var wrong: Array[String] = []
	var travelling := 0
	var travelling_classic := 0
	var travelling_sprite := 0
	var riding := 0
	var layer := game.view.sim_layer
	while game.state.clock.seconds < 9 * 3600 + 45 * 60:
		game.run_ticks(15)
		await wait_frames(1)
		var f := game.sim.founder()
		var shown := f != null and layer.drawn_ids.has(f.id)
		if layer.drawn_founder_sprites > 1 or (layer.drawn_founder_sprites == 1 and not shown):
			wrong.append("t=%d: %d founder sprites, founder drawn: %s" % [game.state.clock.seconds, layer.drawn_founder_sprites, shown])
		as_sprite += layer.drawn_founder_sprites
		as_classic += layer.drawn_founder_classic
		# M1: he may ride a lift to his desk. Riders are drawn by the car painter (in their slots,
		# for everyone, never as sprites), so only walking and climbing frames are his own figure's.
		if shown and f.state == Person.State.RIDING:
			riding += 1
		elif shown and f.state != Person.State.IN_ROOM:
			travelling += 1
			travelling_classic += layer.drawn_founder_classic
			travelling_sprite += layer.drawn_founder_sprites
	return [as_sprite, as_classic, wrong, travelling, travelling_classic, travelling_sprite, riding]


func test_makehuman_style_draws_shano_with_his_own_sprites_and_nobody_else() -> void:
	await _open(B1Fixtures.write_atlas(8, 3, [48, 96, 192], "founder"), true)
	check(game.view.sim_layer.founder_sprites != null, "his atlas is installed")
	var r := await _watch_arrival()
	check(int(r[0]) > 0, "walking in, he is drawn with his own sprites (%d frames)" % r[0])
	check(int(r[3]) > 0, "he was seen walking in (%d frames)" % r[3])
	check_eq(int(r[5]), int(r[3]), "every frame on his way in uses his own sprite")
	check((r[2] as Array).is_empty(), "never more than one founder sprite, and only while he is drawn: %s" % [r[2]])
	check(game.view.sim_layer.drawn_sprites > 0, "ordinary people still use the generic sprites")
	check(game.sim.founder() != null, "he arrived")


func test_without_his_atlas_he_falls_back_to_his_classic_figure_not_a_generic_sprite() -> void:
	await _open("user://no_founder_atlas_here", true)
	check(game.view.sim_layer.founder_sprites == null, "not installed")
	var r := await _watch_arrival()
	check_eq(int(r[0]), 0, "no founder sprite")
	check(int(r[3]) > 0, "he was seen walking in (%d frames)" % r[3])
	check_eq(int(r[4]), int(r[3]), "every frame on his way in shows his Classic figure, never a generic sprite")
	check(game.view.sim_layer.drawn_sprites > 0, "ordinary people are still sprites")


func test_classic_style_never_uses_his_sprites() -> void:
	await _open(B1Fixtures.write_atlas(8, 3, [48, 96, 192], "founder"), false)
	var r := await _watch_arrival()
	check_eq(int(r[0]), 0, "Classic style: no founder sprite")
	check_eq(game.view.sim_layer.drawn_sprites, 0, "Classic style: no sprites at all")


func test_his_atlas_changes_nothing_in_the_simulation_or_saves() -> void:
	await _open(B1Fixtures.write_atlas(8, 3, [48, 96, 192], "founder"), true)
	await _watch_arrival()
	var with_atlas := SaveCodec.encode(game.state, 1, game.sim)
	game.queue_free()
	await wait_frames(2)
	await _open("user://no_founder_atlas_here", true)
	await _watch_arrival()
	check_eq(SaveCodec.encode(game.state, 1, game.sim).sha256_text(), with_atlas.sha256_text(), "identical save with or without his atlas")

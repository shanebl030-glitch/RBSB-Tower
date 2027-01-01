## TI2-F (founder's own pivot, approved by Shano 1 January 2027): when the founder's own set carries a
## pivot table he turns to face the doors at the head of a lift queue exactly like everyone else, but
## with HIS set's pivot cells, never the generic set's. An older founder set without a pivot keeps him in
## profile even when the generic set has one. The simulation and saves are identical either way.
## Synthetic atlases (his real set is private, G5). Created By Shane BlackbuRn
extends TestCase

const SETTLE := {"from": 3, "walk_m": [0.0, 0.3]}
const GENERIC_PIVOT := {"walk_m": [0.0, 0.4, 0.8, 1.2, 1.6, 2.0]}
## his own, deliberately different length (4 cells), so a cell index shows whose table drew him
const FOUNDER_PIVOT := {"walk_m": [0.0, 0.5, 1.0, 1.5]}

var SAVE_DIR := TestCase.scratch("it_ti2f_saves")
var SETTINGS := TestCase.scratch("it_ti2f_settings.cfg")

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


func _open(generic_pivot: bool, founder_pivot: bool) -> void:
	if is_instance_valid(game):
		game.queue_free()
		await wait_frames(2)
	GameController.people_atlas_dir_override = B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192], "",
			SETTLE, GENERIC_PIVOT if generic_pivot else null)
	GameController.founder_atlas_dir_override = B1Fixtures.write_transition_atlas(8, 6, 5, 8, null, [48, 96, 192],
			"founder", SETTLE, FOUNDER_PIVOT if founder_pivot else null)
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


## Steps his working day one tick at a time. Returns [samples, save hash]; a sample is
## [tick, his drawn cell, his queue place (-1 when not queued), whether he is crossing into a car].
func _day() -> Array:
	game.run_ticks(7 * 3600 - game.state.clock.seconds)
	var layer := game.view.sim_layer
	var out: Array = []
	while game.state.clock.seconds < 18 * 3600:
		game.run_ticks(1)
		layer.people_layout()
		var f := game.sim.founder()
		var place := -1.0
		var crossing := false
		if f != null:
			place = float((layer._last_places as Dictionary).get(f.id, -1.0))
			for lid: int in game.sim.cars:
				var car: LiftCar = game.sim.cars[lid]
				if car.step > 0 and car.crossing == f.id:
					crossing = true
		out.append([game.sim.now(), layer.founder_cell(), place, crossing])
	return [out, SaveCodec.encode(game.state, 1, game.sim).sha256_text()]


func test_the_founder_turns_at_a_queue_head_with_his_own_pivot_cells() -> void:
	await _open(true, true)
	var his: SpritePeople = game.view.sim_layer.founder_sprites
	check(his != null and his.has_pivot(), "his set carries its pivot")
	var first := his.pivot_first
	var r: Array = _day()
	var turned := 0
	var bad: Array[String] = []
	for s: Array in r[0]:
		var c: Vector2i = s[1]
		if c.y != SpritePeople.MODE_PIVOT:
			continue
		turned += 1
		if c.x < first or c.x >= first + FOUNDER_PIVOT.walk_m.size():
			bad.append("tick %d: cell %d outside his pivot %d..%d" % [s[0], c.x, first, first + 3])
		var place: float = s[2]
		if not bool(s[3]) and not (place >= 0.0 and place < 0.001):
			bad.append("tick %d: turned while not at a queue head or boarding (place %.3f)" % [s[0], place])
	check(turned > 0, "he turns at least once over his day (%d pivot frames)" % turned)
	check_eq(bad.slice(0, 5), [], "only his own pivot cells, only at a queue head or boarding (%d bad)" % bad.size())


func test_an_older_founder_set_without_a_pivot_keeps_him_in_profile() -> void:
	await _open(true, false)
	check(not game.view.sim_layer.founder_sprites.has_pivot(), "his old set has no pivot")
	check(game.view.sim_layer.sprites.has_pivot(), "the generic set does")
	var turned := 0
	for s: Array in _day()[0]:
		if (s[1] as Vector2i).y == SpritePeople.MODE_PIVOT:
			turned += 1
	check_eq(turned, 0, "never drawn turning from someone else's pivot")


func test_his_pivot_changes_neither_the_simulation_nor_the_save() -> void:
	await _open(true, true)
	var with_pivot: String = _day()[1]
	await _open(true, false)
	var without: String = _day()[1]
	check_eq(with_pivot, without, "identical save after his day with and without his pivot")

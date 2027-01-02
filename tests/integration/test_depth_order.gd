## Interior depth stage 1 (docs/INTERIOR-DEPTH-STAGED-PROPOSAL.md): the written layer-order contract,
## checked in the real game for every room type at day, dusk and night and at 100/200/300 % zoom, and
## shown to catch each kind of break (a layer moved over the people, a room drawn in the wrong layer,
## structure painted over a room's people, opaque dimming). Drawing only. Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("depth_order_saves")
var SETTINGS := TestCase.scratch("depth_order_settings.cfg")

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


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.settings_path_override = ""


## Every room type the game can build, plus a flight through rooms (interior stairs).
func _every_room_type() -> void:
	game.state.balance = 10_000_000
	check_eq(DemoTowers.people_tower(Callable(game, "build_at")), "", "the people tower stands")
	check(game.build_at("lobby", 4, 0).is_ok(), "a lobby at bay 4")
	for f in [1, 2]:
		var o := game.build_at("office", 4, f)
		check(o.is_ok(), "office at bay 4 floor %d: %s" % [f, o.message])
	var mo := game.build_at("manager_office", 4, 3)
	check(mo.is_ok(), "a Manager's Office on floor 3: %s" % mo.message)
	var fl := game.build_at("stairs", 4, 2)
	check(fl.is_ok(), "a flight through an office and his office: %s" % fl.message)
	game.sim.stage_full_occupancy()
	await wait_frames(2)


func _types_built() -> Array[String]:
	var out: Array[String] = []
	for r: RoomInstance in game.state.rooms():
		if not out.has(r.type_id):
			out.append(r.type_id)
	return out


func _at(day: int, hour: float) -> void:
	game.run_ticks(game.sim.day_start(day) + int(hour * 3600.0) - game.state.clock.seconds)
	game.view.refresh_lighting()
	await wait_frames(1)


func test_every_room_type_keeps_the_layer_order_contract_day_dusk_and_night() -> void:
	await _every_room_type()
	var types := _types_built()
	for t: String in game.state.rules.type_ids():
		check(types.has(t), "the audit scene has a %s" % t)
	var rec := ArtMesh.new()
	game.view.structure._paint(rec)
	check(rec.verts.size() >= 300, "the structure audit has real geometry to check (%d vertices)" % rec.verts.size())
	var times := {"day 12:00": 12.0, "dusk 18:40": 18.67, "night 23:00": 23.0, "dawn 06:20": 30.33}
	for label: String in times:
		await _at(2, times[label])
		if label.begins_with("night"):
			check(not game.view.lighting.dark_rects().is_empty(), "night: some rooms are dimmed (the dimming is exercised)")
			check(not game.view.night_glass.night_windows().is_empty(), "night: the flats' windows are dark (the glass is exercised)")
		for z: float in [1.0, 2.0, 3.0]:
			game.camera.set_zoom_level(z)
			await wait_frames(1)
			var faults := DepthOrder.audit(game.view)
			check(faults.is_empty(), "%s at %d %%: no layer-order faults %s" % [label, int(z * 100), faults])


func test_the_contract_lists_every_layer_of_the_view_in_drawing_order() -> void:
	var names := DepthOrder.band_names(game.view)
	# Stage 3 integration: the 2.5D interiors' bands (empty in Classic) sit between the night glass and the People
	# band: seated people in the back rows, the rooms' middle layer, seated people in the front rows, and the rooms'
	# front layer; then everyone walking or standing, in front of all of it.
	check_eq(names, ["Ground", "Rooms", "Shafts", "NightGlass", "PeopleBack", "RoomsMid", "PeopleFront", "RoomsFront",
			"People", "Lighting", "Structure", "Effects", "PeopleMarks", "PlacementPreview", "ShaftHandles"], "bands, back to front")
	check_eq(DepthOrder.people_band(), 8, "people are band 8 (0-based), above the windows and the rooms' depth layers, below the dimming")


func test_a_layer_moved_over_the_people_is_caught() -> void:
	await _every_room_type()
	await _at(2, 23.0)
	check(DepthOrder.audit(game.view).is_empty(), "clean before the break")
	game.view.move_child(game.view.night_glass, game.view.sim_layer.get_index())
	var faults := DepthOrder.audit(game.view)
	check(not faults.is_empty() and str(faults).contains("NightGlass"), "night glass over the people is reported: %s" % faults)


func test_a_room_drawn_in_the_wrong_layer_is_caught() -> void:
	await _every_room_type()
	var flat: RoomInstance = null
	for r: RoomInstance in game.state.rooms():
		if r.type_id == "apartment":
			flat = r
			break
	var v := game.view.visual(flat.id)
	v.reparent(game.view.shafts_root)
	var faults := DepthOrder.audit(game.view)
	check(str(faults).contains("Room%d" % flat.id), "a flat drawn with the shafts is reported: %s" % faults)


func test_opaque_geometry_over_a_rooms_people_is_caught() -> void:
	var zone := Rect2(100, -60, 80, 60)
	var over := PackedVector2Array([Vector2(120, -40), Vector2(150, -40), Vector2(130, -10)])
	var edge := PackedVector2Array([Vector2(96, -60), Vector2(100, -60), Vector2(96, 0)])
	var faint := PackedColorArray([Color(0, 0, 0, 0.3), Color(0, 0, 0, 0.3), Color(0, 0, 0, 0.3)])
	var solid := PackedColorArray([Color.BLACK, Color.BLACK, Color.BLACK])
	check(DepthOrder.covers(over, solid, [zone]), "a solid triangle inside a room's people zone covers them")
	check(not DepthOrder.covers(over, faint, [zone]), "a faint (translucent) one does not")
	check(not DepthOrder.covers(edge, solid, [zone]), "a column that stops at the people zone's edge does not cover them")


func test_opaque_dimming_is_caught() -> void:
	await _every_room_type()
	await _at(2, 23.0)
	var some_id: int = game.state.rooms()[0].id
	check(DepthOrder.audit(game.view).is_empty(), "clean before the break")
	game.view.lighting._darkness[some_id] = 1.0
	var faults := DepthOrder.audit(game.view)
	check(str(faults).contains("dimming"), "a room dimmed to black is reported: %s" % faults)

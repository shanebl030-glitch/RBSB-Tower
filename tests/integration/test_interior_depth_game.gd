## Stage 3 integration (James 8302881646): the 2.5D interiors in the real game. The Interiors setting switches
## every office, café, flat and Manager's Office between Classic and depth A/B (lobbies, stairs and shafts stay
## Classic); the layer-order contract holds in every style at day, dusk and night and at 100/200/300 %; seated
## people sit at their furniture's anchor in their row's slice; walkers stay on the walk line; Classic draws
## exactly as before; switching styles and removing rooms leaks no nodes; saves are untouched. Drawing only.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("interior_depth_saves")
var SETTINGS := TestCase.scratch("interior_depth_settings.cfg")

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
	DirAccess.remove_absolute(SETTINGS)


func _tower() -> void:
	game.state.balance = 10_000_000
	check_eq(DemoTowers.people_tower(Callable(game, "build_at")), "", "the people tower stands")
	check(game.build_at("lobby", 4, 0).is_ok(), "a lobby at bay 4")
	for f in [1, 2]:
		check(game.build_at("office", 4, f).is_ok(), "office at bay 4 floor %d" % f)
	check(game.build_at("manager_office", 4, 3).is_ok(), "a Manager's Office on floor 3")
	check(game.build_at("stairs", 4, 2).is_ok(), "a flight through an office and his office")
	game.sim.stage_full_occupancy()
	await wait_frames(2)


func _at(day: int, hour: float) -> void:
	game.run_ticks(game.sim.day_start(day) + int(hour * 3600.0) - game.state.clock.seconds)
	game.view.refresh_lighting()
	await wait_frames(2)


func _style(s: String) -> void:
	game.settings.choose_interior_style(s)
	game._apply_settings()
	await wait_frames(2)


func test_the_setting_switches_depth_rooms_and_leaves_lobbies_stairs_and_shafts_classic() -> void:
	await _tower()
	check_eq(game.view.interior_style, InteriorDepth.STYLE_CLASSIC, "a test run starts Classic")
	for st: String in [InteriorDepth.STYLE_B, InteriorDepth.STYLE_A, InteriorDepth.STYLE_CLASSIC]:
		await _style(st)
		check_eq(game.view.sim_layer.interior_style, st, "%s reaches the people layer" % st)
		var depth_rooms := 0
		for r: RoomInstance in game.state.rooms():
			var v := game.view.visual(r.id)
			var want := st != InteriorDepth.STYLE_CLASSIC and RoomVisual.DEPTH_TYPES.has(r.type_id)
			check_eq(v.uses_depth(), want, "%s: %s Room%d drawn in depth: %s" % [st, r.type_id, r.id, want])
			if want:
				depth_rooms += 1
				check(v.depth_mesh(InteriorDepth.LAYER_BACK) != null, "%s Room%d has its back layer" % [r.type_id, r.id])
				for sl: RoomVisual.DepthSlice in v.depth_slices:
					check(sl.visible, "%s Room%d's slice layers show" % [r.type_id, r.id])
			elif not v.depth_slices.is_empty():
				for sl: RoomVisual.DepthSlice in v.depth_slices:
					check(not sl.visible, "Classic: %s Room%d's slice layers are hidden" % [r.type_id, r.id])
		if st != InteriorDepth.STYLE_CLASSIC:
			check(depth_rooms >= 8, "%s: every office, café, flat and the Manager's Office are drawn in depth (%d)" % [st, depth_rooms])
	check(game.settings.interior_style_chosen, "the player's pick is kept")


func test_every_style_keeps_the_layer_order_contract_day_dusk_and_night_at_every_zoom() -> void:
	await _tower()
	for st: String in InteriorDepth.STYLES:
		await _style(st)
		for hour: float in [12.0, 18.67, 23.0]:
			await _at(2, hour)
			if st != InteriorDepth.STYLE_CLASSIC and hour == 23.0:
				# The night shows through every depth room's back-wall windows, offices and cafés included.
				var in_offices := 0
				for w: Rect2 in game.view.night_glass.night_windows():
					for r: RoomInstance in game.state.rooms():
						if r.type_id in ["office", "cafe"] and WorldGrid.room_rect(r.bay, r.floor_index, r.width).encloses(w):
							in_offices += 1
				check(in_offices > 0, "%s night: offices' and cafés' windows are dark too (%d)" % [st, in_offices])
			for z: float in [1.0, 2.0, 3.0]:
				game.camera.set_zoom_level(z)
				await wait_frames(1)
				var faults := DepthOrder.audit(game.view)
				check(faults.is_empty(), "%s at %.2f h, %d %%: no layer-order faults %s" % [st, hour, int(z * 100), faults])


## The seated people of the people layer this frame: id -> entry [id, feet, facing, moving, shade, sit, seat_h,
## lying, typing, slice, surface, mode, z, cover].
func _seated(view_rect: Rect2) -> Dictionary:
	var out := {}
	for e: Array in game.view.sim_layer._layout_entries(view_rect):
		if e.size() > 9 and not bool(e[3]) and float(e[5]) >= 1.0:
			out[int(e[0])] = e
	return out


func test_seated_people_sit_at_their_anchor_in_their_rows_slice() -> void:
	await _tower()
	await _style(InteriorDepth.STYLE_B)
	var world := Rect2(-100000, -100000, 200000, 200000)
	var checked := {"office": 0, "cafe": 0, "apartment": 0}
	for hour: float in [10.5, 12.6, 20.5, 2.0]:
		await _at(2 if hour > 3.0 else 3, hour)
		for pid: int in _seated(world):
			var e: Array = _seated(world)[pid]
			var p: Person = game.sim.people[pid]
			var room := game.state.get_room(game.sim.place_of(p)) # a worker at lunch sits in the café
			if room == null or not checked.has(room.type_id):
				continue
			var z := float(e[12])
			check(z > 0.0, "person %d seated in a %s is in a row behind the walk line (z %.1f)" % [pid, room.type_id, z])
			var want := InteriorDepth.slice_of(room.type_id, z)
			check_eq(int(e[9]), want, "person %d (%s, z %.1f) is drawn in slice %d" % [pid, room.type_id, z, want])
			var rect := WorldGrid.room_rect(room.bay, room.floor_index, room.width)
			var feet: Vector2 = e[1]
			var sh := game.view.sim_layer.depth_shear
			# Feet on the floor at their row: the floor line raised by the row's depth, sheared with it.
			check(absf(feet.y - (rect.position.y + RoomArt.FLOOR_Y - InteriorDepth.RISE * z)) < 0.01,
					"person %d's feet are on the floor at their row (%.2f)" % [pid, feet.y])
			check(rect.grow(1.0).has_point(feet), "person %d sits inside their room" % pid)
			if e[7] == null:
				# Their seat is drawn where they sit: a seat anchor at the same x and depth.
				var anchors := DepthRoomArt.seat_anchors(room.type_id, rect.size, TowerView.seed_for(room), RoomLayout.for_room(game.state, room))
				var best := INF
				for a: Dictionary in anchors:
					if is_equal_approx(float(a["z"]), z):
						best = minf(best, absf(rect.position.x + float(a["x"]) + sh * z - feet.x))
				check(best < 0.6, "person %d (%s) sits on a drawn seat (%.2f px off)" % [pid, room.type_id, best])
			checked[room.type_id] += 1
	for t: String in checked:
		check(checked[t] > 0, "some %s sitters were checked (%d)" % [t, checked[t]])


func test_walkers_stay_on_the_walk_line_in_the_front_band() -> void:
	await _tower()
	await _style(InteriorDepth.STYLE_B)
	var world := Rect2(-100000, -100000, 200000, 200000)
	var moving := 0
	for minute in range(0, 240, 4):
		await _at(2, 7.0 + minute / 60.0)
		for e: Array in game.view.sim_layer._layout_entries(world):
			if e.size() > 9 and bool(e[3]):
				moving += 1
				check_eq(int(e[9]), InteriorDepth.SLICE_WALK, "person %d walking in a room is on the People band" % e[0])
	check(moving > 0, "some people were walking in rooms (%d)" % moving)


func test_classic_draws_exactly_as_before() -> void:
	await _tower()
	await _at(2, 12.6)
	var world := Rect2(-100000, -100000, 200000, 200000)
	var before: Array = game.view.sim_layer._layout_entries(world)
	var meshes := {}
	for r: RoomInstance in game.state.rooms():
		meshes[r.id] = game.view.visual(r.id).depth_mesh(InteriorDepth.LAYER_BACK)
	for e: Array in before:
		check(e.size() <= 9, "Classic entries carry no depth (person %d)" % e[0])
	for id: int in meshes:
		check(meshes[id] == null, "Classic Room%d builds no depth layer" % id)
	await _style(InteriorDepth.STYLE_B)
	await _style(InteriorDepth.STYLE_CLASSIC)
	check_eq(str(game.view.sim_layer._layout_entries(world)), str(before), "back to Classic: the same people, in the same places")
	check(game.view.sim_layer.slice_mesh(InteriorDepth.SLICE_BACK) == null and game.view.sim_layer.slice_mesh(InteriorDepth.SLICE_FRONT) == null,
			"Classic: the people slices are empty")


func test_style_toggles_and_removed_rooms_leak_no_nodes_and_saves_are_untouched() -> void:
	await _tower()
	var base := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	for i in 6:
		await _style(InteriorDepth.STYLES[(i + 1) % 3])
	await _style(InteriorDepth.STYLE_CLASSIC)
	check_eq(Performance.get_monitor(Performance.OBJECT_NODE_COUNT), base, "style toggles add no nodes")
	await _style(InteriorDepth.STYLE_B)
	var mid := game.view.rooms_mid.get_child_count()
	var gone := false
	for r: RoomInstance in game.state.rooms():
		if r.type_id in ["office", "cafe", "apartment"] and game.demolish_room(r.id).is_ok():
			gone = true
			break
	check(gone, "a depth room with nothing depending on it is demolished")
	await wait_frames(3)
	check_eq(game.view.rooms_mid.get_child_count(), mid - 1, "its middle layer went with it")
	check(DepthOrder.audit(game.view).is_empty(), "the audit is clean after the removal: %s" % [DepthOrder.audit(game.view)])
	var a := SaveCodec.encode(game.state, 1, game.sim)
	await _style(InteriorDepth.STYLE_CLASSIC)
	check_eq(SaveCodec.encode(game.state, 1, game.sim), a, "the save is the same in every interiors style")

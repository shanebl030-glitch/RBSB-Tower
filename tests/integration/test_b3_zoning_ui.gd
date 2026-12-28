## B3.3 in the real game scene: the lift inspector lists every floor the shaft spans as a toggle
## ("stops here"). A real click on a floor passes it, or serves it again, as one undoable step that
## costs nothing. Floors the shaft always stops at (its ends and the ground floor) and floors whose
## loss would cut rooms off cannot be switched off: those toggles are disabled and say why. The
## shaft draws a mark at every floor it passes. The controls fit the inspector at the smallest
## window and take a click held across a live refresh.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("b33_saves")
var SETTINGS := TestCase.scratch("b33_settings.cfg")

var game: GameController
var _size_before: Vector2i


func before_each() -> void:
	_clean()
	_size_before = tree.root.size
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	tree.root.size = _size_before
	tree.root.content_scale_factor = 1.0
	GameController.save_dir_override = ""
	GameController.settings_path_override = ""
	_clean()


func _clean() -> void:
	var d := DirAccess.open(SAVE_DIR)
	if d != null:
		for f: String in d.get_files():
			d.remove(f)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)


# --- helpers ------------------------------------------------------------------------------------

func _push(e: InputEvent) -> void:
	tree.root.push_input(e, true)


func _mouse_button(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = pos
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	if pressed:
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	_push(e)


func _motion(to: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = to
	_push(m)


func _click(pos: Vector2) -> void:
	_motion(pos)
	_mouse_button(pos, true)
	_mouse_button(pos, false)


func _key(code: Key, ctrl: bool = false) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.ctrl_pressed = ctrl
		e.pressed = pressed
		_push(e)


func _set_window(size: Vector2i) -> void:
	tree.root.size = size
	game.settings.ui_scale = 1.0
	game._apply_settings()
	await wait_frames(4)


## Lobbies over bays 0–41, shafts A (bays 9–11) and B (bays 33–35) from G to floor 3, and offices
## across bays 0–39 on floors 1–3: every floor is one walk joining both shafts.
func _tower() -> void:
	var b := game.find_child("NewGameButton", true, false) as Button
	check(b != null, "main menu has New Game")
	_click(b.get_global_rect().get_center())
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(3)
	await _set_window(Vector2i(1600, 900))
	game.close_all_modals()
	for bay in range(0, 42, 6):
		check(game.build_at("lobby", bay, 0).is_ok(), "lobby %d" % bay)
	check(game.build_at("lift", 9, 0, 4).is_ok(), "shaft A")
	check(game.build_at("lift", 33, 0, 4).is_ok(), "shaft B")
	for f in range(1, 4):
		for bay in range(0, 40, 8):
			var r := game.build_at("office", bay, f)
			check(r.is_ok(), "office %d/%d: %s" % [bay, f, r.message])
	game.history.clear()
	game.camera.set_zoom_level(0.6)
	game.camera.zoom = Vector2.ONE * 0.6
	game.camera.centre_on(Vector2(20 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.0))
	await wait_frames(3)


func _a() -> RoomInstance:
	return game.state.shaft_at(9, 0)


func _b() -> RoomInstance:
	return game.state.shaft_at(33, 0)


func _select(room: RoomInstance) -> void:
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = room.id
	game._show_selected_info()
	await wait_frames(2)


## Scrolls the inspector column to the control, as a player would with the wheel.
func _scroll_to(b: Control) -> void:
	game.hud.info_scroll.ensure_control_visible(b)
	await wait_frames(2)
	var view := game.hud.info_scroll.get_global_rect()
	check(view.encloses(b.get_global_rect()), "%s is on screen after scrolling" % b.name)


func _press(b: Button) -> void:
	await _scroll_to(b)
	_click(b.get_global_rect().get_center())
	await wait_frames(2)


func _press_across_refresh(b: Button, hold_ms: int = 350) -> void:
	await _scroll_to(b)
	var p := b.get_global_rect().get_center()
	_motion(p)
	_mouse_button(p, true)
	await tree.create_timer(hold_ms / 1000.0).timeout
	game._show_selected_info()
	await wait_frames(1)
	_mouse_button(p, false)
	await wait_frames(2)


# --- tests --------------------------------------------------------------------------------------

func test_the_lift_inspector_has_one_stop_toggle_per_floor() -> void:
	await _tower()
	await _select(_a())
	var buttons := game.hud.floor_service_buttons()
	check_eq(buttons.keys().size(), 4, "G to 3: four floors")
	for f in range(0, 4):
		var b: Button = buttons.get(f)
		check(b != null and b.is_visible_in_tree(), "floor %d has a toggle" % f)
		if b != null:
			check(b.button_pressed, "floor %d: the lift stops there" % f)
			check(b.text.contains(Floors.label(f)), "labelled %s: %s" % [Floors.label(f), b.text])
	for f: int in [0, 3]:
		var b: Button = buttons[f]
		check(b.disabled, "floor %d is always served" % f)
		check(HoverTip.hint_of(b).contains("always stops"), "and says why: %s" % HoverTip.hint_of(b))
	check(not buttons[1].disabled and not buttons[2].disabled, "floors 1 and 2 can be passed")


func test_a_click_passes_a_floor_for_free_and_undo_serves_it_again() -> void:
	await _tower()
	await _select(_a())
	var money := game.state.balance
	await _press(game.hud.floor_service_buttons()[2])
	check_eq(game.state.get_room(_a().id).skip, PackedInt32Array([2]), "A passes floor 2")
	check_eq(game.state.balance, money, "free")
	var b2: Button = game.hud.floor_service_buttons()[2]
	check(not b2.button_pressed, "the toggle shows it is passed")
	check(game.hud.info_text().contains("Passes floor 2 without stopping"), "the inspector says so: %s" % game.hud.info_text())
	check(game.history.can_undo(), "one undoable step")
	_key(KEY_Z, true)
	await wait_frames(2)
	check_eq(game.state.get_room(_a().id).skip.size(), 0, "undo: it stops at floor 2 again")
	check(game.hud.floor_service_buttons()[2].button_pressed, "and the toggle shows it")
	_key(KEY_Y, true)
	await wait_frames(2)
	check_eq(game.state.get_room(_a().id).skip, PackedInt32Array([2]), "redo")
	await _press(game.hud.floor_service_buttons()[2])
	check_eq(game.state.get_room(_a().id).skip.size(), 0, "a second click serves it again")
	check(game.state.verify_integrity().is_empty(), "integrity")


func test_a_floor_only_this_shaft_reaches_cannot_be_passed_and_says_why() -> void:
	await _tower()
	check(game.set_floor_service(_a().id, 2, false).is_ok(), "A passes floor 2")
	await _select(_b())
	var b: Button = game.hud.floor_service_buttons()[2]
	check(b.disabled, "B's floor 2 is now the only way there")
	check(HoverTip.hint_of(b).contains("cut off"), "the toggle says why: %s" % HoverTip.hint_of(b))
	check(game.hud.floor_service_reason_text().contains("cut off"), "and so does the inspector: %s" % game.hud.floor_service_reason_text())
	var unchanged := JSON.stringify(SaveCodec.state_to_dict(game.state))
	await _press(b)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state)), unchanged, "a disabled toggle changes nothing")


func test_floor_toggles_take_a_real_click_held_across_a_live_refresh() -> void:
	await _tower()
	for running: bool in [false, true]:
		game.set_speed(SimClock.Speed.NORMAL if running else SimClock.Speed.PAUSED)
		await _select(_a())
		var b: Button = game.hud.floor_service_buttons()[1]
		var serve := not game.state.get_room(_a().id).stops_at(1)
		await _press_across_refresh(b)
		check_eq(game.state.get_room(_a().id).stops_at(1), serve, "%s: the held click switched floor 1" % ("running" if running else "paused"))
	game.set_speed(SimClock.Speed.PAUSED)


func test_the_toggles_fit_the_inspector_at_the_smallest_window() -> void:
	await _tower()
	await _set_window(Vector2i(1024, 720))
	await _select(_a())
	var col := game.hud.right_column.get_global_rect()
	for b: Button in game.hud.floor_service_buttons().values():
		check(game.hud.right_column.is_ancestor_of(b), "inside the inspector column (scrolls with it)")
		var r := b.get_global_rect()
		check(r.position.x >= col.position.x - 0.5 and r.end.x <= col.end.x + 0.5, "within its width: %s in %s" % [r, col])
		check(r.size.x >= 24.0 and r.size.y >= 24.0, "big enough to click: %s" % r.size)


func test_a_shaft_marks_the_floors_it_passes() -> void:
	await _tower()
	check(game.set_floor_service(_a().id, 1, false).is_ok() and game.set_floor_service(_a().id, 2, false).is_ok(), "A passes 1 and 2")
	await wait_frames(2)
	var marks := game.view.skipped_floor_marks()
	var a_marks: Array = marks.get(_a().id, [])
	check_eq(a_marks.size(), 2, "two marks on A")
	check(not marks.has(_b().id), "none on B")
	for m: Variant in a_marks:
		var rect: Rect2 = m
		var shaft_rect := WorldGrid.room_rect(_a().bay, _a().floor_index, _a().width, _a().height)
		check(shaft_rect.encloses(rect), "inside the shaft: %s in %s" % [rect, shaft_rect])
	check(game.set_floor_service(_a().id, 1, true).is_ok(), "serve 1 again")
	await wait_frames(2)
	check_eq((game.view.skipped_floor_marks().get(_a().id, []) as Array).size(), 1, "one mark left")


func test_help_explains_lift_floors() -> void:
	await _tower()
	game.open_help()
	await wait_frames(2)
	var help := game.find_child("HelpDialog", true, false)
	check(help != null, "Help is open")
	var texts: Array[String] = []
	if help != null:
		for l: Node in help.find_children("*", "Label", true, false):
			texts.append((l as Label).text)
	var at := texts.find("Lift floors (zoning)")
	check(at >= 0, "Help has a 'Lift floors (zoning)' row")
	if at >= 0 and at + 1 < texts.size():
		var t := texts[at + 1]
		check(t.contains("Stops at") and t.contains("Ground floor") and t.contains("cut off"), "where, what always stops, and the reachability rule: %s" % t)

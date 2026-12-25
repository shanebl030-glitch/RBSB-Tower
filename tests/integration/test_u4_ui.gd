## U4b in the real game scene (docs/RETROFIT-PROPOSAL.md §4.3, §7): the lift preview names the
## rooms the shaft passes through (outlined; they stay open) and how far it can reach; a refusal
## names and outlines the blocker and marks the nearest columns that fit; a handle extension says
## what it passes through; the inspectors link rooms and shafts both ways and note a
## grandfathered close neighbour; and Help has the one new row.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("u4_ui_saves")
var SETTINGS := TestCase.scratch("u4_ui_settings.cfg")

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


# --- helpers ----------------------------------------------------------------------------------


func _push(e: InputEvent) -> void:
	tree.root.push_input(e, true)


func _mouse_button(pos: Vector2, pressed: bool, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.position = pos
	e.button_index = button
	e.pressed = pressed
	if pressed:
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_MIDDLE
	_push(e)


func _motion(from: Vector2, to: Vector2, mask: int) -> void:
	var m := InputEventMouseMotion.new()
	m.position = to
	m.relative = to - from
	m.button_mask = mask
	_push(m)


## Press, move in `steps` motion events, release: a real drag.
func _drag(from: Vector2, delta: Vector2, steps: int = 4) -> void:
	_motion(from, from, 0)
	_mouse_button(from, true)
	var at := from
	for i in steps:
		var next := from + delta * float(i + 1) / float(steps)
		_motion(at, next, MOUSE_BUTTON_MASK_LEFT)
		at = next
	_mouse_button(at, false)


func _click(pos: Vector2) -> void:
	_motion(pos, pos, 0)
	_mouse_button(pos, true)
	_mouse_button(pos, false)


func _key_event(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	_push(e)


func _wheel(pos: Vector2, up: bool) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		e.pressed = pressed
		e.factor = 1.0
		_push(e)


func _cell_screen(bay: float, floor_index: int) -> Vector2:
	var world := Vector2(bay * WorldGrid.BAY_W, -(floor_index + 0.5) * WorldGrid.FLOOR_H)
	return game.camera.world_to_screen(world)


func _set_window(size: Vector2i, ui_scale: float = 1.0) -> void:
	tree.root.size = size
	game.settings.ui_scale = ui_scale
	game._apply_settings()
	await wait_frames(4)


func _start() -> void:
	var b := game.find_child("NewGameButton", true, false) as Button
	check(b != null, "main menu has New Game")
	_click(b.get_global_rect().get_center())
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(3)
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.centre_on(Vector2(24 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.0))
	await wait_frames(2)


## Lobbies 0-35; offices on floors 1-4 at 0, 8, 16, 24; a lift at bays 0-2 (G-4).
func _tower() -> void:
	await _start()
	await _set_window(Vector2i(1600, 900))
	game.rules.starting_balance = 10_000_000
	game.state.balance = 10_000_000
	for b in range(0, 36, 6):
		check(game.build_at("lobby", b, 0).is_ok(), "lobby %d" % b)
	for f in range(1, 5):
		for b in [0, 8, 16, 24]:
			check(game.build_at("office", b, f).is_ok(), "office %d/%d" % [b, f])
	check(game.build_at("lift", 0, 0, 5).is_ok(), "edge lift")
	game.close_all_modals()
	game.camera.centre_on(Vector2(14 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.5))
	game.camera.zoom = Vector2(0.8, 0.8)
	await wait_frames(2)


func _room_rect(r: RoomInstance) -> Rect2:
	return WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)


func _link_texts() -> Array[String]:
	var out: Array[String] = []
	for b: Button in game.hud.inspector_link_buttons():
		out.append(b.text)
	return out


## A lift drag from floor G to floor 4 at bays 10-12, held at the top floor.
func _drag_to(bay: int, top: int) -> void:
	await wait_frames(0)
	game.set_tool("lift")
	game._lift_anchor_floor = 0
	game._lift_anchor_bay = bay
	game._update_hover(_cell_screen(bay + 1.5, top))
	# Read at once: the next frame's own hover uses the real (headless) mouse.


func test_a_legal_drag_names_and_outlines_the_rooms_it_passes_through() -> void:
	await _tower()
	await _drag_to(10, 4)
	var tip := game.hud.cursor_tip_text()
	check(game.view.preview.target_valid(), "legal: green")
	check(tip.contains("Passes through: Office Suite ×4 (floors 1–4). They stay open."), "names the rooms: %s" % tip)
	check(tip.contains("Can reach floors"), "says how far it can reach: %s" % tip)
	var passes := game.view.preview.passes_rects()
	check_eq(passes.size(), 4, "the four offices are outlined")
	for f in range(1, 5):
		check(passes.has(_room_rect(game.state.base_at(8, f))), "office on floor %d outlined" % f)
	check(game.view.preview.blocker_rects().is_empty(), "nothing is in the way")


func test_a_refused_drag_names_the_blocker_and_marks_the_nearest_columns() -> void:
	await _tower()
	await _drag_to(4, 4) # bays 4-6: one clear bay from the edge lift (bays 0-2)
	var tip := game.hud.cursor_tip_text()
	check(not game.view.preview.target_valid(), "refused: red")
	check(tip.contains("Too close to Lift Shaft (bays 0–2) on floors G–4: needs 3 clear bays, has 1."), "names the blocker: %s" % tip)
	check(tip.contains("Nearest columns that fit G–4: bay 6"), "the nearest fitting column: %s" % tip)
	var edge := game.state.shaft_at(0, 1)
	check(game.view.preview.blocker_rects().has(_room_rect(edge)), "the blocker is outlined")
	var cols := game.view.preview.column_rects()
	check_eq(cols.size(), 1, "one column marker")
	if cols.size() == 1:
		check_eq(cols[0], WorldGrid.room_rect(6, 0, 3, 5), "marked at bays 6-8, floors G-4")
	# Moving there and releasing builds exactly what the marker showed.
	await _drag_to(6, 4)
	check(game.view.preview.target_valid(), "the marked column is legal")


func test_a_handle_extension_says_what_it_passes_through() -> void:
	await _tower()
	check(game.build_at("lift", 10, 0, 2).is_ok(), "a short lift at bays 10-12 (G-1)")
	var lift := game.state.shaft_at(10, 0)
	game.set_tool(Hud.TOOL_SELECT)
	game._handle_room = lift.id
	game._handle_end = ShaftResizePlan.End.TOP
	game._handle_offset = 0.0
	game._handle_press = _cell_screen(11.5, 1)
	game._handle_intent = true
	game._update_shaft_plan(_cell_screen(11.5, 4))
	await wait_frames(1)
	var tip := game.hud.cursor_tip_text()
	check(tip.contains("Passes through: Office Suite ×4 (floors 1–4)."), "the extension names the offices: %s" % tip)
	game._cancel_shaft_drag("")


func test_inspectors_link_rooms_and_shafts_both_ways() -> void:
	await _tower()
	check(game.build_at("lift", 10, 0, 5).is_ok(), "a lift through the offices")
	var lift := game.state.shaft_at(10, 0)
	var office := game.state.base_at(8, 2)
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = office.id
	game._show_selected_info()
	await wait_frames(1)
	check(game.hud.info_text().contains("A lift passes through (bays 10–12)."), "the office says so: %s" % game.hud.info_text())
	check_eq(_link_texts(), ["Select Lift Shaft, floors G–4, bays 10–12"] as Array[String], "and links to it")
	game.hud.inspector_link_buttons()[0].pressed.emit()
	await wait_frames(1)
	check_eq(game.selected_room_id, lift.id, "the link selects the shaft")
	check(game.hud.info_text().contains("Passes through: Office Suite ×4 (floors 1–4). They stay open."), "the shaft lists what it crosses: %s" % game.hud.info_text())
	var links := _link_texts()
	check(links.has("Select Office Suite, floor 2, bays 8–15"), "and links back to each room: %s" % [links])
	var i := links.find("Select Office Suite, floor 2, bays 8–15")
	if i >= 0:
		game.hud.inspector_link_buttons()[i].pressed.emit()
		await wait_frames(1)
		check_eq(game.selected_room_id, office.id, "which selects the office again")


func test_a_grandfathered_close_neighbour_is_noted_on_both_shafts() -> void:
	await _tower()
	game.rules.lift_min_gap_bays = 0
	check(game.build_at("lift", 3, 0, 5).is_ok(), "a lift right beside the edge lift (legacy rule)")
	game.rules.lift_min_gap_bays = 3
	game.state.grandfather_close_pairs()
	var a := game.state.shaft_at(0, 1)
	var b := game.state.shaft_at(3, 1)
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = a.id
	game._show_selected_info()
	await wait_frames(1)
	var text := game.hud.info_text()
	check(text.contains("Closer than the 3-bay spacing to Lift Shaft (bays 3–5) on floors G–4; built before the rule."), "noted: %s" % text)
	check(_link_texts().has("Select Lift Shaft, floors G–4, bays 3–5"), "with a link")
	game.selected_room_id = b.id
	game._show_selected_info()
	await wait_frames(1)
	check(game.hud.info_text().contains("Closer than the 3-bay spacing to Lift Shaft (bays 0–2)"), "and on the other shaft")


func test_help_has_the_new_row() -> void:
	await _start()
	game.open_help()
	await wait_frames(2)
	var help := game.find_child("HelpDialog", true, false)
	check(help != null, "Help is open")
	var found := false
	for l: Node in help.find_children("*", "Label", true, false):
		if (l as Label).text.contains("pass through cafés, offices and flats"):
			found = true
	check(found, "Help explains lifts through rooms")

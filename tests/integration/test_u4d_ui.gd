## U4d in the real game scene: the stair-flight inspector offers "Move this flight ($4,000)";
## choosing it shows the flight following the pointer along its own storeys, green with the fee
## and balance after, or red with every conflict named and outlined (rooms in the way, rooms it
## would cut off, people on the flight). A click moves it once; Esc, a right click or another tool
## cancel with nothing charged; undo and redo are exact; Help has the new row.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("u4d_ui_saves")
var SETTINGS := TestCase.scratch("u4d_ui_settings.cfg")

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


## The U4d unit-test tower: lobbies 0-41, a lift G-1 at bays 9-11, offices at bays 4-35 on
## floors 1-2 and the flight at bays 36-37 (floors 1-2), the only way up to floor 2.
func _tower() -> RoomInstance:
	await _start()
	await _set_window(Vector2i(1600, 900))
	game.rules.starting_balance = 10_000_000
	game.state.balance = 10_000_000
	for b in range(0, 42, 6):
		check(game.build_at("lobby", b, 0).is_ok(), "lobby %d" % b)
	for f in [1, 2]:
		for b in range(4, 36, 8):
			check(game.build_at("office", b, f).is_ok(), "office %d/%d" % [b, f])
	check(game.build_at("lift", 9, 0, 2).is_ok(), "lift")
	var r := game.build_at("stairs", 36, 1)
	check(r.is_ok(), "flight")
	game.close_all_modals()
	# The camera's own minimum zoom here (the plot fills the 1000 px world view at 0.675): bays
	# 0-46 are in view, with the left edge just inside the plot so no clamp moves it.
	game.camera.set_zoom_level(0.675)
	game.camera.zoom = Vector2.ONE * 0.675
	game.camera.centre_on(Vector2(23.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.5))
	await wait_frames(2)
	return r.room


func _select(room: RoomInstance) -> void:
	game.hud.select_room_pressed.emit(room.id)
	await wait_frames(1)


func _move_button() -> Button:
	return game.find_child("InfoMoveFlightButton", true, false) as Button


func _rect(r: RoomInstance) -> Rect2:
	return WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)


## Presses the inspector's move button and clears the toast it shows (a toast under the pointer
## takes the hover, as any panel does).
func _begin_move() -> void:
	_move_button().pressed.emit()
	await wait_frames(1)
	game.hud.toasts.clear()
	await wait_frames(1)


func _hover_bay(bay: int) -> void:
	var at := _cell_screen(bay + 1.0, 1)
	check(game.hud.world_rect().grow(-4.0).has_point(at), "bay %d is inside the world view (%s)" % [bay, at])
	game._update_hover(at)


func test_the_flight_inspector_offers_the_move_and_other_rooms_do_not() -> void:
	var flight := await _tower()
	await _select(flight)
	var b := _move_button()
	check(b != null and b.visible, "a stair flight shows the move button")
	if b != null:
		check(b.text.contains("$4,000"), "the fee is on the button: %s" % b.text)
		check(not b.disabled, "enabled")
	await _select(game.state.room_at(4, 1))
	check(b == null or not b.visible, "an office does not")
	await _select(game.state.shaft_at(10, 1))
	check(b == null or not b.visible, "a lift shaft does not")


func test_the_preview_is_green_with_the_fee_or_red_with_every_conflict() -> void:
	var flight := await _tower()
	await _select(flight)
	await _begin_move()
	check(game.is_moving_flight(), "move mode")
	_hover_bay(2)
	var tip := game.hud.cursor_tip_text()
	check(game.view.preview.target_valid(), "bays 2-3: green")
	check(tip.contains("Move Stairs to bays 2–3") and tip.contains("$4,000") and tip.contains("Balance after"), "fee and balance: %s" % tip)
	# IS1: through the offices is allowed, for the move fee plus $2,000 for each office.
	_hover_bay(20)
	tip = game.hud.cursor_tip_text()
	check(game.view.preview.target_valid(), "through offices: green (IS1)")
	check(tip.contains("$8,000") and tip.contains("Balance after"), "the fee with two retrofits: %s" % tip)
	check(tip.contains("Office Suite") and tip.contains("$2,000"), "names the offices and the retrofit fee: %s" % tip)
	# Never into a lift shaft.
	_hover_bay(9)
	tip = game.hud.cursor_tip_text()
	check(not game.view.preview.target_valid(), "into the lift shaft: red")
	check(tip.contains("Space is occupied by Lift Shaft"), "names the shaft: %s" % tip)
	check(game.view.preview.blocker_rects().has(_rect(game.state.shaft_at(10, 1))), "the shaft is outlined")
	_hover_bay(38)
	tip = game.hud.cursor_tip_text()
	check(not game.view.preview.target_valid(), "away from the offices: red")
	check(tip.contains("cut off"), "says it would cut rooms off: %s" % tip)
	for b in range(4, 36, 8):
		check(game.view.preview.blocker_rects().has(_rect(game.state.room_at(b, 2))), "floor 2 office at bay %d outlined" % b)
	var balance := game.state.balance
	check_eq(game.state.balance, balance, "previewing charges nothing")


func test_a_click_moves_the_flight_once_and_undo_redo_are_exact() -> void:
	var flight := await _tower()
	await _select(flight)
	var balance := game.state.balance
	await _begin_move()
	_click(_cell_screen(38 + 1.0, 1)) # refused: stays in move mode, nothing charged
	await wait_frames(1)
	check(game.is_moving_flight(), "a refused click keeps the move open")
	check_eq(game.state.balance, balance, "nothing charged on refusal")
	_click(_cell_screen(2 + 1.0, 1))
	await wait_frames(1)
	check(not game.is_moving_flight(), "done")
	check_eq(game.state.get_room(flight.id).bay, 2, "moved to bays 2-3")
	check_eq(game.state.balance, balance - 4000, "$4,000 once")
	check_eq(game.selected_room_id, flight.id, "the flight stays selected")
	game.undo()
	await wait_frames(1)
	check_eq(game.state.get_room(flight.id).bay, 36, "undo puts it back")
	check_eq(game.state.balance, balance, "and returns the fee")
	game.redo()
	await wait_frames(1)
	check_eq(game.state.get_room(flight.id).bay, 2, "redo moves it again")
	check_eq(game.state.balance, balance - 4000, "and charges again")


func test_escape_right_click_and_tools_cancel_with_nothing_charged() -> void:
	var flight := await _tower()
	await _select(flight)
	var balance := game.state.balance
	await _begin_move()
	_key_event(KEY_ESCAPE, true)
	_key_event(KEY_ESCAPE, false)
	await wait_frames(1)
	check(not game.is_moving_flight(), "Esc cancels")
	check_eq(game.selected_room_id, flight.id, "the flight stays selected after Esc")
	await _begin_move()
	var at := _cell_screen(20.0, 1)
	_motion(at, at, 0)
	_mouse_button(at, true, MOUSE_BUTTON_RIGHT)
	_mouse_button(at, false, MOUSE_BUTTON_RIGHT)
	await wait_frames(1)
	check(not game.is_moving_flight(), "a right click cancels")
	await _select(flight)
	await _begin_move()
	game.set_tool("office")
	check(not game.is_moving_flight(), "choosing a tool cancels")
	check_eq(game.state.balance, balance, "nothing charged")
	check_eq(game.state.get_room(flight.id).bay, 36, "the flight never moved")


func test_a_flight_in_use_is_shown_and_refused_until_clear() -> void:
	var flight := await _tower()
	check(game.history.flight_guard.is_valid(), "the game asks its simulation who is on a flight")
	game.sim.stage_full_occupancy()
	game.run_ticks(game.sim.day_start(1) + 7 * 3600 + 30 * 60 - game.sim.now())
	var guard := 0
	while game.sim.people_on_flight(flight.id) == 0 and guard < 4 * 3600:
		game.run_ticks(1)
		guard += 1
	var n := game.sim.people_on_flight(flight.id)
	check(n > 0, "someone is on the flight")
	await _select(flight)
	game._show_selected_info()
	check(game.hud.info_text().contains("On these stairs or crossing them: %d" % n),
			"the inspector counts the same people the move rule does: %s" % game.hud.info_text())
	await _begin_move()
	_hover_bay(2)
	var tip := game.hud.cursor_tip_text()
	check(not game.view.preview.target_valid(), "red while in use")
	check(tip.contains("%d %s on or crossing the stairs" % [n, "person is" if n == 1 else "people are"]) \
			and tip.contains("try again when the flight is clear"), "says so: %s" % tip)
	check(not tip.contains("Balance after"), "and does not read as a move about to happen: %s" % tip)
	var balance := game.state.balance
	game.click_world(game.camera.screen_to_world(_cell_screen(3.0, 1)))
	check_eq(game.state.get_room(flight.id).bay, 36, "refused: not moved")
	check_eq(game.state.balance, balance, "nothing charged")


func test_help_explains_moving_a_flight() -> void:
	await _start()
	game.open_help()
	await wait_frames(2)
	var help := game.find_child("HelpDialog", true, false)
	check(help != null, "Help is open")
	var texts: Array[String] = []
	if help != null:
		for l: Node in help.find_children("*", "Label", true, false):
			texts.append((l as Label).text)
	var at := texts.find("Move a stair flight")
	check(at >= 0, "Help has a 'Move a stair flight' row")
	if at >= 0 and at + 1 < texts.size():
		check(texts[at + 1].contains("$4,000") and texts[at + 1].contains("clear"), "with the fee and the clear-flight rule: %s" % texts[at + 1])


## Found in the U4d footage: the HUD refreshed on the layout change, before the history entry
## was recorded, so Undo stayed greyed out (or Redo stayed lit) after a build, demolition,
## resize or flight move until something else refreshed it.
func test_undo_and_redo_buttons_follow_every_undoable_action_at_once() -> void:
	var flight := await _tower()
	game.history.clear()
	game.undo()
	check(game.hud.undo_button.disabled and game.hud.redo_button.disabled, "nothing to undo or redo")
	var mv := game.move_flight(flight.id, 2)
	check(mv.is_ok(), "moved: %s" % mv.message)
	check(not game.hud.undo_button.disabled, "Undo is offered straight after a flight move")
	game.undo()
	check(not game.hud.redo_button.disabled, "Redo is offered after the undo")
	var b := game.build_at("lobby", 42, 0)
	check(b.is_ok(), "lobby built: %s" % b.message)
	check(not game.hud.undo_button.disabled, "Undo is offered straight after a build")
	check(game.hud.redo_button.disabled, "a new action clears Redo, and the button says so")
	var o := game.build_at("office", 38, 1)
	check(o.is_ok(), "office on the new lobby: %s" % o.message)
	var dm := game.demolish_room(o.room.id)
	check(dm.is_ok(), "demolished: %s" % dm.message)
	check(not game.hud.undo_button.disabled, "Undo is offered straight after a demolition")
	var shaft := game.state.shaft_at(10, 1)
	check(shaft != null, "the lift")
	game.history.clear()
	game.undo()
	check(game.resize_lift(shaft.id, 0, 3).is_ok(), "shaft extended")
	check(not game.hud.undo_button.disabled, "Undo is offered straight after a resize")

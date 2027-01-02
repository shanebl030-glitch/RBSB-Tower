## Interior stairs IS2 in the real game scene (docs/INTERIOR-STAIRS-PROPOSAL.md §5): the stair
## preview states the price with the $2,000 retrofit per room, names the rooms passed through and
## what each keeps, and outlines them; a refusal names each room and what it would keep; rooms are
## drawn around a flight (offices re-laid, lobbies with their entrance), the flight in front; undo
## draws them whole again; Help explains it.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("is2_ui_saves")
var SETTINGS := TestCase.scratch("is2_ui_settings.cfg")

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



## Lobbies 0-41, offices at bays 4-35 on floors 1 and 2, a lift G-2 at bays 30-32 through the
## lobby and both offices at bays 28-35.
func _tower() -> void:
	await _start()
	await _set_window(Vector2i(1600, 900))
	game.state.balance = 10_000_000
	for b in range(0, 42, 6):
		check(game.build_at("lobby", b, 0).is_ok(), "lobby %d" % b)
	for f in [1, 2]:
		for b in range(4, 36, 8):
			check(game.build_at("office", b, f).is_ok(), "office %d/%d" % [b, f])
	check(game.build_at("lift", 30, 0, 3).is_ok(), "lift")
	await wait_frames(2)


func _hover(bay: int, floor_index: int) -> void:
	game._update_hover(_cell_screen(bay + 1.0, floor_index))


func _rect(r: RoomInstance) -> Rect2:
	return WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)


func test_the_stair_preview_states_the_retrofit_fee_and_what_each_room_keeps() -> void:
	await _tower()
	game.set_tool("stairs")
	_hover(20, 1) # bays 20-21, floors 1-2: through the offices at bays 20-27
	var tip := game.hud.cursor_tip_text()
	check(game.view.preview.target_valid(), "green: %s" % tip)
	check(tip.contains("$12,000"), "the full price: %s" % tip)
	check(tip.contains("$2,000"), "the retrofit fee: %s" % tip)
	check(tip.contains("Office Suite") and tip.contains("keeps all 6 desks"), "each room passed and what it keeps: %s" % tip)
	var passes := game.view.preview.passes_rects()
	check(passes.has(_rect(game.state.base_at(20, 1))) and passes.has(_rect(game.state.base_at(20, 2))), "both offices are marked: %s" % [passes])


func test_a_refusal_names_each_room_and_what_it_would_keep() -> void:
	await _tower()
	game.set_tool("stairs")
	_hover(33, 1) # bays 33-34 beside the shaft at 30-32: the offices at 28-35 keep 2 bays and 1
	var tip := game.hud.cursor_tip_text()
	check(not game.view.preview.target_valid(), "red: %s" % tip)
	check(tip.contains("room for") and tip.contains("of its 6 desks"), "what each would keep: %s" % tip)
	check(not tip.contains("In the way"), "not called an obstruction: %s" % tip)
	check(tip.contains("Would lose places:"), "the outlined rooms are named as losing places: %s" % tip)
	var outlined := game.view.preview.blocker_rects()
	check(outlined.has(_rect(game.state.base_at(33, 1))) and outlined.has(_rect(game.state.base_at(33, 2))), "both offices outlined: %s" % [outlined])


func test_rooms_are_drawn_around_a_flight_and_whole_again_after_undo() -> void:
	await _tower()
	var office := game.state.base_at(20, 1)
	var lobby := game.state.base_at(26, 0) # the section at bays 24-29
	check(game.view.visual(office.id).room_layout == null, "classic drawing first")
	check(game.build_at("stairs", 20, 1).is_ok(), "flight through the offices")
	check(game.build_at("stairs", 26, 0).is_ok(), "a flight through the lobby and an office: %s" % game.state.check_build("stairs", 26, 0).message)
	await wait_frames(2)
	var v := game.view.visual(office.id)
	check(v.room_layout != null and not v.room_layout.compact, "the office is re-laid, every desk at normal scale")
	if v.room_layout != null:
		check(v.room_layout.cover.has(Vector2(0, 64)), "around the flight at its bays 0-1: %s" % [v.room_layout.cover])
	var ll := game.view.lobby_layout(lobby.id)
	check(ll != null and ll.cover.has(Vector2(64, 128)), "the lobby is drawn around its flight at its bays 2-3: %s" % [ll.cover if ll != null else null])
	var flight := game.state.stairs_at(20, 1)
	check(game.view.visual(flight.id).get_parent() == game.view.shafts_root, "the flight is drawn in front of rooms")
	game.undo()
	game.undo()
	check(game.state.stairs_at(20, 1) == null and game.state.stairs_at(26, 0) == null, "undo both")
	await wait_frames(2)
	check(game.view.visual(office.id).room_layout == null, "the office is whole again")
	var after := game.view.lobby_layout(lobby.id)
	check(after == null or not after.cover.has(Vector2(64, 128)), "and the lobby")


func test_the_move_button_says_the_fee_starts_at_4000() -> void:
	await _tower()
	check(game.build_at("stairs", 36, 1).is_ok(), "a flight beside the offices")
	game.hud.select_room_pressed.emit(game.state.stairs_at(36, 1).id)
	await wait_frames(2)
	var b := game.find_child("InfoMoveFlightButton", true, false) as Button
	check(b != null and b.text.contains("from $4,000"), "the button says the fee starts at $4,000: %s" % (b.text if b != null else "none"))


func test_help_explains_interior_stairs() -> void:
	await _start()
	game.open_help()
	await wait_frames(2)
	var help := game.find_child("HelpDialog", true, false)
	check(help != null, "Help is open")
	var texts: Array[String] = []
	if help != null:
		for l: Node in help.find_children("*", "Label", true, false):
			texts.append((l as Label).text)
	var at := texts.find("Stairs through rooms")
	check(at >= 0, "Help has a 'Stairs through rooms' row")
	if at >= 0 and at + 1 < texts.size():
		check(texts[at + 1].contains("$2,000") and texts[at + 1].contains("every"), "with the fee and the keep-every-place rule: %s" % texts[at + 1])


## U4b's rule for shafts, for flights: a dark room is dimmed, the flight in front of it never is
## (an office, re-laid, and the Manager's Office, drawn classic).
func test_dark_rooms_are_dimmed_but_never_the_flight_in_front() -> void:
	await _tower()
	var mo := game.build_at("manager_office", 4, 3)
	check(mo.is_ok(), "Manager's Office on floor 3 at bays 4-9: %s" % mo.message)
	var built := game.build_at("stairs", 4, 2)
	check(built.is_ok(), "a flight (floors 2-3) through the office and his office, clear of his desk: %s" % built.message)
	game.run_ticks(game.sim.day_start(2) + 2 * 3600 - game.state.clock.seconds) # 02:00
	game.view.refresh_lighting()
	await wait_frames(1)
	var flight := game.state.stairs_at(4, 2)
	if not check(flight != null, "the flight stands"):
		return
	var frect := WorldGrid.room_rect(flight.bay, flight.floor_index, flight.width, flight.height)
	for room: RoomInstance in [game.state.base_at(6, 2), game.state.base_at(6, 3)]:
		check(not game.view.visual(room.id).light.lit, "%s is dark at 02:00" % room.type_id)
		var rrect := WorldGrid.room_rect(room.bay, room.floor_index, room.width)
		var dimmed := 0.0
		for r: Rect2 in game.view.lighting.dark_rects():
			if not r.intersects(rrect) or absf(r.position.y - rrect.position.y) >= 0.5:
				continue
			dimmed += r.size.x
			var o := minf(r.end.x, frect.end.x) - maxf(r.position.x, frect.position.x)
			check(o <= 0.01, "%s: a dark rect %s never covers the flight %s" % [room.type_id, r, frect])
		check_eq(dimmed, float((room.width - 2) * WorldGrid.BAY_W), "%s: its own uncovered floor is dimmed" % room.type_id)

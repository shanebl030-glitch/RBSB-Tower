## Slice L in the real game scene (owner requirement 8026795012, L1–L3 approved 8028307342):
## the demolish preview, inspector and hover outline treat a connected lobby as one room; a
## refused demolition names and outlines every blocker and changes nothing; a successful one
## removes every section as one undo step; the build preview says which lobby a section joins;
## and joined sections are drawn without inner end walls.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("l_saves")
var SETTINGS := TestCase.scratch("l_settings.cfg")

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


func _state_json() -> String:
	return JSON.stringify(SaveCodec.state_to_dict(game.state))


## The demo people tower at 1600×900, zoom 0.6, framed on the ground floor: lobby A is bays
## 16–27 (sections at 16 and 22) under offices; lobby B is bays 31–42 under flats.
func _tower() -> void:
	await _start()
	await _set_window(Vector2i(1600, 900))
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.history.clear()
	game.camera.set_zoom_level(0.6)
	game.camera.zoom = Vector2.ONE * 0.6
	game.camera.centre_on(Vector2(40 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 1.5))
	await wait_frames(3)


func _group_rect(first_bay: int, end_bay: int) -> Rect2:
	return WorldGrid.room_rect(first_bay, 0, end_bay - first_bay, 1)


# --- demolish preview ----------------------------------------------------------------------------

func test_demolish_hover_previews_the_whole_lobby_and_outlines_every_blocker() -> void:
	await _tower()
	game.set_tool(Hud.TOOL_DEMOLISH)
	for bay: float in [17.5, 25.5]: # each section of lobby A
		game._update_hover(_cell_screen(bay, 0))
		await wait_frames(1)
		var pv := game.view.preview
		check_eq(pv.target_rect(), _group_rect(16, 28), "hover at bay %.1f: the whole lobby is targeted" % bay)
		check(not pv.target_valid(), "hover at bay %.1f: shown as refused" % bay)
		var office := game.state.room_at(20, 1)
		check_eq(pv.blocker_rects(), [WorldGrid.room_rect(office.bay, office.floor_index, office.width, office.height)], "hover at bay %.1f: the office is outlined" % bay)
		check(game.hud.cursor_tip_text().contains("Office Suite on floor 1"), "hover at bay %.1f: tip names the blocker: %s" % [bay, game.hud.cursor_tip_text()])


func test_a_refused_lobby_demolition_click_changes_nothing() -> void:
	await _tower()
	game.set_tool(Hud.TOOL_DEMOLISH)
	var before := _state_json()
	for bay: float in [17.5, 25.5, 32.5, 40.5]:
		game.click_world(game.camera.screen_to_world(_cell_screen(bay, 0)))
		await wait_frames(1)
		check(game.hud.toasts.latest_text().begins_with("Cannot demolish this lobby"), "click at bay %.1f: told why: %s" % [bay, game.hud.toasts.latest_text()])
	check_eq(_state_json(), before, "tower, money and ledger unchanged")
	check(not game.history.can_undo(), "no history entry")


func test_demolishing_a_free_lobby_removes_every_section_and_one_undo_restores_them() -> void:
	await _tower()
	for bay: int in [50, 56]:
		check(game.build_at("lobby", bay, 0).is_ok(), "lobby section at %d" % bay)
	game.history.clear()
	var before := _state_json()
	var balance := game.state.balance
	game.set_tool(Hud.TOOL_DEMOLISH)
	game._update_hover(_cell_screen(51.5, 0))
	await wait_frames(1)
	check_eq(game.view.preview.target_rect(), _group_rect(50, 62), "preview covers both sections")
	check(game.view.preview.target_valid(), "and is allowed")
	check(game.hud.cursor_tip_text().contains(Money.format(2 * game.rules.refund_for("lobby", 1))), "tip shows the summed refund: %s" % game.hud.cursor_tip_text())
	check(game.view.preview.blocker_rects().is_empty(), "no blockers")
	game.click_world(game.camera.screen_to_world(_cell_screen(51.5, 0)))
	await wait_frames(2)
	check(game.state.room_at(50, 0) == null and game.state.room_at(56, 0) == null, "both sections removed")
	check_eq(game.state.balance - balance, 2 * game.rules.refund_for("lobby", 1), "exact refund")
	check_eq(game.history.undo_count(), 1, "one undo step")
	_key_event(KEY_CTRL, true)
	_key_event(KEY_Z, true)
	_key_event(KEY_Z, false)
	_key_event(KEY_CTRL, false)
	await wait_frames(2)
	check_eq(_state_json(), before, "Ctrl+Z restores both sections, ids and money")


# --- inspector and hover --------------------------------------------------------------------------

func test_the_inspector_shows_one_lobby_from_any_section() -> void:
	await _tower()
	game.set_tool(Hud.TOOL_SELECT)
	var lobby := game.rules.get_type("lobby")
	for bay: float in [17.5, 25.5]:
		game.click_world(game.camera.screen_to_world(_cell_screen(bay, 0)))
		await wait_frames(1)
		var text := game.hud.info_text()
		check_eq(game.hud.info_title_text(), "Lobby", "bay %.1f: title" % bay)
		check(text.contains("bays 16–27") and text.contains("2 sections"), "bay %.1f: the whole lobby's span: %s" % [bay, text])
		check(text.contains("Construction cost: %s" % Money.format(2 * lobby.cost)), "bay %.1f: total cost" % bay)
		check(text.contains("Refund if demolished: %s" % Money.format(2 * game.rules.refund_for("lobby", 1))), "bay %.1f: total refund" % bay)
		check(text.contains("Office Suite on floor 1"), "bay %.1f: the blocker is named" % bay)
		var button := game.hud.info_demolish_button()
		check_eq(button.text, "Demolish this lobby", "bay %.1f: button names the whole lobby" % bay)
		check(button.disabled, "bay %.1f: disabled while blocked" % bay)
		game._update_hover(_cell_screen(bay, 0))
		await wait_frames(1)
		check_eq(game.view.preview.target_rect(), _group_rect(16, 28), "bay %.1f: the hover outline covers the whole lobby" % bay)


func test_the_build_preview_says_which_lobby_a_section_joins() -> void:
	await _tower()
	check(game.build_at("lobby", 50, 0).is_ok(), "first section")
	game.set_tool("lobby")
	game._update_hover(_cell_screen(59.0, 0)) # a section at bays 56–61
	await wait_frames(1)
	var tip := game.hud.cursor_tip_text()
	check(tip.contains("Joins the lobby at bays 50–55 (now bays 50–61)"), "tip names the joined lobby: %s" % tip)
	check(tip.contains(Money.format(-game.rules.get_type("lobby").cost)), "and the price of one section: %s" % tip)


# --- seamless drawing ---------------------------------------------------------------------------

func test_joined_sections_know_their_neighbours_and_update_on_change() -> void:
	await _tower()
	var a := game.state.room_at(16, 0)
	var b := game.state.room_at(22, 0)
	check_eq(game.view.lobby_joins(a.id), RoomArt.JOIN_RIGHT, "left section joins on its right")
	check_eq(game.view.lobby_joins(b.id), RoomArt.JOIN_LEFT, "right section joins on its left")
	check(game.build_at("lobby", 50, 0).is_ok(), "a lone section")
	var left := game.state.room_at(50, 0)
	check_eq(game.view.lobby_joins(left.id), 0, "a lone section has both end walls")
	check(game.build_at("lobby", 56, 0).is_ok(), "a neighbour")
	var right := game.state.room_at(56, 0)
	check_eq(game.view.lobby_joins(left.id), RoomArt.JOIN_RIGHT, "the existing section is redrawn joined on its right")
	check_eq(game.view.lobby_joins(right.id), RoomArt.JOIN_LEFT, "the new one joins on its left")
	game.undo()
	await wait_frames(1)
	check_eq(game.view.lobby_joins(left.id), 0, "undoing the neighbour redraws the section with both end walls")
	check_eq(game.view.lobby_joins(game.state.room_at(37, 0).id), RoomArt.JOIN_LEFT, "stairs beside a lobby are not a lobby join")


func test_lobby_art_has_no_end_wall_on_a_joined_side() -> void:
	var size := Vector2(6 * WorldGrid.BAY_W, WorldGrid.FLOOR_H)
	for joins: int in [0, RoomArt.JOIN_LEFT, RoomArt.JOIN_RIGHT, RoomArt.JOIN_LEFT | RoomArt.JOIN_RIGHT]:
		var rec := ArtMesh.new()
		RoomArt.draw_static(rec, "lobby", size, Paint.rng_for(7), joins)
		var left_wall := false
		var right_wall := false
		for i in range(0, rec.verts.size(), 3):
			if not rec.cols[i].is_equal_approx(RoomArt.FRAME):
				continue
			var xs := [rec.verts[i].x, rec.verts[i + 1].x, rec.verts[i + 2].x]
			if xs.max() <= 2.01:
				left_wall = true
			if xs.min() >= size.x - 2.01:
				right_wall = true
		check_eq(left_wall, joins & RoomArt.JOIN_LEFT == 0, "joins %d: left end wall drawn only when not joined" % joins)
		check_eq(right_wall, joins & RoomArt.JOIN_RIGHT == 0, "joins %d: right end wall drawn only when not joined" % joins)

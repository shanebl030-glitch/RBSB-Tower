## Slice U3 in the real game scene (design §12/§12.15, U3-A to U3-E, clearance 8043626329): a
## shared cell targets the shaft for hover, selection and demolition; the shaft inspector links to
## every lobby it stands in and the lobby inspector to every shaft; the build preview explains the
## entrance rule; shafts are drawn above lobbies and below people; a lobby with a shaft is drawn
## around it, with a visible entry cue at every real entrance; lobbies without one are unchanged.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("u3_saves")
var SETTINGS := TestCase.scratch("u3_settings.cfg")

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



# --- U3 fixtures --------------------------------------------------------------------------------

## The demo tower plus an inner shaft in lobby A (bays 22-27, shaft 24-26 on B1-G) and a free
## two-lobby pair at 45-50 / 52-57 with a shaft over bays 50-52 bridging them across empty bay 51.
func _u3_tower() -> Dictionary:
	await _tower()
	var inner := game.build_at("lift", 24, -1, 2)
	check(inner.is_ok(), "inner shaft: %s" % inner.message)
	check(game.build_at("lobby", 45, 0).is_ok() and game.build_at("lobby", 52, 0).is_ok(), "two free lobbies")
	var bridge := game.build_at("lift", 50, 0, 3)
	check(bridge.is_ok(), "bridging shaft: %s" % bridge.message)
	game.history.clear()
	await wait_frames(2)
	return {"inner": inner.room, "bridge": bridge.room}


# --- targeting (U3-D) ---------------------------------------------------------------------------

func test_a_shared_cell_targets_the_shaft_for_hover_selection_and_demolition() -> void:
	var t := await _u3_tower()
	var inner: RoomInstance = t["inner"]
	var shaft_rect := WorldGrid.room_rect(inner.bay, inner.floor_index, inner.width, inner.height)
	game.set_tool(Hud.TOOL_SELECT)
	game._update_hover(_cell_screen(25.5, 0))
	check_eq(game.view.preview.target_rect(), shaft_rect, "hover on the shared cell outlines the shaft")
	game.click_world(game.camera.screen_to_world(_cell_screen(25.5, 0)))
	await wait_frames(1)
	check_eq(game.selected_room_id, inner.id, "click selects the shaft")
	check_eq(game.hud.info_title_text(), "Lift Shaft", "the shaft inspector opens")
	game.click_world(game.camera.screen_to_world(_cell_screen(22.5, 0)))
	await wait_frames(1)
	check_eq(game.state.get_room(game.selected_room_id).type_id, "lobby", "a free lobby bay selects the lobby")
	game.set_tool(Hud.TOOL_DEMOLISH)
	game._update_hover(_cell_screen(25.5, 0))
	check_eq(game.view.preview.target_rect(), shaft_rect, "the demolish preview targets the shaft only")
	check(game.view.preview.target_valid(), "removing the shaft is allowed")
	var lobby_id := game.state.base_at(25, 0).id
	game.click_world(game.camera.screen_to_world(_cell_screen(25.5, 0)))
	await wait_frames(2)
	check(game.state.get_room(inner.id) == null, "the shaft is removed")
	check(game.state.get_room(lobby_id) != null, "the lobby stays")
	game._update_hover(_cell_screen(25.5, 0))
	check_eq(game.view.preview.target_rect(), _group_rect(16, 28), "the cell now targets the whole lobby again")


func test_lobby_demolition_names_and_outlines_the_shaft_inside_it_l3() -> void:
	var t := await _u3_tower()
	var bridge: RoomInstance = t["bridge"]
	game.set_tool(Hud.TOOL_DEMOLISH)
	var before := _state_json()
	game._update_hover(_cell_screen(46.5, 0))
	check(not game.view.preview.target_valid(), "lobby demolition is shown as refused")
	check(game.view.preview.blocker_rects().has(WorldGrid.room_rect(bridge.bay, bridge.floor_index, bridge.width, bridge.height)), "the shaft is outlined as the blocker")
	check(game.hud.cursor_tip_text().contains("Lift Shaft"), "the tip names it: %s" % game.hud.cursor_tip_text())
	game.click_world(game.camera.screen_to_world(_cell_screen(46.5, 0)))
	await wait_frames(1)
	check_eq(_state_json(), before, "nothing changed")


# --- inspector links ----------------------------------------------------------------------------

func _link_texts() -> Array[String]:
	var out: Array[String] = []
	for b: Button in game.hud.inspector_link_buttons():
		out.append(b.text)
	return out


func test_the_shaft_inspector_links_to_every_lobby_it_stands_in() -> void:
	var t := await _u3_tower()
	var bridge: RoomInstance = t["bridge"]
	game.set_tool(Hud.TOOL_SELECT)
	game.click_world(game.camera.screen_to_world(_cell_screen(51.5, 1)))
	await wait_frames(1)
	check_eq(game.selected_room_id, bridge.id, "the bridging shaft is selected")
	check_eq(_link_texts(), ["Select Lobby, bays 45–50 (1 section)", "Select Lobby, bays 52–57 (1 section)"] as Array[String], "one link per lobby, left first")
	var links := game.hud.inspector_link_buttons()
	if links.size() == 2:
		links[1].pressed.emit()
		await wait_frames(1)
		check_eq(game.selected_room_id, game.state.base_at(52, 0).id, "the link selects the right-hand lobby")
		check_eq(game.hud.info_title_text(), "Lobby", "and opens its inspector")
		check_eq(_link_texts(), ["Select Lift Shaft, floors G–2, bays 50–52"] as Array[String], "the lobby links back to its shaft")
		game.hud.inspector_link_buttons()[0].pressed.emit()
		await wait_frames(1)
		check_eq(game.selected_room_id, bridge.id, "and that link selects the shaft again")


func test_a_lobby_without_shafts_and_a_shaft_outside_lobbies_show_no_links() -> void:
	await _u3_tower()
	game.set_tool(Hud.TOOL_SELECT)
	game.click_world(game.camera.screen_to_world(_cell_screen(33.5, 0)))
	await wait_frames(1)
	check(game.hud.inspector_link_buttons().is_empty(), "lobby B has no shaft: no links")
	game.click_world(game.camera.screen_to_world(_cell_screen(29.5, 3)))
	await wait_frames(1)
	check(game.hud.inspector_link_buttons().is_empty(), "the main shaft (beside the lobbies) has no links")


func test_inspector_links_fit_the_minimum_window() -> void:
	await _u3_tower()
	await _set_window(Vector2i(1024, 720))
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = game.state.shaft_at(51, 0).id
	game._show_selected_info()
	await wait_frames(2)
	var view := Rect2(Vector2.ZERO, Vector2(tree.root.size))
	check_eq(game.hud.inspector_link_buttons().size(), 2, "both lobby links are listed")
	for b: Button in game.hud.inspector_link_buttons():
		check(b.is_visible_in_tree(), "%s is shown" % b.text)
		check(view.encloses(b.get_global_rect()), "%s fits the 1024×720 window: %s" % [b.text, b.get_global_rect()])
		# Visible without scrolling: inside the inspector's scroll area as it opens.
		var clip: Control = b.get_parent()
		while clip != null and not clip is ScrollContainer:
			clip = clip.get_parent() as Control
		if clip != null:
			check(clip.get_global_rect().encloses(b.get_global_rect()), "%s is visible in the inspector without scrolling: %s in %s" % [b.text, b.get_global_rect(), clip.get_global_rect()])


# --- build preview ------------------------------------------------------------------------------

## The screen point that places a structure `width` bays wide with its first bay at `bay`.
func _place_screen(bay: int, width: int, floor_index: int) -> Vector2:
	return _cell_screen(bay + width / 2.0, floor_index)


func test_the_build_preview_explains_the_entrance_rule_u3e() -> void:
	await _u3_tower()
	game.set_tool("lift")
	game._update_hover(_place_screen(45, 3, 0))
	check(game.view.preview.target_valid(), "a lift inside lobby bays 45-50 is allowed: %s" % game.hud.cursor_tip_text())
	check(not game.hud.cursor_tip_text().contains("occupied"), "it is not called an overlap: %s" % game.hud.cursor_tip_text())
	# The bridge already covers bay 50: a shaft at 46-48 would leave only bays 45 and 49 free.
	game._update_hover(_place_screen(46, 3, 0))
	check(not game.view.preview.target_valid(), "a shaft at 46-48 would wall the lobby off")
	check(game.hud.cursor_tip_text().contains("leave 2 free bays"), "and the tip says why: %s" % game.hud.cursor_tip_text())


func test_a_lobby_section_joins_a_neighbour_whose_edge_bay_holds_a_shaft() -> void:
	await _u3_tower()
	check(game.build_at("lift", 55, 0, 3).is_ok(), "shaft at the right edge (bays 55-57) of lobby 52-57")
	check(game._lobby_join_hint("lobby", 58, 0, 6).contains("Joins the lobby at bays 52–57"), "the join hint still finds the lobby: %s" % game._lobby_join_hint("lobby", 58, 0, 6))


# --- drawing ------------------------------------------------------------------------------------

func test_shafts_draw_above_lobbies_and_below_people() -> void:
	var t := await _u3_tower()
	var inner: RoomInstance = t["inner"]
	var v := game.view.visual(inner.id)
	check(v != null and v.get_parent() == game.view.shafts_root, "shaft visuals live in the shaft layer")
	var lobby_v := game.view.visual(game.state.base_at(25, 0).id)
	check(lobby_v != null and lobby_v.get_parent() == game.view.rooms_root, "lobby visuals in the room layer")
	var order := [game.view.rooms_root.get_index(), game.view.shafts_root.get_index(), game.view.sim_layer.get_index()]
	check(order[0] < order[1] and order[1] < order[2], "rooms, then shafts, then people: %s" % [order])


func test_a_lobby_is_drawn_around_its_shafts_with_a_cue_at_every_entrance() -> void:
	var t := await _u3_tower()
	var inner: RoomInstance = t["inner"]
	var covered := game.state.base_at(25, 0)
	var layout := game.view.lobby_layout(covered.id)
	check(layout != null, "the covered section has a shared layout")
	if layout != null:
		var px := WorldGrid.BAY_W
		check_eq(layout.cover, [Vector2((24 - 22) * px, (27 - 22) * px)] as Array[Vector2], "the shaft span is kept clear")
		var point := game.state.entrance_point(covered)
		check_eq(layout.entry_x, (point - 22 * TransportNetwork.X_UNITS_PER_BAY) * px / TransportNetwork.X_UNITS_PER_BAY, "the cue sits on the real entrance point")
	var first := game.view.lobby_layout(game.state.base_at(16, 0).id)
	check(first != null and first.door, "the group's first entrance has the revolving door")
	check(layout == null or not layout.door, "the moved entrance has an entry cue instead")
	check(game.view.lobby_layout(game.state.base_at(31, 0).id) == null, "a lobby without shafts keeps today's drawing")
	check(game.history.demolish(game.state, inner.id).is_ok(), "remove the shaft")
	await wait_frames(1)
	check(game.view.lobby_layout(covered.id) == null, "the lobby goes back to today's drawing")
	check(game.view.lobby_layout(game.state.base_at(16, 0).id) == null, "for every section")


func test_joins_across_a_covered_edge_bay_are_kept() -> void:
	await _u3_tower()
	# Shaft first, then the section laid over it (U3-A): the join must be found through the shaft.
	check(game.build_at("lift", 56, 0, 3).is_ok() and game.build_at("lobby", 58, 0).is_ok(), "a shaft over the join, then a section joined at bay 58")
	await wait_frames(1)
	var left := game.state.base_at(52, 0)
	var right := game.state.base_at(58, 0)
	check(game.view.lobby_joins(left.id) & RoomArt.JOIN_RIGHT != 0, "the left section still joins right")
	check(game.view.lobby_joins(right.id) & RoomArt.JOIN_LEFT != 0, "the right section still joins left")


func test_a_click_on_a_short_shafts_grip_selects_it_without_changing_anything() -> void:
	# At low zoom a 2-floor shaft is mostly covered by its two end grips; a click there (no drag)
	# must still reach the shaft's inspector, and its links, without resizing it.
	var t := await _u3_tower()
	var bridge: RoomInstance = t["bridge"]
	game.camera.set_zoom_level(0.47)
	game.camera.zoom = Vector2.ONE * 0.47
	game.camera.centre_on(Vector2(51.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H))
	await wait_frames(2)
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = -1
	var grip := Vector2(-1, -1)
	var rect := WorldGrid.room_rect(bridge.bay, bridge.floor_index, bridge.width, bridge.height)
	for i in 41:
		var p := game.camera.world_to_screen(Vector2(rect.get_center().x, rect.position.y + rect.size.y * i / 40.0))
		game._update_hover(p)
		if game.view.shaft_handles.end_at(p) != -1:
			grip = p
			break
	check(grip.x >= 0, "found a grip on the short shaft")
	if grip.x < 0:
		return
	var before := _state_json()
	_click(grip)
	await wait_frames(2)
	check_eq(_state_json(), before, "nothing changed")
	check_eq(game.selected_room_id, bridge.id, "the shaft is selected")
	check_eq(game.hud.inspector_link_buttons().size(), 2, "its lobby links are reachable")

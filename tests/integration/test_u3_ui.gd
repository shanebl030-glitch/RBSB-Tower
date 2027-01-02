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
	# U4: the inner shaft stands 1 bay from the main lift and the bridge 2 bays from a later shaft:
	# layouts only older versions allowed (grandfathered). A 0-bay gap stands in for them here so
	# the U3 behaviour on such towers stays tested; the 3-bay rule has its own U4 tests.
	game.rules.lift_min_gap_bays = 0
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


# --- James 8045486728: real presses across the live inspector refresh ----------------------------

## Press the left button over `b`, keep it down across a live inspector refresh (the 0.25 s
## timer in GameController._process, and one forced refresh to be sure), release at the very same
## point. Returns after two frames.
func _press_across_refresh(b: Button, hold_ms: int = 350) -> void:
	var p := b.get_global_rect().get_center()
	_motion(p, p, 0)
	_mouse_button(p, true)
	await tree.create_timer(hold_ms / 1000.0).timeout
	game._show_selected_info()
	await wait_frames(1)
	_mouse_button(p, false)
	await wait_frames(2)


func _select_by_click(bay: float, floor_index: int) -> void:
	game.set_tool(Hud.TOOL_SELECT)
	game.click_world(game.camera.screen_to_world(_cell_screen(bay, floor_index)))
	await wait_frames(2)


func test_inspector_links_take_a_real_click_held_across_a_live_refresh() -> void:
	var t := await _u3_tower()
	var bridge: RoomInstance = t["bridge"]
	var left_lobby := game.state.base_at(45, 0).id
	var right_lobby := game.state.base_at(52, 0).id
	for running: bool in [false, true]:
		game.set_speed(SimClock.Speed.NORMAL if running else SimClock.Speed.PAUSED)
		var when := "time running" if running else "paused"
		# Shaft -> right-hand lobby (the second of two links).
		await _select_by_click(51.5, 1)
		check_eq(game.selected_room_id, bridge.id, "%s: the bridging shaft is selected" % when)
		var links := game.hud.inspector_link_buttons()
		check_eq(links.size(), 2, "%s: two lobby links" % when)
		if links.size() != 2:
			return
		var first := links[0]
		game._show_selected_info()
		await wait_frames(1)
		check(game.hud.inspector_link_buttons().size() == 2 and game.hud.inspector_link_buttons()[0] == first,
				"%s: an unchanged refresh keeps the same link controls" % when)
		await _press_across_refresh(links[1])
		check_eq(game.selected_room_id, right_lobby, "%s: the held click selects the right-hand lobby" % when)
		# Lobby -> shaft (the other direction).
		var back := game.hud.inspector_link_buttons()
		check_eq(back.size(), 1, "%s: the lobby links back to its shaft" % when)
		if back.size() == 1:
			await _press_across_refresh(back[0])
			check_eq(game.selected_room_id, bridge.id, "%s: the held click selects the shaft again" % when)
		# Shaft -> left-hand lobby (the first link): the right target, not just any lobby.
		links = game.hud.inspector_link_buttons()
		if links.size() == 2:
			await _press_across_refresh(links[0])
			check_eq(game.selected_room_id, left_lobby, "%s: the first link selects the left-hand lobby" % when)
	game.set_speed(SimClock.Speed.PAUSED)


func test_inspector_links_follow_a_layout_change_and_still_take_a_held_click() -> void:
	var t := await _u3_tower()
	var right_lobby := game.state.base_at(52, 0).id
	await _select_by_click(54.5, 0)
	check_eq(game.selected_room_id, right_lobby, "the right-hand lobby is selected")
	check_eq(_link_texts(), ["Select Lift Shaft, floors G–2, bays 50–52"] as Array[String], "one shaft link")
	# A second shaft is built in the lobby while its inspector is open: the next refresh lists it.
	var second := game.build_at("lift", 55, 0, 2)
	check(second.is_ok(), "second shaft at 55-57: %s" % second.message)
	game._show_selected_info()
	await wait_frames(1)
	check_eq(_link_texts(), ["Select Lift Shaft, floors G–2, bays 50–52", "Select Lift Shaft, floors G–1, bays 55–57"] as Array[String],
			"the refresh lists both shafts, left first")
	var links := game.hud.inspector_link_buttons()
	if links.size() == 2:
		await _press_across_refresh(links[1])
		check_eq(game.selected_room_id, second.room.id, "the held click on the new link selects the new shaft")
	check(t["bridge"] != null, "fixture")


func test_lift_buttons_take_a_real_click_held_across_a_live_refresh() -> void:
	var t := await _u3_tower()
	var bridge: RoomInstance = t["bridge"]
	await _select_by_click(51.5, 1)
	var b: Button = game.hud.lift_buttons["extend_up"]
	check(not b.disabled, "extend up is allowed")
	await _press_across_refresh(b)
	check_eq(game.state.get_room(bridge.id).top_floor(), 3, "the held click extends the shaft by one floor")


# --- James 8045486728: §12.4 placement feedback ----------------------------------------------------

func test_a_valid_shaft_inside_a_lobby_says_so_and_that_the_lobby_is_unchanged() -> void:
	await _u3_tower()
	game.set_tool("lift")
	game._update_hover(_place_screen(45, 3, 0))
	var tip := game.hud.cursor_tip_text()
	check(game.view.preview.target_valid(), "allowed: %s" % tip)
	check(tip.contains("Inside Lobby, bays 45–50."), "the tip names the lobby and its bays: %s" % tip)
	check(tip.contains("The lobby is unchanged."), "and says the lobby is unchanged: %s" % tip)
	check(tip.contains("-$64,000"), "the shaft price only: %s" % tip)
	# Outside any lobby: no such line.
	game._update_hover(_place_screen(59, 3, 0))
	check(not game.hud.cursor_tip_text().contains("Inside Lobby"), "a shaft outside lobbies says nothing about one: %s" % game.hud.cursor_tip_text())


func test_a_shaft_across_two_lobbies_names_both() -> void:
	var t := await _u3_tower()
	check(game.demolish_room(t["bridge"].id).is_ok(), "remove the bridging shaft")
	game.set_tool("lift")
	game._update_hover(_place_screen(50, 3, 0))
	var tip := game.hud.cursor_tip_text()
	check(game.view.preview.target_valid(), "a shaft across the gap is allowed: %s" % tip)
	check(tip.contains("Inside Lobby, bays 45–50 and Lobby, bays 52–57."), "both lobbies are named, left first: %s" % tip)
	check(tip.contains("The lobbies are unchanged."), "and both stay unchanged: %s" % tip)


func test_a_lobby_laid_around_a_shaft_says_the_shaft_is_unchanged() -> void:
	await _u3_tower()
	check(game.build_at("lift", 59, 0, 2).is_ok(), "a lone shaft at 59-61")
	game.set_tool("lobby")
	game._update_hover(_place_screen(58, 6, 0))
	var tip := game.hud.cursor_tip_text()
	check(game.view.preview.target_valid(), "a lobby around the shaft is allowed: %s" % tip)
	check(tip.contains("Around Lift Shaft, floors G–1, bays 59–61."), "the tip names the shaft: %s" % tip)
	check(tip.contains("The shaft is unchanged."), "and says it is unchanged: %s" % tip)


func _rect_of(r: RoomInstance) -> Rect2:
	return WorldGrid.room_rect(r.bay, r.floor_index, r.width, r.height)


func test_a_refused_placement_names_and_outlines_every_structure_in_the_way() -> void:
	await _u3_tower()
	var office := game.state.base_at(26, 1)
	var main_lift := game.state.shaft_at(28, 1)
	game.set_tool("lift")
	# Bays 26-28 on floor 1: an office (base layer) and the main lift (shaft layer). Since U4 a
	# shaft may pass the office, so only the lift is in the way.
	game._update_hover(_place_screen(26, 3, 1))
	check(not game.view.preview.target_valid(), "refused")
	var rects := game.view.preview.blocker_rects()
	check(not rects.has(_rect_of(office)), "the office is not outlined (U4): %s" % [rects])
	check(rects.has(_rect_of(main_lift)), "the lift shaft is outlined: %s" % [rects])
	check(not game.hud.cursor_tip_text().contains("Office Suite"), "the office is not named: %s" % game.hud.cursor_tip_text())
	check(game.hud.cursor_tip_text().contains("Space is occupied by Lift Shaft"),
			"and the tip names the one structure outlined: %s" % game.hud.cursor_tip_text())
	# Stairs may stand in a lobby since IS1, but never in a lift shaft: the shaft is the blocker.
	game.set_tool("stairs")
	game._update_hover(_place_screen(28, 2, 1))
	check(not game.view.preview.target_valid(), "stairs in a lift shaft are refused")
	check(game.view.preview.blocker_rects().has(_rect_of(main_lift)), "the shaft is outlined: %s" % [game.view.preview.blocker_rects()])
	check(game.hud.cursor_tip_text().contains("Lift Shaft"), "and named: %s" % game.hud.cursor_tip_text())
	# A valid placement outlines nothing.
	game.set_tool("lift")
	game._update_hover(_place_screen(45, 3, 0))
	check(game.view.preview.blocker_rects().is_empty(), "a valid placement has no blockers")


func test_a_shaft_in_a_lobby_extends_up_through_an_office_since_u4() -> void:
	# Regression guard (U2 path) for a shaft standing in a lobby. Before U4 the office on floor 1
	# stopped it; now the shaft passes through and the office is unchanged.
	var t := await _u3_tower()
	var inner: RoomInstance = t["inner"]
	var office := game.state.base_at(24, 1)
	var office_before := office.copy()
	var plan := ShaftResizePlan.make(game.state, inner.id, ShaftResizePlan.End.TOP, 1)
	check(plan.changed and plan.blocker_id == -1, "the office no longer stops it: %s" % plan.reason)
	check(game.history.resize(game.state, inner.id, plan.bottom, plan.height).is_ok(), "the extension commits")
	check(game.state.base_at(24, 1).equals(office_before), "the office is exactly as it was")
	check(game.state.verify_integrity().is_empty(), "and the tower is valid")


func test_select_hover_on_a_shared_cell_says_the_shaft_is_inside_the_lobby_12_5() -> void:
	await _u3_tower()
	game.set_tool(Hud.TOOL_SELECT)
	game._update_hover(_cell_screen(51.5, 0))
	check_eq(game.hud.cursor_tip_text(), "Lift Shaft, floors G–2 (inside Lobby, bays 45–50 and Lobby, bays 52–57)", "the bridging shaft's tip")
	game._update_hover(_cell_screen(25.5, 0))
	check_eq(game.hud.cursor_tip_text(), "Lift Shaft, floors B1–G (inside Lobby, bays 16–27)", "the inner shaft's tip")
	game._update_hover(_cell_screen(29.5, 3))
	check_eq(game.hud.cursor_tip_text(), "", "a shaft outside lobbies shows no tip, as before")
	game._update_hover(_cell_screen(46.5, 0))
	check_eq(game.hud.cursor_tip_text(), "", "a lobby bay shows no tip, as before")


func test_a_grip_on_a_shaft_in_lobbies_still_says_which_lobbies_12_5() -> void:
	var t := await _u3_tower()
	var bridge: RoomInstance = t["bridge"]
	game.camera.set_zoom_level(0.47)
	game.camera.zoom = Vector2.ONE * 0.47
	game.camera.centre_on(Vector2(51.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H))
	await wait_frames(2)
	game.set_tool(Hud.TOOL_SELECT)
	var rect := WorldGrid.room_rect(bridge.bay, bridge.floor_index, bridge.width, bridge.height)
	var found := false
	for i in 41:
		var p := game.camera.world_to_screen(Vector2(rect.get_center().x, rect.position.y + rect.size.y * i / 40.0))
		game._update_hover(p)
		if game.view.shaft_handles.hot_end != -1:
			found = true
			break
	check(found, "a grip is under the pointer")
	var tip := game.hud.cursor_tip_text()
	check(tip.contains("Drag to extend or shorten the shaft at this end."), "the grip hint: %s" % tip)
	check(tip.contains("Lift Shaft, floors G–2 (inside Lobby, bays 45–50 and Lobby, bays 52–57)"), "and the shaft's lobbies: %s" % tip)


# --- Shano: live status above the buttons, in a fixed-height block ------------------------------

func test_lift_live_status_sits_above_the_buttons_and_never_moves_them() -> void:
	var t := await _u3_tower()
	await _set_window(Vector2i(1024, 720))
	var bridge: RoomInstance = t["bridge"]
	# Give the bridging shaft passengers: offices on floors 1-2 over a widened right-hand lobby.
	for spec: Array in [["lobby", 58, 0], ["office", 53, 1]]:
		var built := game.build_at(spec[0], spec[1], spec[2])
		check(built.is_ok(), "%s at %d, floor %d for the bridging shaft: %s" % [spec[0], spec[1], spec[2], built.message])
	game.sim.stage_full_occupancy()
	game.run_ticks(8 * 3600 - game.state.clock.seconds if game.state.clock.seconds < 8 * 3600 else 0)
	await _select_by_click(51.5, 1)
	check_eq(game.selected_room_id, bridge.id, "the bridging shaft is selected")
	var live := game.hud.live_label()
	var links := game.hud.inspector_link_buttons()
	check(live.is_visible_in_tree() and links.size() == 2, "live block and links are shown")
	if links.size() != 2:
		return
	await wait_frames(2)
	check(live.get_global_rect().end.y <= links[0].get_global_rect().position.y + 0.5, "the live status is above the links: %s / %s" % [live.get_global_rect(), links[0].get_global_rect()])
	var clip: Control = live.get_parent()
	while clip != null and not clip is ScrollContainer:
		clip = clip.get_parent() as Control
	if clip != null:
		check(clip.get_global_rect().encloses(live.get_global_rect()), "the live status is visible without scrolling at 1024×720")
	var link_y := links[1].get_global_rect().position.y
	var lift_y: float = game.hud.lift_buttons["extend_up"].get_global_rect().position.y
	var demolish_y := game.hud.info_demolish_button().get_global_rect().position.y
	var texts: Dictionary[String, bool] = {}
	var moved := 0
	var over := 0
	for i in 120: # two game minutes per refresh: the car moves, doors open and close, queues change
		game.run_ticks(120)
		game._show_selected_info()
		await wait_frames(1)
		texts[game.hud.live_text()] = true
		if absf(links[1].get_global_rect().position.y - link_y) > 0.5 \
				or absf(game.hud.lift_buttons["extend_up"].get_global_rect().position.y - lift_y) > 0.5 \
				or absf(game.hud.info_demolish_button().get_global_rect().position.y - demolish_y) > 0.5:
			moved += 1
		if live.get_line_count() > live.max_lines_visible:
			over += 1
	check(texts.size() >= 3, "the live text really changed (%d different texts)" % texts.size())
	check_eq(moved, 0, "no button moved while the live text changed")
	check_eq(over, 0, "the live text always fit its reserved lines")
	check(game.hud.inspector_link_buttons().size() == 2 and game.hud.inspector_link_buttons()[1] == links[1], "the same link buttons throughout")


func test_room_live_status_fits_its_reserved_block_in_every_state() -> void:
	await _u3_tower()
	await _set_window(Vector2i(1024, 720))
	game.sim.stage_full_occupancy()
	var office := game.state.base_at(20, 1)
	var cafe := game.state.base_at(10, 0)
	for r: RoomInstance in [office, cafe]:
		game.selected_room_id = r.id
		game._show_selected_info()
		await wait_frames(2)
		var live := game.hud.live_label()
		var reserved := live.size.y
		check(live.max_lines_visible > 0, "%s reserves live lines" % r.type_id)
		for i in 40:
			game.run_ticks(900)
			game._show_selected_info()
			await wait_frames(1)
			check(live.get_line_count() <= live.max_lines_visible, "%s: %d lines fit %d: %s" % [r.type_id, live.get_line_count(), live.max_lines_visible, live.text])
			check(absf(live.size.y - reserved) < 0.5, "%s: the block keeps its height (%.1f, first %.1f, %d lines: %s)" % [r.type_id, live.size.y, reserved, live.get_line_count(), live.text.replace("\n", " | ")])
	# The longest texts a room can show (cut off, unreachable) fit too.
	game.selected_room_id = office.id
	game._show_selected_info()
	await wait_frames(1)
	var worst := "\n".join(RoomStatus.longest_lines(game.rules.get_type("office")))
	game.hud.live_label().text = worst
	await wait_frames(1)
	check(game.hud.live_label().get_line_count() <= game.hud.live_label().max_lines_visible, "the longest office text fits: %d of %d" % [game.hud.live_label().get_line_count(), game.hud.live_label().max_lines_visible])
	# A lobby has no live figures: no block.
	game.selected_room_id = game.state.base_at(33, 0).id
	game._show_selected_info()
	await wait_frames(1)
	check(not game.hud.live_label().visible, "a lobby has no live block")

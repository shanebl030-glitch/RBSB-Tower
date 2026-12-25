## U1: docked construction strip and inspector column, camera view area and pan gestures.
## Drives the real game scene through the viewport at the agreed window sizes and UI scales.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("u1_saves")
var SETTINGS := TestCase.scratch("u1_settings.cfg")

## Physical window sizes: minimum, 1600×900, Shano's 2560×1600, 4K and an ultrawide.
const SIZES: Array[Vector2i] = [Vector2i(1024, 720), Vector2i(1600, 900), Vector2i(2560, 1600),
		Vector2i(3840, 2160), Vector2i(3440, 1440)]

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


func _overlap(a: Rect2, b: Rect2) -> bool:
	var i := a.intersection(b)
	return i.size.x > 0.5 and i.size.y > 0.5


func _docked() -> Array[Control]:
	return [game.hud.top_bar, game.hud.right_column, game.hud.bottom_strip]


# --- layout -----------------------------------------------------------------------------------

func test_docked_areas_never_cover_the_world_view_at_any_size_or_scale() -> void:
	await _start()
	for size: Vector2i in SIZES:
		for ui_scale: float in SettingsStore.UI_SCALES:
			await _set_window(size, ui_scale)
			var label := "%s at UI scale %.1f" % [size, ui_scale]
			var vp := tree.root.get_visible_rect()
			var world := game.hud.world_rect()
			check(world.size.x >= 480.0 and world.size.y >= 400.0, "%s: tower area large enough (%s in %s)" % [label, world, vp])
			check(vp.encloses(world), "%s: tower area inside the window" % label)
			for c: Control in _docked():
				var r := c.get_global_rect()
				check(c.is_visible_in_tree(), "%s: %s shown" % [label, c.name])
				check(vp.grow(0.5).encloses(r), "%s: %s inside the window (%s)" % [label, c.name, r])
				check(not _overlap(r, world), "%s: %s does not cover the tower area (%s vs %s)" % [label, c.name, r, world])
			check(not _overlap(game.hud.right_column.get_global_rect(), game.hud.bottom_strip.get_global_rect()),
					"%s: inspector column and strip do not overlap" % label)
			# Every tool fully visible: inside the strip and the visible part of its row (not
			# scrolled out of sight), and not under any other control such as the clock.
			var strip := game.hud.bottom_strip.get_global_rect().grow(0.5)
			var row := game.hud._tool_scroll.get_global_rect().grow(0.5)
			var time_rect := game.hud.time_panel.get_global_rect()
			for id: String in game.hud.tool_buttons:
				var r := game.hud.tool_buttons[id].get_global_rect()
				check(strip.encloses(r) and row.encloses(r), "%s: tool %s fully visible in the strip (%s, row %s)" % [label, id, r, row])
				check(not _overlap(r, time_rect), "%s: tool %s not under the clock (%s vs %s)" % [label, id, r, time_rect])
			for sp: int in game.hud.speed_buttons:
				check(vp.encloses(game.hud.speed_buttons[sp].get_global_rect()), "%s: speed %d inside the window" % [label, sp])
				check(not _overlap(game.hud.speed_buttons[sp].get_global_rect(), world), "%s: speed %d outside the tower area" % [label, sp])
			check(not _overlap(time_rect, world), "%s: clock outside the tower area" % label)
			check(game.hud.right_column.get_global_rect().grow(0.5).encloses(game.hud.info_scroll.get_global_rect()),
					"%s: inspector inside its column" % label)
			check(game.camera.view_rect.is_equal_approx(world), "%s: camera uses the tower area (%s vs %s)" % [label, game.camera.view_rect, world])


func test_a_tall_inspector_scrolls_inside_its_column() -> void:
	await _start()
	await _set_window(Vector2i(1024, 720))
	game.build_at("lift", 30, -3, 20)
	var lift := game.state.room_at(31, 5)
	check(lift != null, "lift built")
	if lift == null:
		return
	# Deterministic fixture: nothing is selected, so the controller's 0.25 s live refresh of the
	# selected room cannot replace this synthetic 30-line text while the frames run (that race
	# made this test flaky in James's U1 rerun). The scroll behaviour is what is under test.
	game.selected_room_id = -1
	game.hud.show_room_info(game.state, lift)
	# The live block has a fixed height since U3 (Shano: live status above the buttons), so the
	# synthetic 30 lines go in the details text, which is not capped.
	game.hud._set_info_text("Lift Shaft", "Live line\n".repeat(30), true)
	await wait_frames(4)
	check(game.hud.info_text().count("Live line") == 30, "the synthetic inspector text is still shown")
	var column := game.hud.right_column.get_global_rect().grow(0.5)
	check(column.encloses(game.hud.info_scroll.get_global_rect()), "inspector scroll area inside the column")
	check(not _overlap(game.hud.info_scroll.get_global_rect(), game.hud.bottom_strip.get_global_rect()), "inspector never covers the strip")
	check(game.hud.info_scroll.get_v_scroll_bar().max_value > game.hud.info_scroll.size.y, "tall inspector content scrolls")


func test_clicks_on_docked_areas_never_build_or_select() -> void:
	await _start()
	for size: Vector2i in [Vector2i(1024, 720), Vector2i(2560, 1600)]:
		await _set_window(size)
		for tool: String in [Hud.TOOL_SELECT, "lobby", "lift", Hud.TOOL_DEMOLISH]:
			game.set_tool(tool)
			await wait_frames(1)
			var before := _state_json()
			var strip := game.hud.bottom_strip.get_global_rect()
			var column := game.hud.right_column.get_global_rect()
			# Blank parts of the strip (its far end, between groups) and of the column (its bottom).
			for p: Vector2 in [Vector2(strip.end.x - 3.0, strip.get_center().y), Vector2(strip.position.x + 2.0, strip.end.y - 2.0),
					Vector2(column.get_center().x, column.end.y - 6.0), Vector2(column.position.x + 3.0, column.get_center().y)]:
				_click(p)
				_drag(p, Vector2(-60, -40))
			await wait_frames(1)
			check_eq(_state_json(), before, "%s %s: clicks and drags on docked UI change nothing" % [size, tool])


# --- camera -----------------------------------------------------------------------------------

func test_every_edge_of_the_plot_can_be_brought_into_the_tower_area() -> void:
	await _start()
	var plot := WorldGrid.plot_rect(game.rules.plot_width, game.rules.floor_count, game.rules.basement_floors)
	for size: Vector2i in SIZES:
		await _set_window(size)
		for z: float in [CameraController.MIN_ZOOM, 0.6, 1.0, CameraController.MAX_ZOOM]:
			game.camera.set_zoom_level(z)
			game.camera.zoom = Vector2.ONE * z
			var area := game.hud.world_rect()
			var label := "%s zoom %.2f" % [size, z]
			# Push the camera to each extreme; the plot's edge on that side must be inside the area.
			game.camera.position = Vector2(game.camera.position.x, 1e6)
			game.camera.clamp_now()
			check(game.camera.world_to_screen(Vector2(plot.position.x, plot.end.y)).y <= area.end.y + 0.5,
					"%s: deepest basement reachable above the strip" % label)
			game.camera.position = Vector2(game.camera.position.x, -1e6)
			game.camera.clamp_now()
			check(game.camera.world_to_screen(plot.position).y >= area.position.y - 0.5, "%s: top floor reachable below the top bar" % label)
			game.camera.position = Vector2(1e6, game.camera.position.y)
			game.camera.clamp_now()
			check(game.camera.world_to_screen(plot.end).x <= area.end.x + 0.5, "%s: right edge reachable left of the inspector" % label)
			game.camera.position = Vector2(-1e6, game.camera.position.y)
			game.camera.clamp_now()
			check(game.camera.world_to_screen(plot.position).x >= area.position.x - 0.5, "%s: left edge reachable" % label)


func test_screen_world_mapping_matches_the_canvas_transform() -> void:
	await _start()
	for size: Vector2i in [Vector2i(1024, 720), Vector2i(3840, 2160)]:
		for ui_scale: float in [1.0, 0.8]:
			await _set_window(size, ui_scale)
			game.camera.set_zoom_level(1.7)
			await wait_frames(40)
			var inv := game.camera.get_canvas_transform().affine_inverse()
			var area := game.hud.world_rect()
			for p: Vector2 in [area.position + Vector2(5, 5), area.get_center(), area.end - Vector2(5, 5)]:
				var expect := inv * p
				check(game.camera.screen_to_world(p).distance_to(expect) < 0.5, "%s/%.1f: screen_to_world(%s) matches the canvas" % [size, ui_scale, p])
				check(game.camera.world_to_screen(expect).distance_to(p) < 0.5, "%s/%.1f: world_to_screen round trip" % [size, ui_scale])


func test_zoom_keeps_the_point_under_the_cursor_and_home_centres_the_area() -> void:
	await _start()
	for size: Vector2i in [Vector2i(1024, 720), Vector2i(2560, 1600), Vector2i(3440, 1440)]:
		await _set_window(size)
		game.camera.set_zoom_level(1.0)
		game.camera.zoom = Vector2.ONE
		game.camera.centre_on(Vector2(game.rules.plot_width * WorldGrid.BAY_W * 0.5, -WorldGrid.FLOOR_H * 30.0))
		var area := game.hud.world_rect()
		# Near the inspector edge and near the strip: the places the old centring got wrong.
		for cursor: Vector2 in [Vector2(area.end.x - 30.0, area.get_center().y), Vector2(area.get_center().x, area.end.y - 30.0)]:
			var anchor := game.camera.screen_to_world(cursor)
			_wheel(cursor, true)
			await wait_frames(45)
			check(game.camera.screen_to_world(cursor).distance_to(anchor) < 1.0, "%s: zoom in anchored at %s" % [size, cursor])
			anchor = game.camera.screen_to_world(cursor)
			_wheel(cursor, false)
			await wait_frames(45)
			check(game.camera.screen_to_world(cursor).distance_to(anchor) < 1.0, "%s: zoom out anchored at %s" % [size, cursor])
		game.camera.reset_view(true)
		await wait_frames(2)
		var home := game.camera.home_point()
		check(game.camera.world_to_screen(home).distance_to(game.hud.world_rect().get_center()) < 1.0,
				"%s: Home centres the tower area, not the window" % size)


func test_resizing_keeps_the_view_centred_on_the_same_world_point() -> void:
	await _start()
	await _set_window(Vector2i(1600, 900))
	var focus := Vector2(40 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 12.0)
	game.camera.centre_on(focus)
	for size: Vector2i in [Vector2i(1024, 720), Vector2i(3840, 2160), Vector2i(2560, 1600)]:
		await _set_window(size)
		check(game.camera.screen_to_world(game.hud.world_rect().get_center()).distance_to(focus) < 1.0,
				"%s: the tower-area centre stays on the same world point after resizing" % size)


# --- gestures ---------------------------------------------------------------------------------

func test_select_left_drag_pans_in_all_directions_and_a_still_click_inspects() -> void:
	await _start()
	game.build_at("lobby", 20, 0)
	game.set_tool(Hud.TOOL_SELECT)
	for z: float in [0.5, 1.0, 2.0]:
		game.camera.set_zoom_level(z)
		game.camera.zoom = Vector2.ONE * z
		game.camera.centre_on(Vector2(40 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 8.0))
		for d: Vector2 in [Vector2(80, 0), Vector2(-80, 0), Vector2(0, 60), Vector2(0, -60)]:
			game.selected_room_id = -1
			var start := game.hud.world_rect().get_center()
			var world_before := game.camera.screen_to_world(start)
			_drag(start, d)
			await wait_frames(1)
			# Dragging carries the world with the pointer: the grabbed point ends under the cursor.
			check(game.camera.screen_to_world(start + d).distance_to(world_before) < 0.6,
					"zoom %.1f drag %s: grabbed point follows the pointer" % [z, d])
			check_eq(game.selected_room_id, -1, "zoom %.1f drag %s: a drag does not inspect" % [z, d])
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.centre_on(Vector2(24 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.0))
	await wait_frames(1)
	var lobby_at := _cell_screen(22, 0)
	var cam_before := game.camera.position
	_drag(lobby_at, Vector2(3, 2), 2) # hand jitter under the threshold
	await wait_frames(1)
	check(game.selected_room_id != -1, "a click with a little jitter still inspects")
	check(game.camera.position.is_equal_approx(cam_before), "jitter under the threshold does not pan")


func test_space_drag_pans_in_build_tools_without_building_or_pausing() -> void:
	await _start()
	for tool: String in ["lobby", "office", "lift", Hud.TOOL_DEMOLISH]:
		game.build_at("lobby", 20, 0)
		game.set_tool(tool)
		await wait_frames(1)
		var speed: int = game.speed
		var before := _state_json()
		var start := _cell_screen(22, 0)
		var world_before := game.camera.screen_to_world(start)
		_key_event(KEY_SPACE, true)
		_drag(start, Vector2(-90, -50))
		_key_event(KEY_SPACE, false)
		await wait_frames(2)
		check_eq(_state_json(), before, "%s: Space+drag builds or demolishes nothing" % tool)
		check(game.camera.screen_to_world(start + Vector2(-90, -50)).distance_to(world_before) < 0.6, "%s: Space+drag pans" % tool)
		check_eq(game.speed, speed, "%s: Space used for panning does not toggle pause" % tool)
		check(not game.is_dragging_lift(), "%s: no lift drag left behind" % tool)
		check_eq(game.current_tool, tool, "%s: tool kept" % tool)
		game.camera.centre_on(Vector2(24 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.0))


func test_space_tap_still_toggles_pause_and_panning_works_while_paused() -> void:
	await _start()
	check_eq(game.speed, SimClock.Speed.PAUSED, "starts paused")
	_key_event(KEY_SPACE, true)
	_key_event(KEY_SPACE, false)
	await wait_frames(1)
	check(game.speed != SimClock.Speed.PAUSED, "a Space tap unpauses")
	_key_event(KEY_SPACE, true)
	_key_event(KEY_SPACE, false)
	await wait_frames(1)
	check_eq(game.speed, SimClock.Speed.PAUSED, "a second tap pauses")
	var t0 := game.state.clock.seconds
	game.set_tool(Hud.TOOL_SELECT)
	var start := game.hud.world_rect().get_center()
	var w := game.camera.screen_to_world(start)
	_drag(start, Vector2(50, 30))
	await wait_frames(10)
	check(game.camera.screen_to_world(start + Vector2(50, 30)).distance_to(w) < 0.6, "panning works while paused")
	check_eq(game.state.clock.seconds, t0, "panning does not run the clock")


func test_build_tools_keep_left_click_building_and_never_pan() -> void:
	await _start()
	game.set_tool("lobby")
	var cam := game.camera.position
	var target := _cell_screen(18, 0)
	check(game.hud.world_rect().has_point(target), "target cell inside the tower area")
	_drag(target, Vector2(40, 0))
	await wait_frames(1)
	check(game.state.room_at(18, 0) != null, "a left press with the lobby tool still builds where it was pressed")
	check(game.camera.position.is_equal_approx(cam), "a left drag in a build tool does not pan")


func test_select_drag_released_over_the_strip_ends_the_pan() -> void:
	await _start()
	game.set_tool(Hud.TOOL_SELECT)
	var start := game.hud.world_rect().get_center()
	var strip := game.hud.bottom_strip.get_global_rect()
	var over := Vector2(start.x, strip.get_center().y)
	_motion(start, start, 0)
	_mouse_button(start, true)
	_motion(start, over, MOUSE_BUTTON_MASK_LEFT)
	_mouse_button(over, false)
	await wait_frames(1)
	var cam := game.camera.position
	# Later motion without a button must not keep dragging (a missed release is also recovered).
	_motion(over, start, 0)
	check(game.camera.position.is_equal_approx(cam), "the pan ended at the release")
	check(not game.is_panning(), "no pan in progress")


func test_wheel_over_the_inspector_column_does_not_zoom_the_world() -> void:
	await _start()
	var z := game.camera.target_zoom()
	var column := game.hud.right_column.get_global_rect()
	_wheel(column.get_center(), true)
	check_eq(game.camera.target_zoom(), z, "wheel over the inspector column leaves the world zoom alone")
	_wheel(game.hud.bottom_strip.get_global_rect().get_center(), true)
	check_eq(game.camera.target_zoom(), z, "wheel over the construction strip leaves the world zoom alone")
	_wheel(game.hud.top_bar.get_global_rect().get_center(), true)
	check_eq(game.camera.target_zoom(), z, "wheel over the top bar leaves the world zoom alone")


# --- pan while a wheel zoom is still easing (James's U1 review, 8023896123) -------------------
# Policy: a pan started during an eased zoom keeps the pan. The zoom carries on easing to its
# target, anchored at the pointer, so the point grabbed at the press stays under the pointer
# for the rest of the gesture and after the zoom settles. Nothing snaps back.

func _zoom_mid_ease() -> Vector2:
	await _set_window(Vector2i(1600, 900))
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.centre_on(Vector2(40 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 12))
	await wait_frames(3)
	var c := game.hud.world_rect().get_center()
	_wheel(c, true)
	await wait_frames(2)
	check(not is_equal_approx(game.camera.zoom.x, game.camera.target_zoom()), "zoom still easing when the pan starts (%.4f -> %.4f)" % [game.camera.zoom.x, game.camera.target_zoom()])
	return c


func _settle() -> void:
	await wait_frames(90)


func _check_grab_kept(label: String, grabbed: Vector2, pointer: Vector2) -> void:
	check(is_equal_approx(game.camera.zoom.x, game.camera.target_zoom()), "%s: zoom settled at its target" % label)
	check(absf(game.camera.zoom.x - 1.15) < 0.001, "%s: the wheel step still applied (zoom %.4f)" % [label, game.camera.zoom.x])
	var err := game.camera.screen_to_world(pointer).distance_to(grabbed)
	check(err < 0.6, "%s: grabbed point still under the pointer after the zoom settled (%.3f px)" % [label, err])


func test_select_drag_during_wheel_zoom_keeps_the_pan() -> void:
	await _start()
	game.set_tool(Hud.TOOL_SELECT)
	var c: Vector2 = await _zoom_mid_ease()
	var grabbed := game.camera.screen_to_world(c)
	_drag(c, Vector2(100, 80))
	await _settle()
	_check_grab_kept("Select drag", grabbed, c + Vector2(100, 80))


func test_space_drag_in_a_build_tool_during_wheel_zoom_keeps_the_pan() -> void:
	await _start()
	game.set_tool("office")
	var c: Vector2 = await _zoom_mid_ease()
	var before := _state_json()
	var grabbed := game.camera.screen_to_world(c)
	_key_event(KEY_SPACE, true)
	_drag(c, Vector2(-90, 60))
	_key_event(KEY_SPACE, false)
	await _settle()
	_check_grab_kept("Space+drag", grabbed, c + Vector2(-90, 60))
	check_eq(_state_json(), before, "Space+drag during zoom builds nothing")


func test_middle_and_right_drags_during_wheel_zoom_keep_the_pan() -> void:
	await _start()
	game.set_tool("lobby")
	for button: MouseButton in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
		var c: Vector2 = await _zoom_mid_ease()
		var grabbed := game.camera.screen_to_world(c)
		var mask := MOUSE_BUTTON_MASK_MIDDLE if button == MOUSE_BUTTON_MIDDLE else MOUSE_BUTTON_MASK_RIGHT
		var e := InputEventMouseButton.new()
		e.position = c
		e.button_index = button
		e.pressed = true
		e.button_mask = mask
		_push(e)
		var at := c
		for i in 4:
			var next := c + Vector2(120, -70) * float(i + 1) / 4.0
			_motion(at, next, mask)
			at = next
		var r := InputEventMouseButton.new()
		r.position = at
		r.button_index = button
		r.pressed = false
		_push(r)
		await _settle()
		_check_grab_kept("button %d drag" % button, grabbed, at)
		check_eq(game.current_tool, "lobby", "button %d drag keeps the tool" % button)
		game.camera.set_zoom_level(1.0)
		game.camera.zoom = Vector2.ONE


func test_touchpad_pan_gesture_during_wheel_zoom_keeps_the_pan() -> void:
	await _start()
	var c: Vector2 = await _zoom_mid_ease()
	var grabbed := game.camera.screen_to_world(c)
	var g := InputEventPanGesture.new()
	g.position = c
	g.delta = Vector2(3, 2)
	_push(g)
	# A pan gesture moves the content by -delta * 20 screen px; the cursor stays where it is, so
	# the zoom keeps easing about the cursor over the moved view.
	var after_pan := game.camera.screen_to_world(c)
	check(after_pan.distance_to(grabbed) > 40.0, "touchpad pan moved the view (%.1f px)" % after_pan.distance_to(grabbed))
	await _settle()
	_check_grab_kept("touchpad pan", after_pan, c)
	check(game.camera.screen_to_world(c).distance_to(grabbed) > 40.0, "touchpad pan not undone by the zoom")


func test_keyboard_pan_during_wheel_zoom_is_not_undone() -> void:
	await _start()
	var c: Vector2 = await _zoom_mid_ease()
	var anchor := game.camera.screen_to_world(c)
	Input.action_press("cam_right")
	await wait_frames(10)
	Input.action_release("cam_right")
	await _settle()
	var moved := game.camera.screen_to_world(c).x - anchor.x
	check(moved > 30.0, "keyboard pan kept after the zoom settled (moved %.1f px)" % moved)
	check(absf(game.camera.zoom.x - 1.15) < 0.001, "keyboard pan: zoom settled at the target")


func test_wheel_only_zoom_still_anchors_at_the_cursor() -> void:
	await _start()
	var c: Vector2 = await _zoom_mid_ease()
	var anchor := game.camera.screen_to_world(c)
	await _settle()
	check(game.camera.screen_to_world(c).distance_to(anchor) < 0.6, "pure wheel zoom keeps the cursor point")


## James's reproduction as written: 1600×900, Select, wheel up at the centre, 80 ms, drag (100, 80).
func test_james_reproduction_wheel_then_drag_after_80_ms() -> void:
	await _start()
	await _set_window(Vector2i(1600, 900))
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.centre_on(Vector2(40 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 12))
	await wait_frames(3)
	game.set_tool(Hud.TOOL_SELECT)
	var c := game.hud.world_rect().get_center()
	var w := game.camera.screen_to_world(c)
	_wheel(c, true)
	await tree.create_timer(0.08).timeout
	var grabbed := game.camera.screen_to_world(c)
	_drag(c, Vector2(100, 80))
	await wait_frames(60)
	check(game.camera.screen_to_world(c).distance_to(w) > 30.0, "the drag is not erased when the zoom settles")
	_check_grab_kept("James's reproduction", grabbed, c + Vector2(100, 80))


## Help grows with the game (P3.2 added lighting rows): at every size and UI scale its Close
## button stays on screen and every row can be reached (the rows scroll when they do not fit).
func test_help_fits_the_window_at_every_size_and_scale() -> void:
	await _start()
	for size: Vector2i in SIZES:
		for ui_scale: float in SettingsStore.UI_SCALES:
			await _set_window(size, ui_scale)
			game.open_help()
			await wait_frames(4)
			var label := "%s at UI scale %.1f" % [size, ui_scale]
			var vp := tree.root.get_visible_rect()
			var dialog := game.modal_host.find_child("HelpDialog", true, false) as Control
			check(dialog != null, "%s: Help opens" % label)
			if dialog == null:
				continue
			var close := dialog.find_child("CloseButton", true, false) as Button
			check(close != null and vp.grow(0.5).encloses(close.get_global_rect()), "%s: Close on screen (%s in %s)" % [label, close.get_global_rect() if close else Rect2(), vp])
			var rows := dialog.find_child("HelpRows", true, false) as ScrollContainer
			check(rows != null, "%s: the rows sit in a scroll area" % label)
			if rows != null:
				var grid := rows.get_child(0) as Control
				# The scroll range must cover where the rows really end, not only the grid's
				# reported minimum (Godot 4.8 rounds row heights up when laying out, 4.7.2 down).
				var extent := 0.0
				for c: Control in grid.get_children():
					extent = maxf(extent, c.position.y + c.size.y)
				check(extent <= grid.size.y + 0.5, "%s: every row lies inside the scrolled content (%.2f in %.2f)" % [label, extent, grid.size.y])
				var last := grid.get_child(grid.get_child_count() - 1) as Control
				rows.ensure_control_visible(last)
				await wait_frames(2)
				check(rows.get_global_rect().grow(0.5).encloses(last.get_global_rect()), "%s: the last row can be scrolled into view" % label)
			game.close_all_modals()
			await wait_frames(2)

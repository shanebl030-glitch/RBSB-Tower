## U2: lift-shaft end handles in the real game scene. Real mouse events drag a handle; the drag
## previews the exact floors, price and first conflict with its reason, release applies the
## largest legal span as one undoable step, and the inspector gives the same reasons as text.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("u2_saves")
var SETTINGS := TestCase.scratch("u2_settings.cfg")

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


const ZOOM := 0.6
var lift_id := -1


## Starts a game with the demo people tower (lift at bays 28-30, floors G-6; offices at bays
## 20-27 and flats at bays 31-42 on floors 1-6) in the Select tool, framed so the whole shaft and
## its handles are inside the tower area at 1600×900.
func _tower() -> RoomInstance:
	await _start()
	await _set_window(Vector2i(1600, 900))
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.history.clear()
	var lift := game.state.room_at(28, 0)
	lift_id = lift.id
	game.set_tool(Hud.TOOL_SELECT)
	game.camera.set_zoom_level(ZOOM)
	game.camera.zoom = Vector2.ONE * ZOOM
	game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 4.5))
	await wait_frames(3)
	return lift


func _select_lift() -> void:
	_click(_cell_screen(29.5, 3))
	await wait_frames(3)
	check_eq(game.selected_room_id, lift_id, "lift selected by clicking it")


func _handle(end: int) -> Vector2:
	return game.shaft_handles.handle_screen_rect(end).get_center()


## Real drag of a handle to the middle of `floor_index`, stopping before the release so the
## preview can be inspected. Returns the pointer position.
func _drag_handle_to(end: int, floor_index: int) -> Vector2:
	var from := _handle(end)
	var to := Vector2(from.x, _cell_screen(29.5, floor_index).y)
	_motion(from, from, 0)
	_mouse_button(from, true)
	var at := from
	for i in 6:
		var next := from.lerp(to, float(i + 1) / 6.0)
		_motion(at, next, MOUSE_BUTTON_MASK_LEFT)
		at = next
	await wait_frames(2)
	return at


func test_handles_appear_on_the_selected_lift_in_the_select_tool_only() -> void:
	await _tower()
	check_eq(game.shaft_handles.room_id, -1, "no handles before anything is selected or hovered")
	await _select_lift()
	check_eq(game.shaft_handles.room_id, lift_id, "handles on the selected lift")
	var area := game.hud.world_rect()
	var top := game.shaft_handles.handle_screen_rect(ShaftResizePlan.End.TOP)
	var bottom := game.shaft_handles.handle_screen_rect(ShaftResizePlan.End.BOTTOM)
	var shaft := Rect2(game.camera.world_to_screen(WorldGrid.room_rect(28, 0, 3, 7).position),
			WorldGrid.room_rect(28, 0, 3, 7).size * game.camera.zoom.x)
	check(area.encloses(top) and area.encloses(bottom), "both handles inside the tower area")
	var floor_px := WorldGrid.FLOOR_H * game.camera.zoom.x
	check(top.position.y >= shaft.position.y and top.end.y <= shaft.position.y + floor_px, "top handle on the top floor's end")
	check(bottom.end.y <= shaft.end.y and bottom.position.y >= shaft.end.y - floor_px, "bottom handle on the bottom floor's end")
	check(absf(top.get_center().x - shaft.get_center().x) < 1.0, "top handle centred on the shaft")
	game.set_tool("office")
	await wait_frames(2)
	check_eq(game.shaft_handles.room_id, -1, "no handles in a build tool")


func test_hovering_a_lift_in_select_shows_its_handles() -> void:
	await _tower()
	# Hover follows the real pointer each frame; headless runs have none, so drive it directly
	# (as test_game_flow does). The real-input QA scenario covers it with an actual pointer.
	var p := _cell_screen(29.5, 2)
	game._update_hover(p)
	check_eq(game.shaft_handles.room_id, lift_id, "hover shows the handles")
	var grip := game.shaft_handles.handle_screen_rect(ShaftResizePlan.End.TOP).get_center()
	game._update_hover(grip)
	check_eq(game.shaft_handles.hot_end, ShaftResizePlan.End.TOP, "pointer on the top handle highlights it")
	check(game.hud.cursor_tip_text().contains("Drag"), "tip explains the handle: %s" % game.hud.cursor_tip_text())
	game._update_hover(_cell_screen(12, 3))
	check_eq(game.shaft_handles.room_id, -1, "moving away hides them")


func test_handles_keep_a_usable_size_at_every_zoom() -> void:
	await _tower()
	await _select_lift()
	for z: float in [0.3, 0.6, 1.0, 2.0]:
		game.camera.set_zoom_level(z)
		game.camera.zoom = Vector2.ONE * z
		game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.5))
		await wait_frames(2)
		var r := game.shaft_handles.handle_screen_rect(ShaftResizePlan.End.TOP)
		check(r.size.x >= 28.0 and r.size.y >= 16.0, "zoom %.1f: handle %.0f×%.0f px" % [z, r.size.x, r.size.y])


func test_dragging_the_top_handle_previews_then_extends_as_one_undoable_step() -> void:
	await _tower()
	await _select_lift()
	var before := _state_json()
	var balance := game.state.balance
	var at := await _drag_handle_to(ShaftResizePlan.End.TOP, 8)
	var plan := game.shaft_handles.plan
	check(plan != null, "a preview is shown during the drag")
	if plan == null:
		return
	check_eq([plan.bottom, plan.height], [0, 9], "preview spans G-8")
	check_eq(plan.money_delta, -2 * 12000, "preview price for two floors")
	var tip := game.hud.cursor_tip_text()
	check(tip.contains("G–8") and tip.contains(Money.format(plan.money_delta)), "tip shows floors and price: %s" % tip)
	check_eq(_state_json(), before, "nothing changes before the release")
	check_eq(game.selected_room_id, lift_id, "selection kept during the drag")
	_mouse_button(at, false)
	await wait_frames(2)
	var lift := game.state.get_room(lift_id)
	check_eq([lift.floor_index, lift.top_floor()], [0, 8], "release extends to G-8")
	check_eq(game.state.balance, balance - 2 * 12000, "charged exactly the previewed price")
	check(game.shaft_handles.plan == null, "preview gone after the release")
	check_eq(game.selected_room_id, lift_id, "still selected, no inspect click elsewhere")
	_key(KEY_Z, true)
	await wait_frames(2)
	check_eq(_state_json(), before, "one Ctrl+Z restores the tower and money")
	_key(KEY_Y, true)
	await wait_frames(2)
	check_eq(game.state.get_room(lift_id).top_floor(), 8, "redo extends again")


func test_a_unit_in_the_way_is_shown_before_release_and_nothing_changes() -> void:
	await _tower()
	# Stairs resting on the shaft top (an office no longer blocks a shaft since U4).
	var blocker := game.build_at("stairs", 28, 7).room # bays 28-29 on floors 7-8
	check(blocker != null, "blocking stairs built")
	game.history.clear()
	await _select_lift()
	var before := _state_json()
	var at := await _drag_handle_to(ShaftResizePlan.End.TOP, 9)
	var plan := game.shaft_handles.plan
	check(plan != null and not plan.changed, "preview says nothing can be added")
	check_eq(plan.blocked_floor if plan != null else 0, 7, "first conflicting floor is 7")
	check_eq(plan.blocker_id if plan != null else -1, blocker.id, "the stairs are highlighted")
	var tip := game.hud.cursor_tip_text()
	check(tip.contains("Stairs on floor 7 is in the way"), "tip gives the reason before release: %s" % tip)
	_mouse_button(at, false)
	await wait_frames(2)
	check_eq(_state_json(), before, "nothing changed")
	check(game.hud.toasts.latest_text().contains("Stairs on floor 7 is in the way"), "the reason is also toasted")
	check(not game.history.can_undo(), "no undo step recorded")


func test_a_partial_extension_is_obvious_before_release_and_commits_the_legal_part() -> void:
	await _tower()
	await _select_lift()
	game.state.balance = 2 * 12000 + 500
	var at := await _drag_handle_to(ShaftResizePlan.End.TOP, 9)
	var plan := game.shaft_handles.plan
	check(plan != null and plan.partial(), "preview is partial")
	var tip := game.hud.cursor_tip_text()
	check(tip.contains("G–8") and tip.contains("stops at"), "tip shows the reachable span and that it stops: %s" % tip)
	check(tip.contains("Not enough money"), "tip gives the reason: %s" % tip)
	var x0 := game.camera.world_to_screen(Vector2(28 * WorldGrid.BAY_W, 0)).x
	var x1 := game.camera.world_to_screen(Vector2(31 * WorldGrid.BAY_W, 0)).x
	var tip_rect := game.hud._tip.get_global_rect()
	check(tip_rect.end.x <= x0 or tip_rect.position.x >= x1, "the tip stays off the shaft column, so the blocked floor stays visible")
	_mouse_button(at, false)
	await wait_frames(2)
	check_eq(game.state.get_room(lift_id).top_floor(), 8, "the legal part is committed")


func test_dragging_the_bottom_handle_into_the_basement_and_shortening() -> void:
	await _tower()
	# Frame lower so B2 is inside the tower area (a release over the strip would cancel).
	game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.0))
	await wait_frames(2)
	await _select_lift()
	var at := await _drag_handle_to(ShaftResizePlan.End.BOTTOM, -2)
	_mouse_button(at, false)
	await wait_frames(2)
	check_eq(game.state.get_room(lift_id).floor_index, -2, "extended down to B2")
	at = await _drag_handle_to(ShaftResizePlan.End.TOP, 4)
	var plan := game.shaft_handles.plan
	check(plan != null and plan.money_delta > 0, "shortening previews a refund")
	check(game.hud.cursor_tip_text().contains("+"), "tip shows the refund as a gain: %s" % game.hud.cursor_tip_text())
	_mouse_button(at, false)
	await wait_frames(2)
	check_eq(game.state.get_room(lift_id).top_floor(), 4, "shortened to floor 4")


func test_escape_right_click_or_releasing_over_the_strip_cancels() -> void:
	await _tower()
	await _select_lift()
	var before := _state_json()
	await _drag_handle_to(ShaftResizePlan.End.TOP, 9)
	_key_event(KEY_ESCAPE, true)
	_key_event(KEY_ESCAPE, false)
	await wait_frames(2)
	check(game.shaft_handles.plan == null, "Esc ends the preview")
	_mouse_button(_cell_screen(29.5, 9), false)
	await wait_frames(2)
	check_eq(_state_json(), before, "Esc then release changes nothing")
	await _select_lift()
	var at := await _drag_handle_to(ShaftResizePlan.End.TOP, 9)
	_mouse_button(at, true, MOUSE_BUTTON_RIGHT)
	_mouse_button(at, false, MOUSE_BUTTON_RIGHT)
	_mouse_button(at, false)
	await wait_frames(2)
	check_eq(_state_json(), before, "right click cancels")
	check_eq(game.current_tool, Hud.TOOL_SELECT, "right click cancelling a handle drag keeps Select")
	await _select_lift()
	await _drag_handle_to(ShaftResizePlan.End.TOP, 9)
	var strip := game.hud.bottom_strip.get_global_rect().get_center()
	_motion(_handle(ShaftResizePlan.End.TOP), strip, MOUSE_BUTTON_MASK_LEFT)
	_mouse_button(strip, false)
	await wait_frames(2)
	check_eq(_state_json(), before, "release over the construction strip changes nothing")
	check(game.shaft_handles.plan == null, "and ends the preview")


func test_a_handle_drag_never_pans_or_inspects() -> void:
	await _tower()
	await _select_lift()
	var cam := game.camera.position
	var at := await _drag_handle_to(ShaftResizePlan.End.TOP, 8)
	check(game.camera.position.distance_to(cam) < 0.01, "camera did not pan")
	check(not game.is_panning(), "not panning")
	_mouse_button(at, false)
	await wait_frames(2)
	check_eq(game.selected_room_id, lift_id, "nothing else inspected")


func test_space_drag_from_a_handle_pans_instead() -> void:
	await _tower()
	await _select_lift()
	var before := _state_json()
	var cam := game.camera.position
	_key_event(KEY_SPACE, true)
	_drag(_handle(ShaftResizePlan.End.TOP), Vector2(0, -120))
	_key_event(KEY_SPACE, false)
	await wait_frames(2)
	check(game.camera.position.distance_to(cam) > 50.0, "Space+drag panned")
	check_eq(_state_json(), before, "nothing resized")


func test_inspector_states_each_refusal_as_visible_text() -> void:
	await _tower()
	game.build_at("stairs", 28, 7) # an office no longer blocks a shaft since U4
	game.history.clear()
	await _select_lift()
	check(game.hud.lift_buttons["extend_up"].disabled, "Extend up disabled")
	var text := game.hud.lift_reason_text()
	check(text.contains("Extend up: Stairs on floor 7 is in the way."), "visible reason for Extend up: %s" % text)
	check(text.contains("Shorten top:"), "visible reason for Shorten top: %s" % text)
	var plan := ShaftResizePlan.make(game.state, lift_id, ShaftResizePlan.End.TOP, 5)
	check(text.contains(plan.reason), "same reason as the handle preview (%s)" % plan.reason)
	var col := game.hud.right_column.get_global_rect()
	var lr := game.hud.lift_reason_label().get_global_rect()
	check(game.hud.right_column.is_ancestor_of(game.hud.lift_reason_label()) and lr.position.x >= col.position.x
			and lr.end.x <= col.end.x + 0.5, "reasons inside the inspector column (scrolling with it)")


func test_a_handle_resize_while_people_ride_keeps_the_car_and_its_riders() -> void:
	await _tower()
	var car: LiftCar = game.sim.cars[lift_id]
	game.sim.stage_full_occupancy()
	var riding := func() -> bool: return car.passengers.size() >= 1 and car.step > 0
	var found := false
	for i in 4 * 3600:
		if riding.call():
			found = true
			break
		game.run_ticks(1)
	check(found, "car mid-transfer with riders")
	var riders := car.passengers.duplicate()
	var crossing := car.crossing
	await _select_lift()
	var at := await _drag_handle_to(ShaftResizePlan.End.TOP, 8)
	_mouse_button(at, false)
	await wait_frames(2)
	game.sim.ensure_synced()
	check_eq(game.state.get_room(lift_id).top_floor(), 8, "extended")
	check(game.sim.cars[lift_id] == car, "same car")
	check_eq(car.passengers, riders, "riders kept")
	check_eq(car.crossing, crossing, "the transfer in progress kept")
	var restored: Variant = TowerSim.from_snapshot(game.state, game.sim.snapshot())
	check(restored is TowerSim, "simulation consistent: %s" % [restored if restored is String else "ok"])


func _key(code: Key, ctrl: bool = false) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.ctrl_pressed = ctrl
		e.pressed = pressed
		_push(e)


## At the minimum window the long two-line tip must still fit beside the shaft, inside the tower
## area, without covering the shaft's column or the docked inspector.
func test_the_drag_tip_fits_beside_the_shaft_at_the_minimum_window() -> void:
	await _tower()
	await _set_window(Vector2i(1024, 720))
	game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 5.5))
	await wait_frames(3)
	await _select_lift()
	game.state.balance = 2 * 12000 + 500
	for target: int in [9, 2]:
		var at := await _drag_handle_to(ShaftResizePlan.End.TOP, target)
		await wait_frames(1)
		var tip_rect := game.hud._tip.get_global_rect()
		var x0 := game.camera.world_to_screen(Vector2(28 * WorldGrid.BAY_W, 0)).x
		var x1 := game.camera.world_to_screen(Vector2(31 * WorldGrid.BAY_W, 0)).x
		check(game.hud.cursor_tip_text() != "", "floor %d: tip shown" % target)
		check(tip_rect.end.x <= x0 or tip_rect.position.x >= x1, "floor %d: tip off the shaft column (%s vs %.0f-%.0f)" % [target, tip_rect, x0, x1])
		check(game.hud.world_rect().grow(0.5).encloses(tip_rect), "floor %d: tip inside the tower area, not over docked UI (%s)" % [target, tip_rect])
		var label := game.hud._tip_label
		check(label.get_global_rect().end.y <= tip_rect.end.y + 0.5 and tip_rect.size.y >= label.get_minimum_size().y,
				"floor %d: every wrapped line of the tip fits inside its box" % target)
		_key_event(KEY_ESCAPE, true)
		_key_event(KEY_ESCAPE, false)
		_mouse_button(at, false)
		await wait_frames(2)



# --- drag intent (James's U2 review 8026574033) -------------------------------------------------
# A press that never moves deliberately (no motion, or jitter within the pan threshold) never
# resizes, wherever on the grip or its grab margin it lands; the preview shows no change until
# there is real motion. A deliberate drag then targets the floor under the pointer, corrected
# for where on the grip it was grabbed, so grabbing the margin does not add a floor.

## A point on `end`'s grip: "centre", or "margin" just outside the drawn grip (inside the grab
## margin, on the far side from the shaft: above the top grip / below the bottom grip).
func _grip_point(end: int, where: String) -> Vector2:
	var rect := game.shaft_handles.handle_screen_rect(end)
	if where == "centre":
		return rect.get_center()
	var y := ceilf(rect.position.y - ShaftHandles.GRAB_MARGIN + 0.5) if end == ShaftResizePlan.End.TOP \
			else floorf(rect.end.y + ShaftHandles.GRAB_MARGIN - 0.5)
	return Vector2(roundf(rect.get_center().x), y)


func _reset_tower() -> void:
	while game.history.can_undo():
		game.undo()
	game.history.clear()
	game.selected_room_id = lift_id
	game.set_tool(Hud.TOOL_SELECT)
	await wait_frames(2)


## James's reproduction as written: click-release on the outer grab margin, no motion.
func test_james_click_on_the_grab_margin_never_resizes() -> void:
	await _tower()
	await _select_lift()
	game.state.balance = 333_000
	for end: int in [ShaftResizePlan.End.TOP, ShaftResizePlan.End.BOTTOM]:
		await _reset_tower()
		var rect := game.shaft_handles.handle_screen_rect(end)
		var p := Vector2(roundf(rect.get_center().x), ceilf(rect.position.y - 4.0) if end == ShaftResizePlan.End.TOP
				else floorf(rect.end.y + 4.0 - 0.01))
		game._update_hover(p)
		check_eq(game.shaft_handles.end_at(p), end, "end %d: the margin point grabs the handle" % end)
		var before := _state_json()
		_mouse_button(p, true)
		_mouse_button(p, false)
		await wait_frames(2)
		check_eq(_state_json(), before, "end %d: a click on the margin changes nothing" % end)
		check(not game.history.can_undo(), "end %d: no undo step" % end)


func test_presses_without_deliberate_motion_never_resize_at_any_zoom_or_ui_scale() -> void:
	await _tower()
	for ui_scale: float in [1.0, 0.8]:
		await _set_window(Vector2i(1600, 900), ui_scale)
		for z: float in [0.3, 0.6, 1.0, 2.0]:
			game.camera.set_zoom_level(z)
			game.camera.zoom = Vector2.ONE * z
			for end: int in [ShaftResizePlan.End.TOP, ShaftResizePlan.End.BOTTOM]:
				var focus := 6.4 if end == ShaftResizePlan.End.TOP else 0.4
				game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * focus))
				await _reset_tower()
				for where: String in ["centre", "margin"]:
					var label := "scale %.1f zoom %.1f end %d %s" % [ui_scale, z, end, where]
					var p := _grip_point(end, where)
					if not game.hud.world_rect().has_point(p):
						check(false, "%s: grip point inside the tower area" % label)
						continue
					game._update_hover(p)
					check_eq(game.shaft_handles.end_at(p), end, "%s: grabs the handle" % label)
					var before := _state_json()
					# Press, jitter within the threshold (3 px), release.
					_motion(p, p, 0)
					_mouse_button(p, true)
					await wait_frames(1)
					var plan := game.shaft_handles.plan
					check(plan != null and not plan.changed, "%s: preview shows no change on press" % label)
					var j := p + Vector2(2, -2) if end == ShaftResizePlan.End.TOP else p + Vector2(-2, 2)
					_motion(p, j, MOUSE_BUTTON_MASK_LEFT)
					await wait_frames(1)
					plan = game.shaft_handles.plan
					check(plan != null and not plan.changed, "%s: still no change after a 3 px jitter" % label)
					_mouse_button(j, false)
					await wait_frames(1)
					check_eq(_state_json(), before, "%s: nothing changed" % label)
					check(not game.history.can_undo(), "%s: no undo step" % label)


func test_a_deliberate_drag_from_the_margin_reaches_exactly_the_next_floor() -> void:
	await _tower()
	await _select_lift()
	for end: int in [ShaftResizePlan.End.TOP, ShaftResizePlan.End.BOTTOM]:
		var focus := 6.0 if end == ShaftResizePlan.End.TOP else 1.0
		game.camera.centre_on(Vector2(29.5 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * focus))
		await _reset_tower()
		for where: String in ["margin", "centre"]:
			await _reset_tower()
			var p := _grip_point(end, where)
			var next_floor := 7 if end == ShaftResizePlan.End.TOP else -1
			var to := Vector2(p.x, _cell_screen(29.5, next_floor).y)
			_motion(p, p, 0)
			_mouse_button(p, true)
			var at := p
			for i in 5:
				var n := p.lerp(to, float(i + 1) / 5.0)
				_motion(at, n, MOUSE_BUTTON_MASK_LEFT)
				at = n
			await wait_frames(1)
			_mouse_button(at, false)
			await wait_frames(2)
			var lift := game.state.get_room(lift_id)
			var want := [0, 7] if end == ShaftResizePlan.End.TOP else [-1, 6]
			check_eq([lift.floor_index, lift.top_floor()], want, "end %d %s: one floor added, not two" % [end, where])


func test_a_lost_release_or_focus_loss_cancels_without_change() -> void:
	await _tower()
	await _select_lift()
	var before := _state_json()
	var at := await _drag_handle_to(ShaftResizePlan.End.TOP, 8)
	check(game.is_resizing_shaft(), "dragging")
	# The release never arrives: the next motion reports no buttons held.
	_motion(at, at + Vector2(0, -5), 0)
	await wait_frames(2)
	check(not game.is_resizing_shaft(), "a motion with no button held ends the drag")
	_mouse_button(at, false)
	await wait_frames(2)
	check_eq(_state_json(), before, "nothing changed after a lost release")
	at = await _drag_handle_to(ShaftResizePlan.End.TOP, 8)
	check(game.is_resizing_shaft(), "dragging again")
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await wait_frames(2)
	check(not game.is_resizing_shaft(), "losing focus ends the drag")
	check(game.shaft_handles.plan == null, "and the preview")
	_mouse_button(at, false)
	await wait_frames(2)
	check_eq(_state_json(), before, "nothing changed after focus loss")


func test_wheel_zoom_during_a_still_press_does_not_resize() -> void:
	await _tower()
	await _select_lift()
	var before := _state_json()
	var p := _grip_point(ShaftResizePlan.End.TOP, "margin")
	_motion(p, p, 0)
	_mouse_button(p, true)
	_wheel(p, false)
	_wheel(p, false)
	await wait_frames(30)
	var plan := game.shaft_handles.plan
	check(plan != null and not plan.changed, "zooming under a still press previews no change")
	_mouse_button(p, false)
	await wait_frames(2)
	check_eq(_state_json(), before, "nothing changed")

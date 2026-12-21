## End-to-end tests of the real game scene driven by input events through the viewport.
extends TestCase

var SAVE_DIR := TestCase.scratch("it_saves")
var SETTINGS := TestCase.scratch("it_settings.cfg")

var game: GameController


func before_each() -> void:
	_clean()
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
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


# --- input helpers ----------------------------------------------------------------------------

func _push(e: InputEvent) -> void:
	tree.root.push_input(e, true)


func _click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	_push(m)
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = button
		e.pressed = pressed
		_push(e)


## Wheel steps arrive from a real mouse as a press followed by a release.
func _wheel(pos: Vector2, up: bool) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		e.pressed = pressed
		e.factor = 1.0
		_push(e)


func _key(code: Key, ctrl: bool = false, shift: bool = false) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.ctrl_pressed = ctrl
		e.shift_pressed = shift
		e.pressed = pressed
		_push(e)


func _cell_screen(bay: float, floor_index: int) -> Vector2:
	var cam := game.camera
	var world := Vector2(bay * WorldGrid.BAY_W, -(floor_index + 0.5) * WorldGrid.FLOOR_H)
	return (world - cam.position) * cam.zoom.x + tree.root.get_visible_rect().size * 0.5


func _button(node_name: String) -> Button:
	return game.find_child(node_name, true, false) as Button


func _press(b: Button) -> void:
	_click(b.get_global_rect().get_center())


func _start() -> void:
	var b := _button("NewGameButton")
	check(b != null, "main menu has New Game")
	_press(b)
	await wait_frames(3)
	# Frame the lower floors at 100% zoom so world clicks land on known cells.
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.position = Vector2(24 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.0)
	await wait_frames(2)


# --- tests ------------------------------------------------------------------------------------

func test_boots_to_main_menu_with_credit() -> void:
	check_eq(game.mode, GameController.Mode.MENU, "starts in the main menu")
	check(not game.hud.visible, "HUD hidden in menu")
	var credit := game.find_child("Credit", true, false) as Label
	check(credit != null and credit.text == "Created By Shane BlackbuRn", "credit shown exactly")
	check(_button("LoadGameButton").disabled, "Load disabled when no saves exist")


func test_new_game_and_build_by_clicking() -> void:
	await _start()
	check_eq(game.mode, GameController.Mode.PLAYING, "playing after New Game")
	check_eq(game.state.balance, game.rules.starting_balance, "starting capital")
	_key(KEY_1)
	check_eq(game.current_tool, "lobby", "key 1 selects Lobby")
	_click(_cell_screen(23, 0))
	await wait_frames(2)
	check_eq(game.state.room_count(), 1, "click builds a lobby")
	var lobby := game.state.room_at(23, 0)
	check(lobby != null and lobby.bay == 20, "lobby centred on the cursor (bays 20-25)")
	check_eq(game.state.balance, game.rules.starting_balance - 25000, "cost deducted")
	check(game.view.has_visual(lobby.id), "room is rendered")
	check(game.is_unsaved(), "marked unsaved")


func test_invalid_clicks_change_nothing() -> void:
	await _start()
	_key(KEY_3) # office
	var before := JSON.stringify(SaveCodec.state_to_dict(game.state))
	_click(_cell_screen(24, 0)) # offices not allowed on the ground floor
	_click(_cell_screen(24, 1)) # unsupported
	await wait_frames(2)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state)), before, "rejected placements leave state untouched")
	check(game.hud.toasts.latest_text().begins_with("Unsupported"), "player told why: %s" % game.hud.toasts.latest_text())


func test_hud_and_menu_clicks_never_build() -> void:
	await _start()
	_key(KEY_1)
	_click(game.hud.top_bar.get_global_rect().get_center())
	_click(game.hud.build_bar.get_global_rect().position + Vector2(4, 4))
	_click(game.hud.info_panel.get_global_rect().get_center())
	await wait_frames(2)
	check_eq(game.state.room_count(), 0, "clicks on HUD panels did not build")
	_key(KEY_Q)
	_key(KEY_ESCAPE) # no tool active -> pause menu
	await wait_frames(2)
	check(game.has_modal(), "Esc opens the pause menu")
	game.current_tool = "lobby"
	_click(_cell_screen(23, 0))
	await wait_frames(2)
	check_eq(game.state.room_count(), 0, "clicks behind a modal never reach the world")
	_key(KEY_ESCAPE)
	await wait_frames(2)
	check(not game.has_modal(), "Esc closes the pause menu")


func test_right_click_cancels_tool() -> void:
	await _start()
	_key(KEY_2)
	check_eq(game.current_tool, "cafe", "cafe tool")
	_click(_cell_screen(30, 0), MOUSE_BUTTON_RIGHT)
	check_eq(game.current_tool, Hud.TOOL_SELECT, "right click returns to Select")


func test_preview_returns_after_right_drag_pan() -> void:
	await _start()
	_key(KEY_1)
	var start := _cell_screen(23, 0)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_RIGHT
	e.pressed = true
	e.position = start
	_push(e)
	var m := InputEventMouseMotion.new()
	m.position = start + Vector2(60, 0)
	m.relative = Vector2(60, 0)
	m.button_mask = MOUSE_BUTTON_MASK_RIGHT
	_push(m)
	var r := InputEventMouseButton.new()
	r.button_index = MOUSE_BUTTON_RIGHT
	r.pressed = false
	r.position = start + Vector2(60, 0)
	_push(r)
	check_eq(game.current_tool, "lobby", "a right-drag pans without cancelling the tool")
	game._update_hover(_cell_screen(23, 0))
	check(game.view.preview._mode == 1, "build preview shows again after the drag ends")


func test_cursor_tip_never_covers_the_info_panel() -> void:
	await _start()
	_key(KEY_3)
	await wait_frames(2)
	var panel := game.hud.info_panel
	check(panel.visible, "info panel describes the selected room tool")
	var pr := panel.get_global_rect()
	var vp := tree.root.get_visible_rect()
	var tip := game.hud._tip
	# Sweep the cursor across the whole width at the panel's height and just below it.
	for y: float in [pr.get_center().y, pr.end.y - 4.0, pr.end.y + 10.0]:
		var x := 4.0
		while x < pr.position.x:
			game.hud.show_cursor_tip(Vector2(x, y), "Office Suite  -$90,000\nBalance after: $830,000", true)
			var tr := tip.get_global_rect()
			check(not tr.intersects(pr), "tip at cursor (%d, %d) does not cover the info panel" % [x, y])
			check(vp.encloses(tr), "tip at cursor (%d, %d) stays on screen" % [x, y])
			x += 37.0
	game.hud.hide_cursor_tip()


func test_demolish_undo_redo_via_keyboard() -> void:
	await _start()
	_key(KEY_1)
	_click(_cell_screen(23, 0))
	_key(KEY_1)
	_click(_cell_screen(29, 0))
	_key(KEY_3)
	_click(_cell_screen(26, 1)) # office spanning both lobbies
	await wait_frames(2)
	check_eq(game.state.room_count(), 3, "three rooms")
	_key(KEY_X)
	_click(_cell_screen(21, 0))
	check_eq(game.state.room_count(), 3, "supporting lobby cannot be demolished")
	_click(_cell_screen(25, 1))
	check_eq(game.state.room_count(), 2, "office demolished")
	var after_demolish := game.state.balance
	check_eq(after_demolish, game.rules.starting_balance - 140000 + 45000, "refund applied")
	_key(KEY_Z, true)
	check_eq(game.state.room_count(), 3, "Ctrl+Z restores the office")
	_key(KEY_Y, true)
	check_eq(game.state.room_count(), 2, "Ctrl+Y demolishes again")
	_key(KEY_Z, true)
	_key(KEY_Z, true, true) # Ctrl+Shift+Z = redo
	check_eq(game.state.room_count(), 2, "Ctrl+Shift+Z redoes")
	check(game.hud.redo_button.disabled, "redo button disabled once nothing is left to redo")
	check(not game.hud.undo_button.disabled, "undo button enabled")
	check(game.state.verify_integrity().is_empty(), "integrity")


func test_select_and_inspect_then_demolish_from_panel() -> void:
	await _start()
	_key(KEY_2)
	_click(_cell_screen(10, 0))
	_key(KEY_Q)
	_click(_cell_screen(10, 0))
	await wait_frames(2)
	check(game.selected_room_id != -1, "room selected")
	var demolish_button := _button("InfoDemolishButton")
	check(demolish_button.visible and not demolish_button.disabled, "demolish button offered")
	_press(demolish_button)
	await wait_frames(2)
	check_eq(game.state.room_count(), 0, "demolished from the info panel")
	check_eq(game.selected_room_id, -1, "selection cleared")


func test_save_close_relaunch_load_restores_exactly() -> void:
	await _start()
	game.build_at("lobby", 0, 0)
	game.build_at("lobby", 6, 0)
	game.build_at("office", 2, 1)
	var c := game.build_at("cafe", 20, 0).room
	game.demolish_room(c.id)
	var snapshot := JSON.stringify(SaveCodec.state_to_dict(game.state), "", true)
	check(game.save_to_slot(2), "saved")
	check(not game.is_unsaved(), "saved state is clean")
	# "Close and relaunch": free the whole scene and start a new instance.
	game.queue_free()
	await wait_frames(2)
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(3)
	check(not _button("LoadGameButton").disabled, "Load enabled when a save exists")
	_press(_button("LoadGameButton"))
	await wait_frames(2)
	var dialog := game.find_child("LoadDialog", true, false)
	check(dialog != null, "load dialog opened")
	var slot2 := dialog.find_child("Slot2", true, false)
	_press(slot2.find_child("LoadButton", true, false) as Button)
	await wait_frames(2)
	check_eq(game.mode, GameController.Mode.PLAYING, "playing after load")
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state), "", true), snapshot, "layout, balance and ledger restored exactly")
	check_eq(game.view.visual_count(), game.state.room_count(), "all rooms rendered")


func test_corrupt_save_fails_safely_and_offers_backup() -> void:
	await _start()
	game.build_at("lobby", 0, 0)
	game.save_to_slot(1)
	game.build_at("lobby", 6, 0)
	game.save_to_slot(1) # backup now holds the 1-room save
	var f := FileAccess.open(game.store.slot_path(1), FileAccess.WRITE)
	f.store_string("{\"format\":\"rbsb-tower-save\",\"schema")
	f.close()
	var before := JSON.stringify(SaveCodec.state_to_dict(game.state))
	check(not game.load_from_slot(1), "corrupt load reported as failure")
	await wait_frames(2)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state)), before, "current game untouched")
	var msg := game.find_child("MessageDialog", true, false)
	check(msg != null, "error dialog shown")
	var text := ""
	for l: Node in msg.find_children("*", "Label", true, false):
		text += (l as Label).text
	check(text.contains("backup"), "player told a backup exists")
	game.close_all_modals()
	check(game.load_from_slot(1, true), "backup loads")
	check_eq(game.state.room_count(), 1, "backup content restored")


func test_unsaved_changes_prompt_before_leaving() -> void:
	await _start()
	game.build_at("lobby", 0, 0)
	game.open_pause_menu()
	await wait_frames(2)
	_press(_button("MainMenuButton"))
	await wait_frames(2)
	var confirm := game.find_child("ConfirmDialog", true, false)
	check(confirm != null, "discard confirmation shown")
	_press(confirm.find_child("CancelButton", true, false) as Button)
	await wait_frames(2)
	check_eq(game.mode, GameController.Mode.PLAYING, "cancel keeps playing")
	check_eq(game.state.room_count(), 1, "nothing lost")


## Regression for the stray-tooltip engine error found by the large-tower soak: a wheel press
## with no release made Godot treat the control under the cursor as holding the mouse, so every
## later motion (and that control's tooltip) followed the cursor over the world.
func test_wheel_over_hud_button_does_not_capture_the_mouse() -> void:
	await _start()
	var found := game.hud.build_bar.find_children("*", "BaseButton", true, false)
	var button: Control = found[0] if not found.is_empty() else null
	check(button != null, "Build bar has a button")
	if button == null:
		return
	var routed := [0]
	var spy := func(ev: InputEvent) -> void:
		if ev is InputEventMouseMotion:
			routed[0] += 1
	button.gui_input.connect(spy)
	var over := button.get_global_rect().get_center()
	var m := InputEventMouseMotion.new()
	m.position = over
	_push(m)
	await wait_frames(1)
	_wheel(over, true)
	await wait_frames(1)
	routed[0] = 0
	var away := InputEventMouseMotion.new()
	away.position = tree.root.get_visible_rect().size * 0.5
	_push(away)
	await wait_frames(1)
	button.gui_input.disconnect(spy)
	check_eq(routed[0], 0, "Motion over the world is not routed to the HUD button after a wheel step")


func _hover(pos: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	_push(m)


func _popups_in_tree() -> int:
	var n := 0
	for w: Node in tree.root.find_children("*", "Popup", true, false):
		n += 1
	return n


## Hover hints replace Godot's tooltip popups (which log errors on close in 4.7.2 release builds).
func test_hover_hints_show_hide_and_never_create_popups() -> void:
	await _start()
	game.hover_tip.delay = 0.0
	var undo := game.hud.undo_button
	check_eq(undo.tooltip_text, "", "No engine tooltip text on HUD buttons")
	check(not HoverTip.hint_of(undo).is_empty(), "Undo has a hover hint")
	check_eq(undo.accessibility_description, HoverTip.hint_of(undo), "Hint doubles as accessibility description")
	_hover(undo.get_global_rect().get_center())
	await wait_frames(3)
	check_eq(game.hover_tip.shown_text(), HoverTip.hint_of(undo), "Resting on Undo shows its hint")
	var tip_rect := game.hover_tip.get_global_rect()
	check(tree.root.get_visible_rect().encloses(tip_rect), "Hint lies fully inside the window")
	# Hint over a tool button's child content (icon/labels) belongs to the button.
	var tool := game.hud.tool_buttons["office"]
	_hover(tool.get_global_rect().position + Vector2(20, tool.size.y * 0.5))
	await wait_frames(3)
	check_eq(game.hover_tip.shown_text(), HoverTip.hint_of(tool), "Hint follows the hovered button")
	# Clicking dismisses it.
	_click(tool.get_global_rect().get_center())
	await wait_frames(2)
	check_eq(game.hover_tip.shown_text(), "", "Clicking hides the hint")
	# Leaving the HUD hides it.
	_hover(undo.get_global_rect().get_center())
	await wait_frames(3)
	_hover(tree.root.get_visible_rect().size * 0.5)
	await wait_frames(2)
	check_eq(game.hover_tip.shown_text(), "", "Moving onto the world hides the hint")
	# A modal covering the HUD blocks hints of the controls underneath.
	game.open_pause_menu()
	await wait_frames(2)
	_hover(undo.get_global_rect().get_center())
	await wait_frames(3)
	check(game.hover_tip.shown_text() != HoverTip.hint_of(undo), "No HUD hint shows through a modal")
	game.close_all_modals()
	await wait_frames(2)
	check_eq(_popups_in_tree(), 0, "No engine Popup windows were created")


## A dialog opened and closed within one frame (e.g. Escape pressed twice quickly at a low frame
## rate) must not try to focus its buttons after it has left the tree (engine error).
func test_dialog_closed_in_the_same_frame_does_not_grab_focus() -> void:
	await _start()
	game.open_pause_menu()
	game.close_all_modals()
	await wait_frames(3)
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	await wait_frames(3)
	game.close_all_modals()
	await wait_frames(2)
	check(true, "No engine error from deferred focus (the runner fails the test on any engine error)")


func test_camera_zoom_and_reset() -> void:
	await _start()
	for i in 40:
		_wheel(tree.root.get_visible_rect().size * 0.5, true)
	check_eq(game.camera.target_zoom(), CameraController.MAX_ZOOM, "zoom clamps at maximum")
	for i in 80:
		_wheel(Vector2(10, 10), false)
	check_eq(game.camera.target_zoom(), CameraController.MIN_ZOOM, "zoom clamps at minimum")
	await wait_frames(60)
	check(game.camera.zoom.x >= CameraController.MIN_ZOOM - 0.001, "actual zoom within range")
	game.camera.position = Vector2(99999, 99999)
	game.camera._clamp()
	var plot := WorldGrid.plot_rect(game.rules.plot_width, game.rules.floor_count)
	check(plot.grow(2000).has_point(game.camera.position), "camera clamped near the plot")
	_key(KEY_HOME)
	await wait_frames(60)
	check(absf(game.camera.zoom.x - 1.0) < 0.01, "Home resets zoom")


func test_settings_dialog_toggles_persist() -> void:
	game.open_settings()
	await wait_frames(2)
	var grid_toggle := game.find_child("ShowconstructiongridToggle", true, false) as CheckButton
	check(grid_toggle != null, "grid toggle present")
	var was := game.settings.show_grid
	_press(grid_toggle)
	await wait_frames(1)
	check_eq(game.settings.show_grid, not was, "toggle changes the setting")
	var reloaded := SettingsStore.new()
	reloaded.path = SETTINGS
	reloaded.load_settings()
	check_eq(reloaded.show_grid, not was, "setting persisted to disk")


func test_about_shows_credit_and_version() -> void:
	game.open_about()
	await wait_frames(2)
	var credit := game.find_child("CreditLine", true, false) as Label
	check(credit != null and credit.text == "Created By Shane BlackbuRn", "About credit exact")
	var text := ""
	for l: Node in game.find_child("AboutDialog", true, false).find_children("*", "Label", true, false):
		text += (l as Label).text
	check(text.contains(str(ProjectSettings.get_setting("application/config/version"))) and not str(ProjectSettings.get_setting("application/config/version")).is_empty(), "version shown")


func test_engine_fullscreen_start_is_detected() -> void:
	check(GameController.started_fullscreen(DisplayServer.WINDOW_MODE_FULLSCREEN), "fullscreen")
	check(GameController.started_fullscreen(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN), "exclusive fullscreen")
	check(not GameController.started_fullscreen(DisplayServer.WINDOW_MODE_WINDOWED), "windowed")
	check(not GameController.started_fullscreen(DisplayServer.WINDOW_MODE_MAXIMIZED), "maximized")
	check_eq(int(ProjectSettings.get_setting("display/window/size/mode", 0)), DisplayServer.WINDOW_MODE_WINDOWED,
			"project starts windowed, so a fullscreen start can only come from the command line")


# --- S2: stairs and lift shafts ----------------------------------------------------------------

## Sends a mouse event through the Input singleton, as real hardware does (this also updates
## Input.is_mouse_button_pressed, which the lift drag relies on to detect lost releases).
func _hw_mouse(pos: Vector2, pressed: Variant = null) -> void:
	var e: InputEventMouse
	if pressed == null:
		e = InputEventMouseMotion.new()
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			(e as InputEventMouseMotion).button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = pressed
		if pressed:
			b.button_mask = MOUSE_BUTTON_MASK_LEFT
		e = b
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func test_build_stairs_and_drag_a_lift_shaft() -> void:
	await _start()
	_key(KEY_1)
	_click(_cell_screen(23, 0)) # lobby, bays 20-25
	_key(KEY_5)
	check_eq(game.current_tool, "stairs", "key 5 selects Stairs")
	_click(_cell_screen(20.5, 1))
	await wait_frames(2)
	var stairs := game.state.room_at(20, 1)
	check(stairs != null and stairs.type_id == "stairs" and stairs.height == 2, "click builds two-storey stairs")
	check(stairs != null and game.state.room_at(stairs.bay, 2) == stairs if stairs != null else false, "stairs reach the floor above")
	_key(KEY_6)
	check_eq(game.current_tool, "lift", "key 6 selects Lift Shaft")
	var lift_t := game.rules.get_type("lift")
	var before := game.state.balance
	_hw_mouse(_cell_screen(24, 1))
	_hw_mouse(_cell_screen(24, 1), true)
	await wait_frames(2)
	check(game.is_dragging_lift(), "pressing starts a lift drag")
	check_eq(game.state.room_count(), 2, "nothing built on press")
	_hw_mouse(_cell_screen(24, 4))
	await wait_frames(2)
	check(game.view.preview.visible, "the dragged span is previewed")
	check(game.hud.cursor_tip_text().contains("(4 floors)"), "tip shows the span: %s" % game.hud.cursor_tip_text())
	check(game.hud.cursor_tip_text().contains(Money.format(-lift_t.cost_for(4))), "tip shows the exact cost")
	_hw_mouse(_cell_screen(24, 4), false)
	await wait_frames(2)
	check(not game.is_dragging_lift(), "release ends the drag")
	var lift := game.state.room_at(24, 1)
	check(lift != null and lift.type_id == "lift", "release builds the shaft")
	if lift == null:
		return
	check_eq([lift.bay, lift.floor_index, lift.height], [23, 1, 4], "shaft centred on the pointer, floors 1-4")
	check_eq(game.state.balance, before - lift_t.cost_for(4), "charged for four floors")
	check(game.view.has_visual(lift.id), "shaft is rendered")

	# Inspect it and extend it from the inspector, then undo.
	_key(KEY_Q)
	_click(_cell_screen(24, 3))
	await wait_frames(2)
	check_eq(game.selected_room_id, lift.id, "shaft selected")
	var up := game.hud.lift_buttons["extend_up"]
	var down_short := game.hud.lift_buttons["shorten_bottom"]
	check(up.is_visible_in_tree() and not up.disabled, "Extend up available")
	check(down_short.disabled, "Shorten bottom refused: the shaft would float")
	check(not HoverTip.hint_of(down_short).is_empty(), "refused button explains why: %s" % HoverTip.hint_of(down_short))
	var unchanged := JSON.stringify(SaveCodec.state_to_dict(game.state))
	_press(down_short)
	await wait_frames(2)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state)), unchanged, "pressing a disabled lift button changes nothing")
	var b2 := game.state.balance
	_press(up)
	await wait_frames(2)
	check_eq(game.state.get_room(lift.id).height, 5, "extended to five floors")
	check_eq(game.state.balance, b2 - lift_t.cost_per_floor, "charged one floor")
	_key(KEY_Z, true)
	await wait_frames(2)
	check_eq(game.state.get_room(lift.id).height, 4, "undo restores four floors")
	check_eq(game.state.balance, b2, "undo restores the money exactly")
	check(game.state.verify_integrity().is_empty(), "integrity")


func test_lift_drag_released_over_the_hud_builds_nothing() -> void:
	await _start()
	_key(KEY_1)
	_click(_cell_screen(23, 0))
	_key(KEY_6)
	await wait_frames(1)
	var before := JSON.stringify(SaveCodec.state_to_dict(game.state))
	_hw_mouse(_cell_screen(24, 1))
	_hw_mouse(_cell_screen(24, 1), true)
	await wait_frames(2)
	check(game.is_dragging_lift(), "drag started")
	var over_bar := game.hud.build_bar.get_global_rect().get_center()
	_hw_mouse(over_bar)
	_hw_mouse(over_bar, false)
	await wait_frames(3)
	check(not game.is_dragging_lift(), "releasing over the HUD ends the drag")
	check_eq(game.hud.toasts.latest_text(), "Lift shaft placement cancelled.", "player told it was cancelled")
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state)), before, "nothing built")
	# A dialog opening mid-drag swallows the release: the drag must not stay stuck to the pointer.
	_hw_mouse(_cell_screen(24, 1))
	_hw_mouse(_cell_screen(24, 1), true)
	await wait_frames(2)
	game.open_pause_menu()
	await wait_frames(2)
	check(not game.is_dragging_lift(), "a dialog ends the drag")
	game.close_all_modals()
	await wait_frames(2)
	_hw_mouse(_cell_screen(24, 4), false)
	await wait_frames(2)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state)), before, "nothing built after the dialog")
	# Esc during a drag cancels it without leaving the tool.
	_hw_mouse(_cell_screen(24, 1))
	_hw_mouse(_cell_screen(24, 1), true)
	await wait_frames(2)
	_key(KEY_ESCAPE)
	await wait_frames(1)
	check(not game.is_dragging_lift(), "Esc cancels the drag")
	check_eq(game.current_tool, "lift", "the lift tool stays selected")
	_hw_mouse(_cell_screen(24, 1), false)
	await wait_frames(2)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state)), before, "nothing built after Esc")


func test_tool_bar_fits_the_minimum_window() -> void:
	await _start()
	await wait_frames(3)
	var vp := tree.root.get_visible_rect()
	var bar := game.hud.build_bar.get_global_rect()
	check(vp.size.x <= 1100.0, "test runs at the minimum layout width (%s)" % vp.size)
	check(bar.position.x >= 0.0 and bar.end.x <= vp.size.x, "tool bar %s inside the %s window" % [bar, vp.size])
	for id: String in game.hud.tool_buttons:
		var r := game.hud.tool_buttons[id].get_global_rect()
		check(vp.encloses(r), "tool %s fully visible (%s)" % [id, r])
	var top := game.hud.top_bar.get_global_rect()
	check(top.end.x <= vp.size.x + 0.5, "top bar inside the window (%s)" % top)


func test_many_long_toasts_never_push_the_tool_bar_off_screen() -> void:
	await _start()
	var long_text := "A long notification that wraps over several lines in the toast area. ".repeat(4)
	for i in 8:
		game.hud.toast("%d %s" % [i, long_text], ToastStack.Kind.ERROR)
	game.toggle_budget() # the budget panel shares the left column with the toasts
	await wait_frames(4)
	var vp := tree.root.get_visible_rect()
	check(vp.encloses(game.hud.build_bar.get_global_rect()), "tool bar %s still inside %s" % [game.hud.build_bar.get_global_rect(), vp])
	check(vp.encloses(game.hud.top_bar.get_global_rect()), "top bar still inside")
	check(game.hud.toasts.latest_text().begins_with("7 "), "the newest toast is kept")
	var toasts_rect := game.hud.toasts.get_global_rect()
	check(toasts_rect.end.y <= game.hud.build_bar.get_global_rect().position.y + 0.5, "toasts stay above the tool bar (%s)" % toasts_rect)
	check(toasts_rect.position.y >= game.hud.top_bar.get_global_rect().end.y - 0.5, "toasts stay below the top bar (%s)" % toasts_rect)
	game.toggle_budget()


func test_every_tool_panel_and_the_lift_inspector_fit_the_minimum_window() -> void:
	await _start()
	var vp := tree.root.get_visible_rect()
	for id: String in game.hud.tool_buttons:
		game.set_tool(id)
		await wait_frames(3)
		check(vp.encloses(game.hud.build_bar.get_global_rect()), "tool bar inside the window with %s selected (%s)" % [id, game.hud.build_bar.get_global_rect()])
		check(vp.encloses(game.hud.info_panel.get_global_rect()), "info panel inside the window for %s (%s)" % [id, game.hud.info_panel.get_global_rect()])
		check(game.hud.info_panel.get_global_rect().end.y <= game.hud.build_bar.get_global_rect().position.y, "info panel above the tool bar for %s" % id)
	# The lift inspector (with its resize buttons) on a tall shaft.
	game.build_at("lift", 30, -3, 20)
	var lift := game.state.room_at(31, 5)
	check(lift != null, "lift built")
	if lift == null:
		return
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = lift.id
	game.hud.show_room_info(game.state, lift)
	await wait_frames(3)
	check(vp.encloses(game.hud.build_bar.get_global_rect()), "tool bar inside the window with the lift inspector open")
	check(vp.encloses(game.hud.info_panel.get_global_rect()), "lift inspector inside the window (%s)" % game.hud.info_panel.get_global_rect())

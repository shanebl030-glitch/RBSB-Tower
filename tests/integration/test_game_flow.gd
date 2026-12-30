## End-to-end tests of the real game scene driven by input events through the viewport.
extends TestCase

var SAVE_DIR := TestCase.scratch("it_saves")
var SETTINGS := TestCase.scratch("it_settings.cfg")

var game: GameController


func before_each() -> void:
	_clean()
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
	# B1: tests never depend on private sprite atlases that may or may not be on this machine.
	GameController.people_atlas_dir_override = "user://no_private_people_atlas"
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)


func after_each() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await wait_frames(2)
	GameController.save_dir_override = ""
	GameController.people_atlas_dir_override = ""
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
	# Time stands still unless a test runs it, so construction checks compare like with like.
	game.set_speed(SimClock.Speed.PAUSED)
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
	# Click the dimmed world beside the menu, never one of its buttons (the menu grows as it gains
	# entries; PKG3c added Updates).
	var panel_rect := (game.top_modal() as ModalDialog).panel.get_global_rect()
	var x := 23
	var target := _cell_screen(x, 0)
	while panel_rect.has_point(target) and x < 60:
		x += 2
		target = _cell_screen(x, 0)
	check(not panel_rect.has_point(target) and game.get_viewport().get_visible_rect().has_point(target),
			"the click lands on the dimmed world beside the menu (cell %d)" % x)
	_click(target)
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
	# A corner of the tower view area (U1: wheel steps over the docked HUD no longer zoom).
	for i in 80:
		_wheel(game.hud.world_rect().position + Vector2(10, 10), false)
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


func _about_text() -> String:
	var text := ""
	for l: Node in game.find_child("AboutDialog", true, false).find_children("*", "Label", true, false):
		text += (l as Label).text + "\n"
	return text


func test_about_credits_makehuman_people_only_when_installed() -> void:
	# B1 licence record (docs/B1-SPRITE-LICENSING.md section 4): the CMU acknowledgement and the
	# MakeHuman credit appear whenever the sprite people are installed, and About never claims
	# "no third-party art" while they are.
	game.open_about()
	await wait_frames(2)
	var plain := _about_text()
	check(game.find_child("PeopleCredit", true, false) == null, "no people credit without the atlases")
	check(plain.contains("All artwork is drawn procedurally"), "procedural-art statement when nothing third-party is installed")
	game.close_all_modals()
	await wait_frames(2)
	GameController.people_atlas_dir_override = B1Fixtures.write_atlas()
	game.open_about()
	await wait_frames(2)
	var text := _about_text()
	check(game.find_child("PeopleCredit", true, false) != null, "people credit row shown")
	for need: String in ["MakeHuman", "CC0", "mocap.cs.cmu.edu", "NSF EIA-0196217", "Bruce Hahne"]:
		check(text.contains(need), "About credits %s" % need)
	check(not text.contains("no third-party art"), "no claim of 'no third-party art' while MakeHuman people are installed")
	game.close_all_modals()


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
	await wait_frames(4)
	var vp := tree.root.get_visible_rect()
	check(vp.encloses(game.hud.build_bar.get_global_rect()), "tool bar %s still inside %s" % [game.hud.build_bar.get_global_rect(), vp])
	check(vp.encloses(game.hud.top_bar.get_global_rect()), "top bar still inside")
	check(game.hud.toasts.latest_text().begins_with("7 "), "the newest toast is kept")
	var toasts_rect := game.hud.toasts.get_global_rect()
	check(toasts_rect.end.y <= game.hud.build_bar.get_global_rect().position.y + 0.5, "toasts stay above the tool bar (%s)" % toasts_rect)
	check(toasts_rect.position.y >= game.hud.top_bar.get_global_rect().end.y - 0.5, "toasts stay below the top bar (%s)" % toasts_rect)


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


# --- S4: time, people and lifts in the running game -------------------------------------------

## Builds the 6-storey DemoTowers block (affordable from the standard capital) through the
## controller and returns its lift.
func _people_tower() -> RoomInstance:
	var problem := DemoTowers.people_tower(game.build_at)
	check_eq(problem, "", "demo tower builds")
	game.close_all_modals()
	return game.state.room_at(28, 0)


## Runs single ticks until `want` holds, at most `limit`. Returns whether it did.
func _tick_until(want: Callable, limit: int) -> bool:
	for i in limit:
		if want.call():
			return true
		game.run_ticks(1)
	return want.call()


## The live simulation passes the same strict validation a save file must pass, and nobody is
## left riding a car that does not carry them.
func _check_sim_consistent(label: String) -> void:
	var restored: Variant = TowerSim.from_snapshot(game.state, game.sim.snapshot())
	check(restored is TowerSim, "%s: simulation is consistent (%s)" % [label, restored if restored is String else "ok"])
	var aboard: Dictionary[int, bool] = {}
	for car: LiftCar in game.sim.cars.values():
		for pid: int in car.passengers:
			aboard[pid] = true
	for p: Person in game.sim.people.values():
		if p.state == Person.State.RIDING:
			check(aboard.has(p.id), "%s: rider %d is in a car" % [label, p.id])


## Frames the demo tower and holds the camera still: setting only `zoom` left the camera easing
## back to its previous target zoom, so a click computed a few frames later landed elsewhere
## (the lift-selection check failed about half the time).
func _frame_tower() -> void:
	game.camera.set_zoom_level(0.6)
	game.camera.zoom = Vector2(0.6, 0.6)
	game.camera.position = Vector2(29 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.5)
	await wait_frames(3)


func test_time_controls_pause_speed_and_keys() -> void:
	await _start()
	_people_tower()
	var t0 := game.state.clock.seconds
	check_eq(game.advance_time(1.0), 0, "paused: no ticks")
	check_eq(game.state.clock.seconds, t0, "paused: clock stands still")
	_press(game.hud.speed_buttons[SimClock.Speed.NORMAL])
	await wait_frames(1)
	check_eq(game.speed, SimClock.Speed.NORMAL, "1× button selects normal speed")
	t0 = game.state.clock.seconds
	check_eq(game.advance_time(1.0), 30, "1×: one real second is 30 game seconds")
	check_eq(game.state.clock.seconds, t0 + 30, "clock advanced by the ticks run")
	_key(KEY_BRACKETRIGHT)
	check_eq(game.speed, SimClock.Speed.FAST, "] speeds up to 3×")
	check_eq(game.advance_time(1.0), 90, "3×: 90 game seconds per real second")
	_key(KEY_BRACKETRIGHT)
	_key(KEY_BRACKETRIGHT)
	check_eq(game.speed, SimClock.Speed.FASTEST, "] stops at 10×")
	check_eq(game.advance_time(0.5), 150, "10×: 300 game seconds per real second")
	_key(KEY_SPACE)
	check_eq(game.speed, SimClock.Speed.PAUSED, "Space pauses")
	check(game.hud.speed_buttons[SimClock.Speed.PAUSED].button_pressed, "pause button shows pressed")
	_key(KEY_SPACE)
	check_eq(game.speed, SimClock.Speed.FASTEST, "Space resumes at the previous speed")
	_key(KEY_BRACKETLEFT)
	check_eq(game.speed, SimClock.Speed.FAST, "[ slows down")
	# A dialog stops time.
	_key(KEY_F1)
	await wait_frames(2)
	check(game.has_modal(), "help open")
	t0 = game.state.clock.seconds
	check_eq(game.advance_time(1.0), 0, "no time passes while a dialog is open")
	check_eq(game.state.clock.seconds, t0, "clock still while a dialog is open")
	game.close_all_modals()
	await wait_frames(1)
	check(game.advance_time(1.0) > 0, "time resumes when the dialog closes")
	check(game.is_unsaved(), "time passing in a built tower counts as unsaved")


func test_people_and_lift_car_drawn_from_the_simulation() -> void:
	await _start()
	var lift := _people_tower()
	check(lift != null and game.sim.cars.has(lift.id), "lift has a simulated car")
	if lift == null or not game.sim.cars.has(lift.id):
		return
	await _frame_tower()
	check(game.view.sim_layer.drawn_cars >= 1, "car drawn while paused (%d)" % game.view.sim_layer.drawn_cars)
	var car: LiftCar = game.sim.cars[lift.id]
	var busy := func() -> bool: return car.passengers.size() >= 1 or game.sim.count_in_state(Person.State.WALKING) >= 1
	check(_tick_until(busy, 2 * 86400), "someone travels on the first day")
	await wait_frames(2)
	var on_view := game.sim.count_in_state(Person.State.WALKING) + game.sim.count_in_state(Person.State.WAITING) \
			+ game.sim.count_in_state(Person.State.ON_STAIRS) + game.sim.count_in_state(Person.State.RIDING)
	check(game.view.sim_layer.drawn_people >= 1 and game.view.sim_layer.drawn_people <= on_view,
			"travellers drawn from the simulation (%d drawn, %d travelling)" % [game.view.sim_layer.drawn_people, on_view])
	# The car drawn where the simulation has it, and the inspector shows the same.
	var v: Vector2 = game.view.sim_layer.car_view(car)
	check(absf(v.x - car.floor_position()) <= 1.0, "car drawn at its simulated floor (%.2f vs %.2f)" % [v.x, car.floor_position()])
	game.set_tool(Hud.TOOL_SELECT)
	_click(_cell_screen(29.5, 0))
	await wait_frames(2)
	check_eq(game.selected_room_id, lift.id, "lift selected")
	var shown := RoomStatus.describe(game.sim, lift)
	check(shown.contains("Aboard: %d of" % car.passengers.size()), "inspector reports riders: %s" % shown)


func test_resize_and_remove_a_lift_while_carrying_riders() -> void:
	await _start()
	var lift := _people_tower()
	if lift == null:
		check(false, "lift built")
		return
	var car: LiftCar = game.sim.cars[lift.id]
	var carrying := func() -> bool: return car.passengers.size() >= 1 and car.floor_position() > 0.5
	check(_tick_until(carrying, 2 * 86400), "car carrying riders above the ground floor")
	# Shorten the top through the inspector's button, exactly as a player would.
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = lift.id
	game.hud.show_room_info(game.state, lift)
	await wait_frames(2)
	var shorten := _button("Lift_shorten_top")
	check(shorten != null and not shorten.disabled, "Shorten top offered")
	_press(shorten)
	await wait_frames(2)
	check_eq(game.state.get_room(lift.id).height, 6, "shaft shortened")
	_check_sim_consistent("after shortening with riders")
	game.run_ticks(1800)
	_check_sim_consistent("half an hour after shortening")
	# Undo restores the shaft; the simulation follows.
	_key(KEY_Z, true)
	await wait_frames(2)
	check_eq(game.state.get_room(lift.id).height, 7, "undo restores the shaft")
	_check_sim_consistent("after undo")
	check(_tick_until(func() -> bool: return car.passengers.size() >= 1, 86400), "car carrying riders again")
	var riders := car.passengers.duplicate()
	# Remove the lift outright from the inspector.
	game.selected_room_id = lift.id
	game.hud.show_room_info(game.state, lift)
	await wait_frames(2)
	_press(_button("InfoDemolishButton"))
	await wait_frames(2)
	check(game.state.get_room(lift.id) == null, "lift removed")
	check(not game.sim.cars.has(lift.id), "its car is gone")
	for pid: int in riders:
		var p: Person = game.sim.people.get(pid)
		check(p == null or p.state != Person.State.RIDING, "rider %d set down when the car was removed" % pid)
	_check_sim_consistent("after removing a carrying lift")
	game.run_ticks(3600)
	_check_sim_consistent("an hour after removal")


func test_save_and_load_mid_journey_through_the_menus() -> void:
	await _start()
	var lift := _people_tower()
	var car: LiftCar = game.sim.cars[lift.id]
	var mid := func() -> bool: return car.passengers.size() >= 1 and game.sim.count_in_state(Person.State.WAITING) + game.sim.count_in_state(Person.State.WALKING) >= 1
	check(_tick_until(mid, 2 * 86400), "a moment with people riding and others on their way")
	var at_save := JSON.stringify(game.sim.snapshot())
	var clock := game.state.clock.seconds
	check(game.save_to_slot(2), "saved")
	check(not game.is_unsaved(), "clean after saving")
	game.run_ticks(3600)
	var later := JSON.stringify(game.sim.snapshot())
	# Close and relaunch, then load through the main menu.
	game.queue_free()
	await wait_frames(2)
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(3)
	_press(_button("LoadGameButton"))
	await wait_frames(2)
	var dialog := game.find_child("LoadDialog", true, false)
	check(dialog != null, "load dialog opened")
	if dialog == null:
		return
	_press(dialog.find_child("Slot2", true, false).find_child("LoadButton", true, false) as Button)
	await wait_frames(2)
	check_eq(game.mode, GameController.Mode.PLAYING, "playing after load")
	check_eq(game.speed, SimClock.Speed.PAUSED, "a loaded game starts paused")
	check_eq(game.state.clock.seconds, clock, "clock restored")
	check_eq(JSON.stringify(game.sim.snapshot()), at_save, "people and cars restored exactly mid-journey")
	game.run_ticks(3600)
	check_eq(JSON.stringify(game.sim.snapshot()), later, "identical to the original an hour later")
	await _frame_tower()
	check(game.view.sim_layer.drawn_cars >= 1, "restored car drawn")


func test_older_save_migrates_when_loaded_through_the_menu() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var src := FileAccess.get_file_as_string("res://tests/fixtures/save_schema1_v0.1.0.json")
	check(src != "", "schema 1 fixture readable")
	var f := FileAccess.open(SAVE_DIR.path_join("slot_1" + SaveStore.EXTENSION), FileAccess.WRITE)
	f.store_string(src)
	f.close()
	game.queue_free()
	await wait_frames(2)
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(3)
	_press(_button("LoadGameButton"))
	await wait_frames(2)
	var dialog := game.find_child("LoadDialog", true, false)
	check(dialog != null, "load dialog opened")
	if dialog == null:
		return
	_press(dialog.find_child("Slot1", true, false).find_child("LoadButton", true, false) as Button)
	await wait_frames(2)
	check_eq(game.mode, GameController.Mode.PLAYING, "a 0.1.0 save loads")
	var fixture_rooms: int = (JSON.parse_string(src)["state"]["rooms"] as Array).size()
	check(fixture_rooms > 0, "fixture has rooms")
	check_eq(game.state.room_count(), fixture_rooms, "its rooms are kept")
	check(game.sim != null, "a fresh simulation starts for it")
	game.set_speed(SimClock.Speed.NORMAL)
	check_eq(game.advance_time(1.0), 30, "time runs in the migrated game")
	check(game.save_to_slot(1), "re-saved")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAVE_DIR.path_join("slot_1" + SaveStore.EXTENSION)))
	check_eq(int(saved.get("schema_version", 0)), SaveCodec.PLAIN_SCHEMA_VERSION, "re-saved at the current schema (format 7: no lift inside a lobby, U3)")
	check(saved["state"].has("sim"), "re-save includes the simulation")


# --- S5: occupancy and the daily accounts ------------------------------------------------------

func test_units_start_vacant_then_tenants_move_in_and_the_inspector_says_so() -> void:
	await _start()
	_people_tower()
	var office := game.state.room_at(20, 1)
	check(office != null and not game.sim.is_let(office.id), "a new office starts vacant")
	await _frame_tower()
	check(game.view.sim_layer.drawn_vacant >= 1, "vacant units are marked (%d)" % game.view.sim_layer.drawn_vacant)
	game.set_tool(Hud.TOOL_SELECT)
	game.selected_room_id = office.id
	game._show_selected_info()
	var text := RoomStatus.describe(game.sim, office)
	check(text.contains("Vacant: a tenant moves in at about"), "inspector gives the move-in time: %s" % text)
	check(game.hud.info_text().contains("Rent $3,000 a day while let"), "inspector shows the rent: %s" % game.hud.info_text())
	game.run_ticks(game.sim.move_in_time(office.id) - game.state.clock.seconds)
	check(game.sim.is_let(office.id), "let at the time given")
	# The HUD refreshes live figures four times a (real) second: wait that long, whatever the frame rate.
	await tree.create_timer(0.4).timeout
	await wait_frames(2)
	check(RoomStatus.describe(game.sim, office).contains("Let: rent is paid at midnight."), "inspector shows it let")
	var shown := int((game.hud.find_child("PopulationLabel", true, false) as Label).text)
	check(shown >= 6 and shown == game.sim.population(), "population shown in the top bar (%d)" % shown)


func test_midnight_closes_the_day_books_the_ledger_and_reports_it() -> void:
	await _start()
	_people_tower()
	game.sim.stage_full_occupancy()
	var income0 := game.state.total_income
	game.run_ticks(SimClock.SECONDS_PER_DAY - game.state.clock.seconds) # to midnight
	await wait_frames(2)
	var r := game.sim.book.last_report()
	check(not r.is_empty(), "day 1 closed")
	if r.is_empty():
		return
	check_eq(game.state.total_income - income0, int(r["income_booked"]), "the ledger took the day's income")
	check(int(r["income_booked"]) > 0, "rent was paid (%d)" % int(r["income_booked"]))
	check(game.hud.toasts.latest_text().begins_with("Day 1 closed: income"), "the day's summary is shown: %s" % game.hud.toasts.latest_text())
	check(game.state.ledger_balanced(), "ledger balances")
	check(game.is_unsaved(), "the new day counts as unsaved")
	# The accounts open with B and fit the smallest window.
	_key(KEY_B)
	await wait_frames(3)
	var d := game.find_child("FinancesDialog", true, false) as Control
	check(d != null, "B opens Finances")
	if d == null:
		return
	var panel := (d as ModalDialog).panel.get_global_rect()
	check(tree.root.get_visible_rect().encloses(panel), "Finances fits the window (%s)" % panel)
	check(d.find_child("YesterdayColumn", true, false) != null, "yesterday's accounts shown")
	check(d.find_child("WeekColumn", true, false) != null, "the week's totals shown")
	check_eq((d.find_child("HistoryTable", true, false) as GridContainer).get_child_count(), 5 * 2, "day 1 in the history (label column + one day)")
	check(_label_texts(d).has("Created By Shane BlackbuRn"), "credit shown")
	var t0 := game.state.clock.seconds
	game.set_speed(SimClock.Speed.FASTEST)
	check_eq(game.advance_time(1.0), 0, "time stands still while the accounts are open")
	check_eq(game.state.clock.seconds, t0, "clock unchanged")
	_key(KEY_ESCAPE)
	await wait_frames(2)
	check(game.find_child("FinancesDialog", true, false) == null, "Esc closes Finances")


func test_accounts_and_occupancy_survive_save_and_load_through_the_menus() -> void:
	await _start()
	_people_tower()
	game.run_ticks(SimClock.SECONDS_PER_DAY + 3600 - game.state.clock.seconds) # 01:00 on day 2
	check(game.sim.units_let() > 0, "tenants moved in on their own")
	check_eq(game.sim.book.history.size(), 1, "day 1 closed")
	var snap := JSON.stringify(game.sim.snapshot())
	var money := [game.state.balance, game.state.total_income, game.state.total_expenses]
	check(game.save_to_slot(3), "saved")
	game.queue_free()
	await wait_frames(2)
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(3)
	_press(_button("LoadGameButton"))
	await wait_frames(2)
	var dialog := game.find_child("LoadDialog", true, false)
	if dialog == null:
		check(false, "load dialog opened")
		return
	_press(dialog.find_child("Slot3", true, false).find_child("LoadButton", true, false) as Button)
	await wait_frames(2)
	check_eq(JSON.stringify(game.sim.snapshot()), snap, "occupancy, accounts and people restored exactly")
	check_eq([game.state.balance, game.state.total_income, game.state.total_expenses], money, "ledger restored")
	game.open_finances()
	await wait_frames(2)
	check(game.find_child("YesterdayColumn", true, false) != null, "the restored accounts show day 1")


func test_finances_with_a_full_week_fits_the_minimum_window() -> void:
	await _start()
	_people_tower()
	game.sim.stage_full_occupancy()
	game.run_ticks(8 * SimClock.SECONDS_PER_DAY)
	check_eq(game.sim.book.history.size(), 8, "eight closed days")
	game.close_all_modals()
	game.open_finances()
	await wait_frames(3)
	var d := game.find_child("FinancesDialog", true, false) as ModalDialog
	check(d != null, "Finances open")
	if d == null:
		return
	var vp := tree.root.get_visible_rect()
	check(vp.size.y <= 760.0, "test runs at the minimum layout height (%s)" % vp.size)
	check(vp.encloses(d.panel.get_global_rect()), "Finances fits %s (%s)" % [vp.size, d.panel.get_global_rect()])
	var close_button := d.find_child("CloseButton", true, false) as Button
	check(close_button != null and vp.encloses(close_button.get_global_rect()), "Close button reachable")
	check_eq((d.find_child("HistoryTable", true, false) as GridContainer).columns, 8, "seven days shown (plus labels)")
	_press(close_button)
	await wait_frames(2)
	check(game.find_child("FinancesDialog", true, false) == null, "closed")


## B3.1: Finances shows today's lift waits from the game's transport statistics (observed, never
## saved), and a new or loaded game starts them afresh on its own simulation.
func test_finances_shows_todays_lift_waits() -> void:
	await _start()
	_people_tower()
	game.sim.stage_full_occupancy()
	var first := game.transport_stats
	check(first != null and first.sim == game.sim, "statistics follow the game's simulation")
	game.run_ticks(game.sim.day_start(2) + 10 * 3600 - game.sim.now()) # 10:00 on day 2
	var s := game.transport_stats.summary()
	check(int(s["n"]) > 0, "people rode the lifts this morning")
	game.close_all_modals()
	game.open_finances()
	await wait_frames(3)
	var d := game.find_child("FinancesDialog", true, false) as ModalDialog
	check(d != null, "Finances open")
	if d == null:
		return
	check(d.find_child("TransportColumn", true, false) != null, "a lift waits section")
	var texts := _label_texts(d)
	check(texts.has(FinancesDialog._duration(int(s["p50"]))), "the median wait shown: %s" % [s])
	check(texts.has(FinancesDialog._duration(int(s["p95"]))), "the 95th-percentile wait shown")
	check(texts.has("%d%%" % roundi(100.0 * float(s["long_share"]))), "the share waiting over 2 minutes")
	check(texts.has("%02d:00–%02d:00" % [int(s["busiest_hour"]), int(s["busiest_hour"]) + 1]), "the busiest hour")
	var hourly := d.find_child("HourlyTable", true, false) as GridContainer
	check(hourly != null and hourly.get_child_count() == 3 * (1 + (s["by_hour"] as Dictionary).size()),
			"one row per hour with boardings, plus headings")
	for h: int in (s["by_hour"] as Dictionary):
		check(texts.has("%02d:00" % h), "hour %02d listed" % h)
	check(texts.has("Trips given up") and texts.has("Re-routed on the way"), "trips given up and re-routes shown")
	var vp := tree.root.get_visible_rect()
	check(vp.encloses(d.panel.get_global_rect()), "Finances still fits %s" % vp.size)
	game.close_all_modals()
	await wait_frames(1)
	game.start_new_game() # the morning's play is unsaved: confirm discarding it, as a player would
	await wait_frames(2)
	var discard: Button = null
	for b: Node in game.modal_host.find_children("*", "Button", true, false):
		if (b as Button).text == "Discard changes":
			discard = b
	check(discard != null, "asked before discarding the unsaved morning")
	if discard != null:
		_press(discard)
		await wait_frames(2)
	check(game.transport_stats != first and game.transport_stats.sim == game.sim, "a new game starts its own statistics")
	check(not first.sim.ticked.is_connected(first._on_tick), "the old ones stopped listening")


func _label_texts(n: Node) -> PackedStringArray:
	var out := PackedStringArray()
	if n is Label:
		out.append((n as Label).text)
	for c: Node in n.get_children():
		out.append_array(_label_texts(c))
	return out


# --- S6: settings, system report -------------------------------------------------------------

func test_interface_size_and_frame_cap_apply_persist_and_keep_the_layout_inside() -> void:
	game.open_settings()
	await wait_frames(2)
	var smaller := game.find_child("InterfaceSizeChoice2", true, false) as Button
	var cap60 := game.find_child("FrameCapChoice2", true, false) as Button
	check(smaller != null and cap60 != null, "interface size and frame cap choices present")
	if smaller == null or cap60 == null:
		return
	check((game.find_child("InterfaceSizeChoice0", true, false) as Button).button_pressed, "100% selected by default")
	_press(smaller)
	_press(cap60)
	await wait_frames(3)
	check_eq(game.settings.ui_scale, 0.8, "80% chosen")
	check(is_equal_approx(tree.root.content_scale_factor, 0.8), "applied to the window (%f)" % tree.root.content_scale_factor)
	check_eq(Engine.max_fps, 60, "frame cap applied")
	var reloaded := SettingsStore.new()
	reloaded.path = SETTINGS
	reloaded.load_settings()
	check(reloaded.ui_scale == 0.8 and reloaded.max_fps == 60, "both persisted to disk")
	game.close_all_modals()
	game.start_new_game()
	await wait_frames(3)
	var vp := tree.root.get_visible_rect()
	check(vp.size.x >= 1024.0 / 0.8 - 1.0, "a smaller interface leaves more room (%s)" % vp.size)
	check(vp.encloses(game.hud.build_bar.get_global_rect()) and vp.encloses(game.hud.top_bar.get_global_rect()), "HUD inside the window at 80%")
	# Back to the defaults (the window and engine outlive this test's scene).
	game.settings.ui_scale = 1.0
	game.settings.max_fps = 0
	game._apply_settings()
	check(tree.root.content_scale_factor == 1.0 and Engine.max_fps == 0, "defaults restored")


func test_settings_file_with_bad_values_keeps_safe_defaults() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "ui_scale", 3.5) # larger than offered: would push the HUD off screen
	cfg.set_value("display", "max_fps", 7)
	cfg.set_value("display", "vsync", "yes")
	cfg.save(SETTINGS)
	var s := SettingsStore.new()
	s.path = SETTINGS
	s.load_settings()
	check_eq(s.ui_scale, 1.0, "unknown interface size ignored")
	check_eq(s.max_fps, 0, "unknown frame cap ignored")
	check_eq(s.vsync, true, "wrongly typed value ignored")
	cfg.set_value("display", "ui_scale", 0.9)
	cfg.set_value("display", "max_fps", 144)
	cfg.save(SETTINGS)
	s.load_settings()
	check(s.ui_scale == 0.9 and s.max_fps == 144, "offered values load")


func test_system_report_from_about_copies_and_saves_without_personal_paths() -> void:
	var text := SystemReport.build()
	for needle: String in ["RBSB-Tower system report", "Created By Shane BlackbuRn", "[Rendering]", "Renderer:", "GPU:",
			"Driver:", "Hardware acceleration:", "[System]", "CPU:", "Memory:", "[Display]", "Frame rate cap:"]:
		check(text.contains(needle), "report has %s" % needle)
	var home := OS.get_environment("HOME")
	check(home == "" or not text.contains(home), "no home folder path in the report")
	check(SystemReport.is_software_renderer("llvmpipe (LLVM 19.1.1, 256 bits)") and not SystemReport.is_software_renderer("NVIDIA GeForce RTX 4060/PCIe/SSE2"), "software renderer detection")
	game.open_about()
	await wait_frames(2)
	_press(game.find_child("SystemreportButton", true, false) as Button)
	await wait_frames(2)
	var d := game.find_child("SystemReportDialog", true, false) as ModalDialog
	check(d != null, "System report opens from About")
	if d == null:
		return
	check(tree.root.get_visible_rect().encloses(d.panel.get_global_rect()), "report dialog fits the window")
	var dir := TestCase.scratch("report_dir")
	DirAccess.make_dir_recursive_absolute(dir)
	d.queue_free()
	var d2 := Dialogs.SystemReportDialog.new(dir)
	d2.open_in(game.modal_host)
	await wait_frames(2)
	_press(d2.find_child("SaveReportButton", true, false) as Button)
	await wait_frames(1)
	var path := dir.path_join(SystemReport.FILE_NAME)
	check(FileAccess.file_exists(path), "report saved")
	check(FileAccess.get_file_as_string(path).begins_with("RBSB-Tower system report"), "saved text is the report")
	check(not FileAccess.file_exists(path + ".tmp"), "no temporary file left")
	check((d2.find_child("ReportStatus", true, false) as Label).text.begins_with("Saved to "), "the dialog says where")
	DirAccess.remove_absolute(path)
	game.close_all_modals()


# --- B1: People style setting (Classic rollback / MakeHuman sprites) ------------------------

func test_people_style_without_installed_atlases_stays_classic_and_says_why() -> void:
	GameController.people_atlas_dir_override = TestCase.run_dir().path_join("no_people_atlas")
	game.start_new_game()
	game.settings.people_style = SettingsStore.PEOPLE_MAKEHUMAN
	game._apply_settings()
	await wait_frames(2)
	check(game.view.sim_layer.sprites == null, "no atlases -> Classic figures")
	game.open_settings()
	await wait_frames(2)
	var mh := game.find_child("PeopleStyleChoice1", true, false) as Button
	check(mh != null, "People style choice present")
	if mh != null:
		check(mh.disabled, "MakeHuman cannot be chosen when its atlases are not installed")
	var note := game.find_child("PeopleStyleNote", true, false) as Label
	check(note != null and note.text.contains("not installed"), "the dialog says why (%s)" % (note.text if note else "none"))
	game.close_all_modals()
	game.settings.people_style = SettingsStore.PEOPLE_CLASSIC
	GameController.people_atlas_dir_override = ""


func test_people_style_switches_between_makehuman_sprites_and_classic() -> void:
	GameController.people_atlas_dir_override = B1Fixtures.write_atlas()
	game.start_new_game()
	await wait_frames(2)
	check(game.view.sim_layer.sprites == null, "Classic by default")
	game.open_settings()
	await wait_frames(2)
	var mh := game.find_child("PeopleStyleChoice1", true, false) as Button
	var classic := game.find_child("PeopleStyleChoice0", true, false) as Button
	check(mh != null and classic != null and not mh.disabled, "both styles offered when installed")
	if mh == null or classic == null:
		return
	check(classic.button_pressed, "Classic selected by default")
	var note := game.find_child("PeopleStyleNote", true, false) as Label
	check(note != null and note.text.contains("placeholder"), "the held pose is labelled a placeholder in Settings")
	_press(mh)
	await wait_frames(2)
	check_eq(game.settings.people_style, SettingsStore.PEOPLE_MAKEHUMAN, "MakeHuman chosen")
	check(game.view.sim_layer.sprites != null, "sprite people active")
	var reloaded := SettingsStore.new()
	reloaded.path = SETTINGS
	reloaded.load_settings()
	check_eq(reloaded.people_style, SettingsStore.PEOPLE_MAKEHUMAN, "persisted")
	_press(classic)
	await wait_frames(2)
	check(game.view.sim_layer.sprites == null, "back to Classic (rollback)")
	check(game.settings.people_style_chosen, "a style picked in Settings is recorded as the player's choice")
	var kept := SettingsStore.new()
	kept.path = SETTINGS
	kept.default_people_style = SettingsStore.PEOPLE_MAKEHUMAN
	kept.load_settings()
	check_eq(kept.people_style, SettingsStore.PEOPLE_CLASSIC, "a chosen Classic survives a MakeHuman default")
	game.close_all_modals()
	GameController.people_atlas_dir_override = ""

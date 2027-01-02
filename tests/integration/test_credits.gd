## Owner-approved About & Credits screen (Issue #4): exact wording, human and AI roles kept
## distinct, notices reachable in the game, keyboard use, layout at every supported window size
## and UI scale, and opening it never touches the simulation or the saves.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("credits_saves")
var SETTINGS := TestCase.scratch("credits_settings.cfg")

const SIZES: Array[Vector2i] = [Vector2i(1024, 720), Vector2i(1600, 900), Vector2i(2560, 1600),
		Vector2i(3840, 2160), Vector2i(3440, 1440)]

## Issue #4, kept word for word (the creator's name in the owner's standing spelling).
const MOTTO_LINES: Array[String] = ["RBSB — Respect Between Solid Brothers"]
## Removed at Shano's request (PR #3, 8064023051): the screen must not show it.
const REMOVED_LINE := "Quality. Honesty. Integrity."
const CREDIT_ROWS: Array = [
	["Shane BlackbuRn", "Creator & Creative Director"],
	["Claude (Anthropic)", "AI Development & Software Engineering"],
	["James (ChatGPT / OpenAI)", "AI Design, Quality Assurance & Technical Review"],
	["Godot Engine and third-party contributors", ""],
]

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




func _dialog() -> ModalDialog:
	return game.modal_host.find_child("AboutDialog", true, false) as ModalDialog


func _texts(root: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for l: Node in root.find_children("*", "Label", true, false):
		out.append((l as Label).text)
	return out


func test_both_menus_open_about_and_credits_and_close_it() -> void:
	var b := game.find_child("AboutButton", true, false) as Button
	check(b != null and b.text == "About & Credits", "the main menu offers About & Credits: %s" % (b.text if b else "none"))
	_click(b.get_global_rect().get_center())
	await wait_frames(3)
	check(_dialog() != null, "it opens from the main menu")
	var close := _dialog().find_child("CloseButton", true, false) as Button
	_click(close.get_global_rect().get_center())
	await wait_frames(3)
	check(_dialog() == null, "Close closes it")
	await _start()
	game.open_pause_menu()
	await wait_frames(3)
	var pb := game.modal_host.find_child("PauseMenu", true, false).find_child("AboutButton", true, false) as Button
	check(pb != null and pb.text == "About & Credits", "the pause menu offers it too")
	_click(pb.get_global_rect().get_center())
	await wait_frames(3)
	check(_dialog() != null, "it opens from the pause menu")
	check(_dialog().is_top(), "on top of the pause menu")


func test_the_approved_words_are_shown_exactly() -> void:
	game.open_about()
	await wait_frames(3)
	var d := _dialog()
	var texts := _texts(d)
	for line: String in MOTTO_LINES:
		check(texts.has(line), "shows exactly '%s'" % line)
	for t: String in texts:
		check(not t.contains(REMOVED_LINE), "the removed motto line is not shown: '%s'" % t)
	check(d.find_child("MottoLine", true, false) == null, "no motto label at all")
	check((d.find_child("CreditLine", true, false) as Label).text == "Created By Shane BlackbuRn", "the credit line is exact")
	var heading := d.find_child("CreditsHeading", true, false) as Label
	check(heading != null and heading.text == "Credits", "a Credits heading")
	var rows := d.find_child("CreditRows", true, false) as GridContainer
	check(rows != null and rows.columns == 2, "credits are name and role rows")
	if rows == null:
		return
	var cells := _texts(rows)
	for i in CREDIT_ROWS.size():
		var row: Array = CREDIT_ROWS[i]
		check(cells.size() > i * 2 + 1 and cells[i * 2] == row[0], "row %d names %s (%s)" % [i, row[0], cells])
		if row[1] != "" and cells.size() > i * 2 + 1:
			check(cells[i * 2 + 1] == row[1], "row %d role is exactly '%s' (%s)" % [i, row[1], cells[i * 2 + 1]])
	var godot := cells[7] if cells.size() > 7 else ""
	check(godot.contains("Godot Engine") and godot.contains("MIT") and godot.contains("Open Sans") and godot.contains("SIL OFL 1.1"),
			"the engine row names the engine and font licences: %s" % godot)
	var all := " ".join(texts)
	check(all.contains("human author") and all.contains("AI assistants"), "says who is the human author and which helpers are AI: %s" % all)
	check(all.contains("not an endorsement") and all.contains("Anthropic") and all.contains("OpenAI") and all.contains("Godot"),
			"says the acknowledgements are not endorsements by the vendors")
	check(all.contains(str(ProjectSettings.get_setting("application/config/version"))), "shows the version")


func test_third_party_notices_open_from_the_credits() -> void:
	game.open_about()
	await wait_frames(3)
	var b := _dialog().find_child("ThirdpartynoticesButton", true, false) as Button
	check(b != null, "a Third-party notices button")
	if b == null:
		return
	_click(b.get_global_rect().get_center())
	await wait_frames(3)
	var n := game.modal_host.find_child("NoticesDialog", true, false) as ModalDialog
	check(n != null, "the notices open")
	if n == null:
		return
	var body := n.find_child("NoticesText", true, false) as Label
	check(body != null, "with the notices text")
	if body == null:
		return
	var first_line := Engine.get_license_text().split("\n")[0]
	check(body.text.contains(first_line), "Godot's licence is included")
	check(body.text.contains("Godot Engine contributors"), "with its copyright holders")
	var font_named := false
	for c: Dictionary in Engine.get_copyright_info():
		if String(c["name"]).contains("Open Sans") and body.text.contains(String(c["name"])):
			font_named = true
	check(font_named, "the Open Sans font component is listed")
	check(body.text.contains("Created By Shane BlackbuRn"), "credited")
	_key_event(KEY_ESCAPE, true)
	_key_event(KEY_ESCAPE, false)
	await wait_frames(2)
	check(game.modal_host.find_child("NoticesDialog", true, false) == null, "Esc closes the notices")
	check(_dialog() != null, "and returns to About & Credits")


func test_keyboard_alone_opens_moves_and_closes() -> void:
	game.open_about()
	await wait_frames(3)
	var d := _dialog()
	var focused := d.get_viewport().gui_get_focus_owner()
	check(focused != null and d.is_ancestor_of(focused), "focus starts inside the dialog: %s" % focused)
	var seen := {}
	for i in 6:
		var f := d.get_viewport().gui_get_focus_owner()
		if f != null:
			seen[f.name] = d.is_ancestor_of(f)
		var e := InputEventAction.new()
		e.action = "ui_focus_next"
		e.pressed = true
		Input.parse_input_event(e)
		await wait_frames(1)
	check(seen.has("CloseButton") and seen.has("ThirdpartynoticesButton"), "Tab reaches every button: %s" % [seen])
	check(not seen.values().has(false), "focus never leaves the dialog: %s" % [seen])
	var back := {}
	for i in 6:
		var e := InputEventAction.new()
		e.action = "ui_focus_prev"
		e.pressed = true
		Input.parse_input_event(e)
		await wait_frames(1)
		var f := d.get_viewport().gui_get_focus_owner()
		if f != null:
			back[f.name] = d.is_ancestor_of(f)
	check(back.size() >= 3 and not back.values().has(false), "Shift+Tab also stays inside: %s" % [back])
	_key_event(KEY_ESCAPE, true)
	_key_event(KEY_ESCAPE, false)
	await wait_frames(2)
	check(_dialog() == null, "Esc closes it")
	game.open_about()
	await wait_frames(3)
	(_dialog().find_child("CloseButton", true, false) as Button).grab_focus()
	var a := InputEventAction.new()
	a.action = "ui_accept"
	a.pressed = true
	Input.parse_input_event(a)
	await wait_frames(2)
	var a2 := InputEventAction.new()
	a2.action = "ui_accept"
	a2.pressed = false
	Input.parse_input_event(a2)
	await wait_frames(2)
	check(_dialog() == null, "Enter on Close closes it")


func test_it_fits_at_every_supported_size_and_ui_scale() -> void:
	for size: Vector2i in SIZES:
		for ui_scale: float in SettingsStore.UI_SCALES:
			await _set_window(size, ui_scale)
			game.open_about()
			await wait_frames(4)
			var label := "%s at UI scale %.1f" % [size, ui_scale]
			var vp := tree.root.get_visible_rect()
			var d := _dialog()
			check(d != null, "%s: opens" % label)
			if d == null:
				continue
			var panel := d.panel.get_global_rect()
			check(vp.grow(0.5).encloses(panel), "%s: the whole panel is on screen (%s in %s)" % [label, panel, vp])
			var close := d.find_child("CloseButton", true, false) as Button
			check(close != null and vp.grow(0.5).encloses(close.get_global_rect()), "%s: Close on screen" % label)
			var body := d.find_child("CreditsBody", true, false) as ScrollContainer
			check(body != null, "%s: the text sits in a scroll area" % label)
			if body != null:
				var last := d.find_child("CreditLine", true, false) as Control
				body.ensure_control_visible(last)
				await wait_frames(2)
				check(body.get_global_rect().grow(0.5).encloses(last.get_global_rect()), "%s: the last line can be scrolled into view (%s in %s, scroll %d of %d, inner %s)" % [label, last.get_global_rect(), body.get_global_rect(), body.scroll_vertical, body.get_v_scroll_bar().max_value, body.get_child(0).size])
			game.close_all_modals()
			await wait_frames(2)


func test_opening_it_never_changes_the_game_or_the_saves() -> void:
	await _start()
	check(game.build_at("lobby", 10, 0).is_ok(), "a lobby")
	check(game.save_to_slot(1), "saved")
	game.run_ticks(600)
	var state_before := JSON.stringify(SaveCodec.state_to_dict(game.state))
	var sim_before := SaveCodec.encode(game.state, 1, game.sim).sha256_text()
	var unsaved_before := game.is_unsaved()
	var files_before := {}
	for f: String in DirAccess.get_files_at(SAVE_DIR):
		files_before[f] = FileAccess.get_sha256(SAVE_DIR.path_join(f))
	game.open_pause_menu()
	await wait_frames(2)
	game.open_about()
	await wait_frames(3)
	var b := _dialog().find_child("ThirdpartynoticesButton", true, false) as Button
	if b != null:
		_click(b.get_global_rect().get_center())
	await wait_frames(30)
	game.close_all_modals()
	await wait_frames(3)
	check_eq(JSON.stringify(SaveCodec.state_to_dict(game.state)), state_before, "the tower is unchanged")
	check_eq(SaveCodec.encode(game.state, 1, game.sim).sha256_text(), sim_before, "people, lifts and the clock are unchanged")
	check_eq(game.is_unsaved(), unsaved_before, "the unsaved marker is unchanged")
	var files_after := {}
	for f: String in DirAccess.get_files_at(SAVE_DIR):
		files_after[f] = FileAccess.get_sha256(SAVE_DIR.path_join(f))
	check_eq(files_after, files_before, "no save file was written or changed")

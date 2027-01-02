## Owner beta report 8146982663 (Ross, Sam and Michele not found after save and reload): the
## whole player workflow, through the real dialogs and keys. A name is given in the person panel,
## found with Find (Ctrl+F), saved with the Save dialog (Ctrl+S), loaded with the Load dialog
## (Ctrl+O) and found again: in the same session, and after restarting the game. Covers a
## resident and two office workers, a named resident who is out of the building, a named tenant
## who has moved out for good, both people styles, and the founder. Never uses anyone's real save.
## Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_names_reload_saves")
var SETTINGS := TestCase.scratch("it_names_reload_settings.cfg")

var game: GameController


func before_each() -> void:
	_clean()
	GameController.save_dir_override = SAVE_DIR
	GameController.settings_path_override = SETTINGS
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


# --- helpers ------------------------------------------------------------------------------------

func _push(e: InputEvent) -> void:
	tree.root.push_input(e, true)


func _click(pos: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	_push(m)
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		_push(e)


func _key(code: Key, ctrl: bool = false) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.ctrl_pressed = ctrl
		e.pressed = pressed
		_push(e)


func _press(b: Button) -> void:
	_click(b.get_global_rect().get_center())


func _node(node_name: String) -> Node:
	return game.find_child(node_name, true, false)


func _world_to_screen(world: Vector2) -> Vector2:
	var cam := game.camera
	return (world - cam.position) * cam.zoom.x + tree.root.get_visible_rect().size * 0.5


## The demo people tower, everyone moved in, run to `hh`:00 on day 1 (the founder arrives at
## about 09:00 and sits in its café), framed close enough that people are drawn in detail.
func _lived_in(hh: int) -> void:
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.sim.stage_full_occupancy()
	game.run_ticks(hh * 3600 - game.state.clock.seconds)
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.position = Vector2(26 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.0)
	await wait_frames(3)


## Screen point over a drawn person's body (feet, raised half a figure).
func _person_screen(pid: int) -> Variant:
	var feet: Variant = game.view.sim_layer.people_layout().get(pid, null)
	if feet == null:
		return null
	return _world_to_screen((feet as Vector2) + Vector2(0, -20))


## A worker sitting at a desk on screen.
func _visible_worker() -> Person:
	var vp := tree.root.get_visible_rect()
	var layout: Dictionary = game.view.sim_layer.people_layout()
	for p: Person in game.sim.people.values():
		if p.kind == Person.Kind.WORKER and p.state == Person.State.IN_ROOM and layout.has(p.id):
			var s: Vector2 = _world_to_screen(layout[p.id] + Vector2(0, -20))
			if vp.grow(-200).has_point(s) and not game.hud.is_pointer_over_ui(s):
				return p
	return null



# --- the workflow -------------------------------------------------------------------------------

func _relaunch() -> void:
	game.queue_free()
	await wait_frames(3)
	game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(game)
	await wait_frames(5)


## Names someone through the person panel, exactly as the player does (type, then Enter).
func _name_in_panel(pid: int, text: String) -> void:
	game.select_person(pid)
	await wait_frames(2)
	var edit := _node("PersonNameEdit") as LineEdit
	if not check(edit != null and edit.is_visible_in_tree() and edit.editable, "a name field for person %d" % pid):
		return
	edit.grab_focus()
	edit.text = text
	edit.text_submitted.emit(edit.text)
	await wait_frames(2)
	edit.release_focus()
	check_eq(game.sim.person_name(game.sim.people[pid]), text, "person %d is named %s" % [pid, text])


## Ctrl+F, types `q`; returns [status text, result rows' text]; closes the dialog.
func _find(q: String) -> Array:
	game.close_all_modals()
	game.get_viewport().gui_release_focus()
	await wait_frames(1)
	_key(KEY_F, true)
	await wait_frames(3)
	var qe := _node("FindQuery") as LineEdit
	if not check(qe != null, "Ctrl+F opens Find"):
		return ["", []]
	qe.text = q
	qe.text_changed.emit(q)
	await wait_frames(2)
	var rows: Array[String] = []
	for c: Node in _node("FindResults").get_children():
		if c is Button and not c.is_queued_for_deletion():
			rows.append((c as Button).text)
	var status := (_node("FindStatus") as Label).text
	game.close_all_modals()
	await wait_frames(2)
	return [status, rows]


func _found(q: String, expect_name: String) -> String:
	var res := await _find(q)
	for row: String in res[1]:
		if row.begins_with(expect_name + " "):
			return row
	return ""


## Ctrl+S, "Save here" on `slot`, and "Overwrite" if the slot already holds a save.
func _save_with_dialog(slot: int) -> void:
	game.get_viewport().gui_release_focus()
	_key(KEY_S, true)
	await wait_frames(3)
	var row := _node("Slot%d" % slot)
	if not check(row != null, "the Save dialog lists slot %d" % slot):
		return
	var save_b := _button_in(row, "Save here")
	if not check(save_b != null, "slot %d has Save here" % slot):
		return
	_press(save_b)
	await wait_frames(3)
	var confirm := _visible_button("Overwrite")
	if confirm != null:
		_press(confirm)
		await wait_frames(3)
	check(not game.is_unsaved(), "saved: nothing left unsaved")


## Ctrl+O (or the menu's Load when no tower is open); "Discard changes" when the game asks (the
## play since saving is not kept, exactly as the player chooses); then "Load" on `slot`.
func _load_with_dialog(slot: int) -> void:
	game.get_viewport().gui_release_focus()
	if game.mode == GameController.Mode.PLAYING:
		_key(KEY_O, true)
	else:
		game.open_load_dialog()
	await wait_frames(3)
	var discard := _visible_button("Discard changes")
	if discard != null:
		_press(discard)
		await wait_frames(3)
	var load_b: Button = null
	for c: Node in game.find_children("Slot%d" % slot, "", true, false):
		if (c as Control).is_visible_in_tree() and not c.is_queued_for_deletion():
			load_b = _button_in(c, "Load")
	if not check(load_b != null, "the Load dialog offers slot %d" % slot):
		return
	_press(load_b)
	await wait_frames(4)
	check(game.mode == GameController.Mode.PLAYING and game.sim != null, "the tower is loaded")


func _button_in(n: Node, text: String) -> Button:
	for c: Node in n.find_children("*", "Button", true, false):
		if (c as Button).text == text:
			return c
	return null


func _visible_button(text: String) -> Button:
	for c: Node in game.find_children("*", "Button", true, false):
		if (c as Button).text == text and (c as Button).is_visible_in_tree():
			return c
	return null


func _first_ids(kind: Person.Kind, n: int) -> Array[int]:
	var ids: Array[int] = []
	ids.assign(game.sim.people.keys())
	ids.sort()
	var out: Array[int] = []
	for pid: int in ids:
		if game.sim.people[pid].kind == kind and out.size() < n:
			out.append(pid)
	return out


# --- tests --------------------------------------------------------------------------------------

func _resident_and_two_workers_survive(style: String) -> void:
	game.settings.people_style = style
	game._apply_settings()
	await _lived_in(7)
	var resident: int = _first_ids(Person.Kind.RESIDENT, 1)[0]
	var workers := _first_ids(Person.Kind.WORKER, 2)
	await _name_in_panel(resident, "Ross")
	await _name_in_panel(workers[0], "Sam")
	await _name_in_panel(workers[1], "Michele")
	for n: String in ["Ross", "Sam", "Michele"]:
		check(await _found(n.to_lower(), n) != "", "%s: Find finds %s before saving" % [style, n])
	await _save_with_dialog(1)
	game.run_ticks(1800) # play on a little before reloading, as a player would
	await _load_with_dialog(1)
	var expect := {resident: "Ross", workers[0]: "Sam", workers[1]: "Michele"}
	for pid: int in expect:
		var p: Person = game.sim.people.get(pid)
		check(p != null and game.sim.person_name(p) == expect[pid], "%s: after loading, person %d is still %s" % [style, pid, expect[pid]])
		check(await _found(String(expect[pid]).left(3), expect[pid]) != "", "%s: Find finds %s after loading" % [style, expect[pid]])
	await _relaunch()
	await _load_with_dialog(1)
	for pid: int in expect:
		var p: Person = game.sim.people.get(pid)
		check(p != null and game.sim.person_name(p) == expect[pid], "%s: after restarting, person %d is still %s" % [style, pid, expect[pid]])
		check(await _found(String(expect[pid]), expect[pid]) != "", "%s: Find finds %s after restarting" % [style, expect[pid]])


func test_named_resident_and_workers_survive_save_and_reload_classic() -> void:
	await _resident_and_two_workers_survive(SettingsStore.PEOPLE_CLASSIC)


func test_named_resident_and_workers_survive_save_and_reload_makehuman_setting() -> void:
	# The private atlases are not in the repository, so this draws Classic people; the setting is
	# what is under test (it must not change what is saved or found).
	await _resident_and_two_workers_survive(SettingsStore.PEOPLE_MAKEHUMAN)


func test_a_named_resident_who_is_out_is_found_and_shown_as_out() -> void:
	await _lived_in(7)
	var resident: int = _first_ids(Person.Kind.RESIDENT, 1)[0]
	await _name_in_panel(resident, "Ross")
	var out_by := game.sim.day_start(1) + 13 * 3600
	while game.sim.now() < out_by and game.sim.people[resident].state != Person.State.AWAY:
		game.run_ticks(300)
	if not check_eq(game.sim.people[resident].state, Person.State.AWAY, "Ross has gone out for the day"):
		return
	await _save_with_dialog(1)
	await _relaunch()
	await _load_with_dialog(1)
	var row := await _found("ross", "Ross")
	check(row != "", "Find still finds Ross while he is out")
	check(row.contains("Out of the building"), "and says he is out: %s" % row)


func test_a_named_tenant_who_moved_out_is_not_found_before_or_after_reload() -> void:
	await _lived_in(11)
	# A tenant of a unit on the top storey, so nothing above depends on it.
	var worker := -1
	var top := -1
	for p: Person in game.sim.people.values():
		if p.is_tenant():
			var f := game.state.get_room(p.room_id).floor_index
			if f > top or (f == top and p.id < worker):
				top = f
				worker = p.id
	await _name_in_panel(worker, "Sam")
	var unit := game.state.get_room(game.sim.people[worker].room_id)
	var gone := game.history.demolish(game.state, unit.id)
	check(gone.is_ok(), "their unit is demolished: %s" % gone.message)
	game.sim.sync()
	check(not game.sim.people.has(worker), "they have left for good")
	check(not game.sim.names.has(worker), "and their name went with them")
	var res := await _find("sam")
	check(res[0].contains("No one in the tower"), "Find says nobody has that name: %s" % res[0])
	await _save_with_dialog(1)
	await _relaunch()
	await _load_with_dialog(1)
	check(not game.sim.names.has(worker), "no name comes back from the save")
	check((await _find("sam"))[1].is_empty(), "and Find still finds nobody")


func test_the_founder_is_still_shano_and_found_after_reload_with_names() -> void:
	await _lived_in(11)
	var f := game.sim.founder()
	if not check(f != null, "Shano is in the building at 11:00"):
		return
	var worker: int = _first_ids(Person.Kind.WORKER, 1)[0]
	await _name_in_panel(worker, "Sam")
	await _save_with_dialog(1)
	await _relaunch()
	await _load_with_dialog(1)
	check(game.sim.founder() != null and game.sim.founder().id == f.id, "the same founder, under the same id")
	check(await _found("shano", "Shano") != "", "Find finds Shano")
	check(await _found("sam", "Sam") != "", "and Sam")
	check(game.rename_person(f.id, "Bob") != "", "his name still cannot be changed")

## F2/N2: clicking a person, naming them, and finding people (Shano first) in the real game
## scene, driven by input events through the viewport.
extends TestCase

var SAVE_DIR := TestCase.scratch("it_people_saves")
var SETTINGS := TestCase.scratch("it_people_settings.cfg")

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


# --- clicking and naming ------------------------------------------------------------------------

func test_clicking_a_person_opens_their_panel_and_a_name_can_be_given() -> void:
	await _lived_in(11)
	var w := _visible_worker()
	if not check(w != null, "a worker is drawn at a desk"):
		return
	game.set_tool(Hud.TOOL_SELECT)
	_click(_person_screen(w.id))
	await wait_frames(2)
	check_eq(game.selected_person_id, w.id, "the person is selected (not their office)")
	check_eq(game.selected_room_id, -1, "no room selected at the same time")
	check_eq(game.hud.info_title_text(), "Office worker %d" % w.id, "panel shows their default name")
	check(game.hud.info_text().contains("Works in"), "panel says where they work: %s" % game.hud.info_text())
	var edit := _node("PersonNameEdit") as LineEdit
	if not check(edit != null and edit.visible and edit.editable, "an editable name field"):
		return
	check(game.save_to_slot(2), "saved first, so a rename is the only change")
	check(not game.is_unsaved(), "nothing unsaved")
	edit.grab_focus()
	edit.text = "  Ada   Lovelace "
	edit.text_submitted.emit(edit.text)
	await wait_frames(2)
	check_eq(game.sim.person_name(w), "Ada Lovelace", "the name is attached to the person (tidied)")
	check_eq(game.hud.info_title_text(), "Ada Lovelace", "panel title follows")
	check(game.is_unsaved(), "renaming marks the game unsaved")
	# An unacceptable name keeps the old one and says why.
	edit.text = "Shano"
	edit.text_submitted.emit(edit.text)
	await wait_frames(2)
	check_eq(game.sim.person_name(w), "Ada Lovelace", "the reserved name is refused")
	var err := _node("PersonNameError") as Label
	check(err != null and err.visible and err.text.contains("reserved"), "the reason is shown: %s" % (err.text if err != null else "none"))
	# Saved and loaded through the store: the name stays with the same person.
	check(game.save_to_slot(1), "saved")
	game.sim.set_person_name(w.id, "")
	check(game.load_from_slot(1), "loaded")
	await wait_frames(2)
	var again: Person = game.sim.people.get(w.id)
	check(again != null and game.sim.person_name(again) == "Ada Lovelace", "the name survived save and load")


func test_shano_is_shown_read_only() -> void:
	await _lived_in(11)
	var f := game.sim.founder()
	if not check(f != null and f.state == Person.State.IN_ROOM, "Shano is in the café"):
		return
	game.focus_person(f.id) # centres him; drawn in detail
	await wait_frames(3)
	game.set_tool(Hud.TOOL_SELECT)
	_click(_person_screen(f.id))
	await wait_frames(2)
	check_eq(game.selected_person_id, f.id, "Shano selected by clicking")
	check_eq(game.hud.info_title_text(), "Shano", "titled Shano")
	check(game.hud.info_text().contains("Founder"), "described as the founder: %s" % game.hud.info_text())
	var edit := _node("PersonNameEdit") as LineEdit
	check(edit == null or not edit.visible or not edit.editable, "no editable name field for him")
	check(game.rename_person(f.id, "Bob") != "", "renaming him is refused by the game too")
	check_eq(game.sim.person_name(f), "Shano", "still Shano")


func test_clicking_empty_room_space_still_selects_the_room() -> void:
	await _lived_in(11)
	game.set_tool(Hud.TOOL_SELECT)
	# An apartment on floor 3 at 11:00: its residents are out at work, so nobody is drawn there.
	game.camera.position = Vector2(30 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 3.0)
	await wait_frames(2)
	var spot := _world_to_screen(Vector2(33.5 * WorldGrid.BAY_W, -3.5 * WorldGrid.FLOOR_H))
	check(not game.hud.is_pointer_over_ui(spot), "the point is over the tower, not the interface")
	check_eq(game.view.sim_layer.person_at(game.camera.screen_to_world(spot)), 0, "nobody under the pointer")
	_click(spot)
	await wait_frames(2)
	var room := game.state.room_at(33, 3)
	check(room != null and game.selected_room_id == room.id, "the apartment is selected")
	check_eq(game.selected_person_id, 0, "no person selected")


# --- finding --------------------------------------------------------------------------------------

func test_find_shano_centres_and_highlights_him() -> void:
	await _lived_in(11)
	var f := game.sim.founder()
	if not check(f != null, "Shano is in the building"):
		return
	game.camera.position = Vector2(2 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 6.0) # looking elsewhere
	await wait_frames(2)
	_key(KEY_F, true)
	await wait_frames(2)
	var shano := _node("FindShanoButton") as Button
	if not check(shano != null and shano.is_visible_in_tree(), "Ctrl+F opens Find with a Find Shano button"):
		return
	_press(shano)
	await wait_frames(4)
	check(not game.has_modal(), "the dialog closes to show him")
	check_eq(game.selected_person_id, f.id, "he is selected")
	check_eq(game.view.sim_layer.highlight_id, f.id, "he is highlighted")
	check(game.view.sim_layer.highlight_left > 0.0, "for a few seconds")
	var feet: Vector2 = game.view.sim_layer.people_layout()[f.id]
	var centre := game.camera.screen_to_world(game.hud.world_rect().get_center())
	check(feet.distance_to(centre) < WorldGrid.FLOOR_H, "camera centred on him (%.0f px away)" % feet.distance_to(centre))
	check(game.view.sim_layer.screen_scale() >= SimLayer.DETAIL_ZOOM, "close enough to see him")
	check(game.view.sim_layer.drawn_ids.has(f.id), "he is drawn")


func test_find_shano_when_he_is_out_says_so_and_never_adds_one() -> void:
	await _lived_in(8) # before he arrives
	check(game.sim.founder() == null, "not in yet")
	var before := game.sim.people.size()
	game.open_find_dialog()
	await wait_frames(2)
	_press(_node("FindShanoButton") as Button)
	await wait_frames(2)
	check(game.has_modal(), "the dialog stays open")
	var status := _node("FindStatus") as Label
	check(status != null and status.text.contains("not arrived yet"), "explains: %s" % (status.text if status != null else "none"))
	check(game.sim.founder() == null and game.sim.people.size() == before, "nobody was added")
	check_eq(game.selected_person_id, 0, "nobody selected")


func test_name_search_lists_repeated_names_distinctly_and_jumps_to_one() -> void:
	await _lived_in(11)
	var workers: Array[Person] = []
	for p: Person in game.sim.people.values():
		if p.kind == Person.Kind.WORKER:
			workers.append(p)
	workers.sort_custom(func(a: Person, b: Person) -> bool: return a.id < b.id)
	var a := workers[0]
	var b := workers[workers.size() - 1]
	check_eq(game.rename_person(a.id, "Sam"), "", "first Sam")
	check_eq(game.rename_person(b.id, "Sam"), "", "second Sam")
	game.open_find_dialog()
	await wait_frames(2)
	var q := _node("FindQuery") as LineEdit
	q.text = "sam"
	q.text_changed.emit(q.text)
	await wait_frames(2)
	var rows: Array[Button] = []
	for c: Node in (_node("FindResults") as Node).get_children():
		if c is Button and not c.is_queued_for_deletion():
			rows.append(c)
	check_eq(rows.size(), 2, "both people called Sam are listed")
	if rows.size() != 2:
		return
	check(rows[0].text != rows[1].text, "rows tell them apart: '%s' / '%s'" % [rows[0].text, rows[1].text])
	check(rows[0].text.contains("floor") or rows[0].text.contains("Floor"), "rows say where: %s" % rows[0].text)
	_press(rows[1])
	await wait_frames(3)
	check(not game.has_modal(), "dialog closes")
	check_eq(game.selected_person_id, b.id, "the chosen Sam is selected")
	check_eq(game.view.sim_layer.highlight_id, b.id, "and highlighted")
	# No match is said plainly.
	game.open_find_dialog()
	await wait_frames(2)
	q = _node("FindQuery") as LineEdit
	q.text = "zzz"
	q.text_changed.emit(q.text)
	await wait_frames(2)
	var status := _node("FindStatus") as Label
	check(status.text.contains("No one"), "no match explained: %s" % status.text)

## Follow Person FP2 (approved 8211901247; docs/FOLLOW-PERSON-PROPOSAL.md) in the real game scene:
## Follow/Stop from the person panel and from Find, the HUD chip, manual pan and Esc stopping it,
## the view staying on Shano through his day (lifts, stairs, office, café), holding still while he
## is off site and easing back when he returns, a removed person stopping it, zoom kept, and the
## simulation and save untouched. Created By Shane BlackbuRn
extends TestCase

var SAVE_DIR := TestCase.scratch("it_follow_saves")
var SETTINGS := TestCase.scratch("it_follow_settings.cfg")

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

func _node(node_name: String) -> Node:
	return game.find_child(node_name, true, false)


## The demo people tower, everyone moved in, run to `seconds` on day 1, paused, framed at zoom 1.
func _lived_in(seconds: int) -> void:
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	check_eq(DemoTowers.people_tower(game.build_at), "", "demo tower builds")
	game.close_all_modals()
	game.sim.stage_full_occupancy()
	game.run_ticks(seconds - game.state.clock.seconds)
	game.camera.set_zoom_level(1.0)
	game.camera.zoom = Vector2.ONE
	game.camera.position = Vector2(26 * WorldGrid.BAY_W, -WorldGrid.FLOOR_H * 2.0)
	await wait_frames(3)


## Where following aims for a person drawn now (feet raised half a figure), or null.
func _aim(pid: int) -> Variant:
	var feet: Variant = game.view.sim_layer.people_layout().get(pid, null)
	if feet == null or not game.sim.people.has(pid):
		return null
	return (feet as Vector2) + Vector2(0, -game.view.sim_layer.look(game.sim.people[pid]).height * 0.5)


func _centre() -> Vector2:
	return game.camera.view_world_rect().get_center()


func _worker_in_view() -> Person:
	var r := game.camera.view_world_rect().grow(-100)
	var layout: Dictionary = game.view.sim_layer.people_layout()
	var ids: Array = layout.keys()
	ids.sort()
	for pid: int in ids:
		var p: Person = game.sim.people.get(pid)
		if p != null and p.kind == Person.Kind.WORKER and p.state == Person.State.IN_ROOM and r.has_point(layout[pid]):
			return p
	return null


func _chip_text() -> String:
	var chip := _node("FollowChip") as Control
	if chip == null or not chip.visible:
		return ""
	return (_node("FollowChipLabel") as Label).text


## Waits until the view has caught up with `pid` (at most `frames` frames).
func _settle(pid: int, frames: int = 240) -> bool:
	for i in frames:
		await wait_frames(1)
		var a: Variant = _aim(pid)
		if a != null and _centre().distance_to(a) < 1.0:
			return true
	return false


# --- tests --------------------------------------------------------------------------------------

func test_follow_and_stop_from_the_person_panel_with_a_chip() -> void:
	await _lived_in(11 * 3600)
	var w := _worker_in_view()
	if not check(w != null, "a worker at a desk in view"):
		return
	game.select_person(w.id)
	await wait_frames(2)
	var b := _node("PersonFollowButton") as Button
	if not check(b != null and b.is_visible_in_tree(), "the person panel has a Follow button"):
		return
	check_eq(b.text, "Follow", "it reads Follow")
	check_eq(_chip_text(), "", "no chip before following")
	b.pressed.emit()
	await wait_frames(2)
	check(game.follow.is_following() and game.follow.person_id == w.id, "following them")
	check_eq(b.text, "Stop following", "the button turns into Stop following")
	check_eq(_chip_text(), "Following %s" % game.sim.person_name(w), "the HUD chip names them")
	check(await _settle(w.id), "the view settles on them")
	var stop := _node("FollowStopButton") as Button
	if not check(stop != null and stop.is_visible_in_tree(), "the chip has a Stop button"):
		return
	stop.pressed.emit()
	await wait_frames(2)
	check(not game.follow.is_following(), "Stop on the chip stops following")
	check_eq(_chip_text(), "", "and hides the chip")
	check_eq(b.text, "Follow", "the panel button reads Follow again")
	check_eq(game.selected_person_id, w.id, "they stay selected")
	# The panel button stops it too.
	b.pressed.emit()
	await wait_frames(1)
	check(game.follow.is_following(), "following again")
	b.pressed.emit()
	await wait_frames(1)
	check(not game.follow.is_following(), "the panel's Stop following stops it")


func test_manual_pan_and_esc_stop_following_and_esc_keeps_the_selection() -> void:
	await _lived_in(11 * 3600)
	var w := _worker_in_view()
	if not check(w != null, "a worker in view"):
		return
	check_eq(game.start_following(w.id), "", "follow starts")
	await _settle(w.id)
	# A drag (mouse, touchpad or touch all go through pan_by).
	var before := game.camera.position
	game.camera.pan_by(Vector2(120, 0), Vector2(600, 400))
	await wait_frames(3)
	check(not game.follow.is_following(), "a pan stops following")
	check(game.camera.position.distance_to(before + Vector2(-120, 0)) < 1.0, "and the pan is kept, not pulled back")
	check_eq(_chip_text(), "", "chip gone")
	# Arrow keys.
	check_eq(game.start_following(w.id), "", "follow again")
	await _settle(w.id)
	Input.action_press("cam_right")
	await wait_frames(3)
	Input.action_release("cam_right")
	await wait_frames(1)
	check(not game.follow.is_following(), "keyboard panning stops following")
	# Esc stops following first and leaves the person selected; a second Esc deselects.
	game.select_person(w.id)
	check_eq(game.start_following(w.id), "", "follow again")
	await wait_frames(2)
	var esc := InputEventAction.new()
	esc.action = "cancel"
	esc.pressed = true
	game._handle_key(esc)
	await wait_frames(1)
	check(not game.follow.is_following(), "Esc stops following")
	check_eq(game.selected_person_id, w.id, "the person stays selected after that Esc")
	check(not game.has_modal(), "Esc did not open the pause menu")
	game._handle_key(esc)
	await wait_frames(1)
	check_eq(game.selected_person_id, 0, "the next Esc deselects as before")


func test_starting_far_away_the_view_glides_to_them_without_snapping() -> void:
	await _lived_in(11 * 3600)
	var w := _worker_in_view()
	if not check(w != null, "a worker in view"):
		return
	# Look at the far side of the plot first.
	game.camera.centre_on(_aim(w.id) + Vector2(-900, 500))
	await wait_frames(2)
	var start := _centre()
	check(start.distance_to(_aim(w.id)) > 500.0, "the view starts far from them")
	check_eq(game.start_following(w.id), "", "follow starts")
	var prev := _centre()
	var largest := 0.0
	var frames := 0
	var t0 := Time.get_ticks_usec()
	while _centre().distance_to(_aim(w.id)) > 1.0 and frames < 2000:
		await wait_frames(1)
		var c := _centre()
		largest = maxf(largest, c.distance_to(prev))
		prev = c
		frames += 1
	var secs := float(Time.get_ticks_usec() - t0) / 1e6
	check(frames > 3, "it took several frames, not one snap (%d)" % frames)
	check(largest < start.distance_to(_aim(w.id)) * 0.6, "no single frame covered most of the way (largest %.0f px)" % largest)
	check(frames < 2000, "and arrived (%d frames, %.2f s)" % [frames, secs])


func test_zoom_is_kept_and_can_be_changed_while_following() -> void:
	await _lived_in(11 * 3600)
	var w := _worker_in_view()
	if not check(w != null, "a worker in view"):
		return
	game.camera.set_zoom_level(1.6)
	game.camera.zoom = Vector2(1.6, 1.6)
	await wait_frames(2)
	check_eq(game.start_following(w.id), "", "follow starts")
	check(await _settle(w.id), "settles on them")
	check(is_equal_approx(game.camera.zoom.x, 1.6), "zoom untouched by following: %.3f" % game.camera.zoom.x)
	game.camera.zoom_by(1.0 / 1.15, Vector2(200, 200))
	for i in 60:
		await wait_frames(1)
	check(game.follow.is_following(), "zooming does not stop following")
	check(game.camera.zoom.x < 1.55, "the zoom changed: %.3f" % game.camera.zoom.x)
	var a: Variant = _aim(w.id)
	check(a != null and _centre().distance_to(a) < 1.0, "and they are still centred")


func test_shanos_day_lifts_stairs_office_cafe_off_site_hold_and_return() -> void:
	await _lived_in(9 * 3600 + 30 * 60)
	var f := game.sim.founder()
	if not check(f != null, "Shano is in by 09:30"):
		return
	game.select_person(f.id)
	(_node("PersonFollowButton") as Button).pressed.emit()
	await wait_frames(1)
	check(await _settle(f.id), "the view settles on Shano")
	var states := {}
	var off_frames := 0
	var held_moves := 0
	var far := 0
	var settled := true
	var last_centre := _centre()
	var was_away := false
	var returned := false
	var resettle_frames := 0
	var guard := 0
	# Through his day and night, to the next morning: big steps while he is away.
	while guard < 4000:
		guard += 1
		var away := game.sim.founder() == null
		game.run_ticks(600 if away else 20)
		await wait_frames(1)
		var a: Variant = _aim(f.id)
		if a == null:
			off_frames += 1
			if _centre().distance_to(last_centre) > 0.01:
				held_moves += 1
			was_away = true
			settled = false
			if off_frames == 2 and game.sim.founder() == null:
				check(_chip_text().contains("has left the building"), "the chip says he has left: '%s'" % _chip_text())
		else:
			states[game.sim.people[f.id].state] = true
			if was_away and game.sim.founder() != null and not returned:
				returned = true
			if not settled:
				resettle_frames += 1
				if _centre().distance_to(a) < 1.0:
					settled = true
			elif _centre().distance_to(a) > 1.0:
				far += 1
			if returned and settled and game.state.clock.seconds % 86400 > 10 * 3600:
				break
		last_centre = _centre()
	check(game.follow.is_following() and game.follow.person_id == f.id, "still following Shano the next day")
	check(states.has(Person.State.RIDING), "he was followed riding a lift")
	check(states.has(Person.State.IN_ROOM), "and in a room")
	check(states.has(Person.State.WALKING), "and walking")
	check(off_frames > 0, "he went home in between (%d frames away)" % off_frames)
	check_eq(held_moves, 0, "the view held still while he was away")
	check(returned, "he came back the next morning")
	check_eq(far, 0, "once settled the view stayed on him every frame he was drawn")
	check(resettle_frames > 0, "eased back to him after he returned (%d frames)" % resettle_frames)
	check_eq(_chip_text(), "Following Shano", "the chip names him again")
	check_eq(Array(game.sim.verify()), [], "the simulation stays consistent")


func test_follow_from_find_and_find_shano() -> void:
	await _lived_in(11 * 3600)
	var w := _worker_in_view()
	if not check(w != null, "a worker in view"):
		return
	check_eq(game.rename_person(w.id, "Followme"), "", "named")
	game.open_find_dialog()
	await wait_frames(2)
	var tick := _node("FindFollowCheck") as CheckBox
	if not check(tick != null and tick.is_visible_in_tree(), "Find offers to follow the person chosen"):
		return
	check(not tick.button_pressed, "off by default")
	tick.button_pressed = true
	var q := _node("FindQuery") as LineEdit
	q.text = "followme"
	q.text_changed.emit(q.text)
	await wait_frames(2)
	var row := _node("FindResult%d" % w.id) as Button
	if not check(row != null, "the named worker is listed"):
		return
	row.pressed.emit()
	await wait_frames(2)
	check(not game.has_modal(), "dialog closed")
	check(game.follow.is_following() and game.follow.person_id == w.id, "following the chosen person")
	check_eq(game.selected_person_id, w.id, "and they are selected")
	# Find Shano with the tick (remembered) follows him instead.
	game.open_find_dialog()
	await wait_frames(2)
	check((_node("FindFollowCheck") as CheckBox).button_pressed, "the tick is remembered")
	(_node("FindShanoButton") as Button).pressed.emit()
	await wait_frames(2)
	check(game.follow.is_following() and game.follow.person_id == game.sim.founder_id, "now following Shano")
	# Without the tick, Find shows someone and stops following.
	game.open_find_dialog()
	await wait_frames(2)
	(_node("FindFollowCheck") as CheckBox).button_pressed = false
	q = _node("FindQuery") as LineEdit
	q.text = "followme"
	q.text_changed.emit(q.text)
	await wait_frames(2)
	(_node("FindResult%d" % w.id) as Button).pressed.emit()
	await wait_frames(2)
	check(not game.follow.is_following(), "showing someone without the tick stops following")


func test_a_removed_person_stops_following_with_a_message_and_no_jump() -> void:
	await _lived_in(11 * 3600)
	# A worker in an office with nothing standing on it, so it can be demolished.
	var w: Person = null
	var ids: Array = game.sim.people.keys()
	ids.sort()
	for pid: int in ids:
		var p: Person = game.sim.people[pid]
		if p.kind != Person.Kind.WORKER or game.view.sim_layer.people_layout().get(pid, null) == null:
			continue
		var r := game.state.get_room(p.room_id)
		if r != null and game.state.room_at(r.bay, r.top_floor() + 1) == null:
			w = p
			break
	if not check(w != null, "a drawn worker in a top office"):
		return
	var office := w.room_id
	var name := game.sim.person_name(w)
	check_eq(game.start_following(w.id), "", "follow starts")
	await _settle(w.id)
	var at := game.camera.position
	var res := game.demolish_room(office)
	check(res.is_ok(), "their office is demolished: %s" % res.message)
	await wait_frames(3)
	check(not game.sim.people.has(w.id), "they are gone")
	check(not game.follow.is_following(), "following stopped")
	check_eq(_chip_text(), "", "chip gone")
	var said := game.hud.toasts.latest_text()
	check(said.contains(name) and said.contains("following stopped"), "a short message says so: %s" % said)
	check(game.camera.position.distance_to(at) < 0.01, "the view did not jump")


func test_following_changes_neither_the_simulation_nor_the_save() -> void:
	var hashes: Array[String] = []
	for follow: bool in [false, true]:
		if follow: # a fresh game for the second run
			game.queue_free()
			await wait_frames(2)
			game = (load("res://src/app/main.tscn") as PackedScene).instantiate()
			tree.root.add_child(game)
			await wait_frames(5)
		await _lived_in(9 * 3600 + 30 * 60)
		if follow:
			check_eq(game.start_following(game.sim.founder_id), "", "following Shano")
		for i in 300:
			game.run_ticks(20)
			await wait_frames(1)
		check_eq(game.follow.is_following(), follow, "following as set up")
		hashes.append(SaveCodec.encode(game.state, 1, game.sim).sha256_text())
	check_eq(hashes[1], hashes[0], "the save is byte-identical with and without following")
	check_eq(game.start_following(987654), "That person is not in the tower.", "an unknown id is refused")
	check_eq(game.follow.is_following(), true, "and the current follow is kept")


## Two buildings with their own entrances (the ST1/ST2 fixture): a lunch-time crosser is followed
## out of one building, along the pavement and into the other.
const ST_PLAN := [["lobby", 0, 0], ["stairs", 6, -1], ["cafe", 8, 0], ["lobby", 14, 0], ["stairs", 20, 0],
		["cafe", 8, -1], ["office", 12, 1], ["manager_office", 6, 1],
		["lobby", 34, 0], ["stairs", 40, 0], ["lobby", 42, 0], ["lobby", 48, 0], ["office", 42, 1]]


func test_a_person_is_followed_along_the_pavement_between_buildings() -> void:
	game.rules.starting_balance = 10_000_000
	game.start_new_game()
	game.set_speed(SimClock.Speed.PAUSED)
	await wait_frames(2)
	for e: Array in ST_PLAN:
		check(game.build_at(e[0], e[1], e[2]).is_ok(), "%s at %d/%d" % [e[0], e[1], e[2]])
	game.close_all_modals()
	var sim := game.sim
	game.run_ticks(sim.day_start(1) + 11 * 3600 + 30 * 60 - game.state.clock.seconds)
	# The first person to step out onto open ground between the buildings.
	var pid := 0
	for t in 3 * 3600:
		game.run_ticks(1)
		for p: Person in sim.people.values():
			if sim.on_street(p) and not sim.network.is_walkable(p.floor, p.x):
				pid = p.id
				break
		if pid != 0:
			break
	if not check(pid != 0, "someone crosses between the buildings"):
		return
	game.camera.set_zoom_level(1.2)
	game.camera.zoom = Vector2(1.2, 1.2)
	check_eq(game.start_following(pid), "", "following them")
	var settled := await _settle(pid)
	check(settled, "the view settles on them")
	var on_street_frames := 0
	var far := 0
	var arrived := false
	for i in 1200:
		game.run_ticks(2)
		await wait_frames(1)
		var p: Person = sim.people.get(pid)
		if p == null:
			break
		var a: Variant = _aim(pid)
		if a == null:
			continue
		if sim.on_street(p):
			on_street_frames += 1
		if _centre().distance_to(a) > 1.0:
			far += 1
		if p.state == Person.State.IN_ROOM:
			arrived = true
			break
	check(on_street_frames > 5, "followed on the pavement (%d frames)" % on_street_frames)
	check_eq(far, 0, "the view stayed on them all the way")
	check(arrived, "and into the room they were going to")
	check(game.follow.is_following(), "still following")
